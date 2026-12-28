import CoreText
import UIKit

/// 글을 줄로 나눠 커서가 한 줄 위나 아래로 갈 거리를 잰다. 거리와 길이는 모두 UTF-16 단위다.
/// `adjustTextPosition`의 단위는 글 칸마다 달라(UIKit은 UTF-16, Safari는 글자) `CaretMover`가 옮길 때 맞춘다.
///
/// iOS는 글 칸의 폭과 글꼴을 키보드에 알려 주지 않는다. 줄바꿈 문자는 정확히 따르고,
/// 한 문단이 칸 폭에서 꺾이는 자리는 시스템 글꼴 17pt와 흔한 칸 폭으로 어림한다.
struct CaretLayout {
    var width: CGFloat

    enum Step: Equatable {
        case stay
        case move(Int)
        /// 옮길 줄이 문맥에 없다. 그만큼 옮긴 뒤 새 문맥에서 `landing`으로 칸을 맞춘다.
        case hop(Int)
    }

    private static let font = UIFont.systemFont(ofSize: 17)

    private struct Line {
        var start: Int
        var length: Int
        var line: CTLine
    }

    /// 문단 하나를 화면 줄로 나눈다. 빈 문단도 한 줄이다.
    private func lines(_ text: NSString) -> [Line] {
        let string = NSAttributedString(string: text as String, attributes: [.font: Self.font])
        let setter = CTTypesetterCreateWithAttributedString(string)
        var result: [Line] = []
        var start = 0
        repeat {
            let length = text.length == 0 ? 0 : max(1, CTTypesetterSuggestLineBreak(setter, start, Double(width)))
            result.append(Line(start: start, length: length, line: CTTypesetterCreateLine(setter, CFRange(location: start, length: length))))
            start += length
        } while start < text.length
        return result
    }

    private func x(_ line: Line, _ index: Int) -> CGFloat {
        line.length == 0 ? 0 : CTLineGetOffsetForStringIndex(line.line, index, nil)
    }

    /// 그 줄에서 x에 가장 가까운 자리. 이모지 가운데에는 서지 않는다.
    private func index(_ line: Line, x: CGFloat, in text: NSString, isLast: Bool) -> Int {
        guard line.length > 0 else { return line.start }
        var index = CTLineGetStringIndexForPosition(line.line, CGPoint(x: x, y: 0))
        if index == kCFNotFound { index = line.start }
        let end = line.start + line.length
        // 꺾인 줄의 끝은 다음 줄의 처음과 같은 자리라 한 글자 앞에 선다.
        if !isLast, index >= end { index = end - 1 }
        index = min(max(index, line.start), end)
        return index < text.length ? text.rangeOfComposedCharacterSequence(at: index).location : index
    }

    private static func currentParagraph(_ before: NSString) -> NSString {
        let newline = before.range(of: "\n", options: .backwards)
        return newline.location == NSNotFound ? before : before.substring(from: newline.location + 1) as NSString
    }

    private static func firstParagraph(_ after: NSString) -> NSString {
        let newline = after.range(of: "\n")
        return newline.location == NSNotFound ? after : after.substring(to: newline.location) as NSString
    }

    private func locate(before: String, after: String) -> (text: NSString, lines: [Line], line: Int, caret: Int) {
        let head = Self.currentParagraph(before as NSString)
        let text = ((head as String) + (Self.firstParagraph(after as NSString) as String)) as NSString
        let lines = lines(text)
        return (text, lines, lines.lastIndex { $0.start <= head.length } ?? 0, head.length)
    }

    /// 커서가 줄 안에서 선 가로 자리.
    func column(before: String, after: String) -> CGFloat {
        let at = locate(before: before, after: after)
        return x(at.lines[at.line], at.caret)
    }

    /// 한 줄 위(`up`)나 아래로 가는 거리.
    func step(up: Bool, before: String, after: String, column: CGFloat) -> Step {
        if before.isEmpty, after.isEmpty { return .stay }
        let at = locate(before: before, after: after)
        let target = at.line + (up ? -1 : 1)
        if at.lines.indices.contains(target) {
            let index = index(at.lines[target], x: column, in: at.text, isLast: target == at.lines.count - 1)
            return index == at.caret ? .stay : .move(index - at.caret)
        }
        let before = before as NSString, after = after as NSString
        if up {
            let hop = -(at.caret + 1)
            guard before.length > at.caret else { return .hop(hop) }
            let rest = before.substring(to: before.length - at.caret - 1)
            return .move(hop + landing(up: true, before: rest, after: "", column: column))
        }
        let paragraph = Self.firstParagraph(after)
        let hop = paragraph.length + 1
        guard after.length > paragraph.length else { return .hop(hop) }
        return .move(hop + landing(up: false, before: "\n", after: after.substring(from: hop), column: column))
    }

    /// 옆 문단의 끝(`up`)이나 처음에 내려선 뒤 칸을 맞추는 거리.
    func landing(up: Bool, before: String, after: String, column: CGFloat) -> Int {
        let at = locate(before: before, after: after)
        let target = up ? at.lines[at.lines.count - 1] : at.lines[0]
        return index(target, x: column, in: at.text, isLast: up || at.lines.count == 1) - at.caret
    }

    /// 글자 하나를 옆으로 가는 거리. 문맥이 비었으면 줄바꿈일 수 있어 1로 본다.
    static func side(left: Bool, before: String, after: String) -> Int {
        if left { return -max(1, before.last?.utf16.count ?? 1) }
        return max(1, after.first?.utf16.count ?? 1)
    }
}

/// 커서 이동 하나. `offset`은 UTF-16 거리, `chars`는 같은 거리를 글자 수로 센 것이다.
private struct Jump {
    var offset: Int
    var chars: Int
    var before: String
    var after: String

    init(_ offset: Int, before: String, after: String) {
        let units = offset < 0 ? before.utf16.suffix(abs(offset)) : after.utf16.prefix(abs(offset))
        // 문맥 밖의 거리(줄바꿈)는 한 칸이 한 글자다.
        chars = offset.signum() * (String(Substring(units)).count + abs(offset) - units.count)
        self.offset = offset
        self.before = before
        self.after = after
    }

    /// 지금 문맥이 가려던 자리인지 커서가 선 문단의 앞뒤 조각으로 본다.
    func arrived(_ now: (before: String, after: String)) -> Bool {
        let text = (before + after) as NSString
        let caret = before.utf16.count + offset
        guard (0...text.length).contains(caret) else { return false }
        let expected = Self.paragraph(text.substring(to: caret), text.substring(from: caret))
        let actual = Self.paragraph(now.before, now.after)
        // 문맥은 잘려 올 수 있어 겹치는 만큼만 견준다.
        func same(_ a: String, _ b: String, _ overlaps: (String, String) -> Bool) -> Bool {
            a == b || (!a.isEmpty && !b.isEmpty && (overlaps(a, b) || overlaps(b, a)))
        }
        guard same(actual.before, expected.before, { $0.hasSuffix($1) }),
              same(actual.after, expected.after, { $0.hasPrefix($1) }) else { return false }
        // 같은 글자가 이어지면 글자 단위로 지나친 자리도 겹쳐 보인다. 그 자리와 똑같으면 아니다.
        guard let overshot else { return true }
        return actual == expected || actual != overshot
    }

    /// `offset`을 글자 수로 셌을 때 서는 자리의 문단 조각.
    private var overshot: (before: String, after: String)? {
        let count = abs(offset)
        guard (offset < 0 ? before : after).count >= count else { return nil }
        if offset < 0 { return Self.paragraph(String(before.dropLast(count)), String(before.suffix(count)) + after) }
        return Self.paragraph(before + String(after.prefix(count)), String(after.dropFirst(count)))
    }

    private static func paragraph(_ before: String, _ after: String) -> (before: String, after: String) {
        (String(before.split(separator: "\n", omittingEmptySubsequences: false).last ?? ""),
         String(after.prefix { $0 != "\n" }))
    }
}

/// 스페이스를 길게 누른 채 끄는 동안 커서를 옮긴다.
/// 문단을 넘으면 앱이 새 문맥을 보낼 때까지 기다려야 하므로 걸음을 줄 세워 하나씩 옮긴다.
@MainActor
final class CaretMover {
    var context: () -> (before: String, after: String) = { ("", "") }
    var adjust: (Int) -> Void = { _ in }
    var document: () -> UUID? = { nil }
    var layout = CaretLayout(width: 370)

    private enum Move { case side(left: Bool), line(up: Bool) }
    private var queue: [Move] = []
    private var task: Task<Void, Never>?
    /// 위아래로 이어 갈 때 지키는 가로 자리. 짧은 줄을 지나도 돌아온다.
    private var column: CGFloat?
    private var changes = 0
    private var idle: (() -> Void)?
    /// 알아낸 글 칸의 이동 단위.
    private var unit: (document: UUID, byCharacter: Bool)?
    private var byCharacter: Bool? { unit?.document == document() ? unit?.byCharacter : nil }
    /// 앱의 알림을 기다리지 않고 옮겼다.
    private var unsettled = false

    /// 앱이 글이나 커서가 바뀌었다고 알렸다.
    func contextChanged() { changes += 1 }

    func move(dx: Int, dy: Int) {
        for _ in 0..<abs(dy) { queue.append(.line(up: dy < 0)) }
        for _ in 0..<abs(dx) { queue.append(.side(left: dx < 0)) }
        run()
    }

    /// 남은 걸음을 마친 뒤 부른다.
    func finish(_ done: @escaping () -> Void) {
        idle = done
        run()
    }

    /// 다른 키가 눌렸다. 남은 걸음을 버린다.
    func cancel() {
        task?.cancel()
        task = nil
        queue = []
        column = nil
        idle = nil
    }

    private typealias Work = @MainActor () async -> Void

    private func run() {
        guard task == nil else { return }
        // 기다릴 일이 없는 걸음은 바로 옮긴다.
        while !queue.isEmpty {
            guard let work = perform(queue.removeFirst()) else { continue }
            task = Task { [weak self] in
                await work()
                guard !Task.isCancelled, let self else { return }
                self.task = nil
                self.run()
            }
            return
        }
        guard let idle else { return }
        self.idle = nil
        column = nil
        idle()
    }

    private struct Hop {
        var up: Bool
        var column: CGFloat
        var before: String
        var after: String
        var changes: Int
    }

    /// 기다릴 일이 있으면 남은 일을 돌려준다.
    private func perform(_ move: Move) -> Work? {
        let (before, after) = context()
        switch move {
        case .side(let left):
            column = nil
            return go(Jump(CaretLayout.side(left: left, before: before, after: after), before: before, after: after))
        case .line(let up):
            let column = column ?? layout.column(before: before, after: after)
            self.column = column
            switch layout.step(up: up, before: before, after: after, column: column) {
            case .stay: return nil
            case .move(let offset): return go(Jump(offset, before: before, after: after))
            case .hop(let offset): return hop(offset, up: up, column: column, before: before, after: after)
            }
        }
    }

    /// 단위를 따질 것이 없으면 바로 옮긴다.
    private func go(_ jump: Jump) -> Work? {
        guard jump.offset != jump.chars, byCharacter != false else {
            adjust(jump.offset)
            unsettled = true
            return nil
        }
        return { [weak self] in await self?.measure(jump, remember: true) }
    }

    /// 두 단위의 거리가 다른 이동. 모르면 UTF-16으로 먼저 옮겨 이모지 가운데에 서지 않게 하고, 도착한 문맥으로 바로잡는다.
    private func measure(_ jump: Jump, remember: Bool) async {
        // 앞서 옮긴 것의 늦은 알림을 이번 것으로 잘못 보지 않는다.
        if unsettled { try? await Task.sleep(for: .milliseconds(100)) }
        guard !Task.isCancelled else { return }
        if let byCharacter {
            await send(byCharacter ? jump.chars : jump.offset)
            return
        }
        let original = context()
        let field = document()
        func learn(byCharacter: Bool) {
            guard remember, let field, field == document() else { return }
            unit = (field, byCharacter)
        }
        let told = await send(jump.offset)
        guard !Task.isCancelled else { return }
        // 그대로면 글을 벗어나 무시된 것이다. 같은 이모지가 이어지면 도착한 것처럼 보이므로 먼저 본다.
        let ignored = context() == original
        if !ignored {
            // 알림이 없으면 문맥이 아직 짐작한 값이라 단위를 정하지 않는다.
            guard told else { return }
            if jump.arrived(context()) { return learn(byCharacter: false) }
        }
        // 무시되지 않았으면 글자 단위로 더 간 것이다.
        let fixed = await send(ignored ? jump.chars : jump.chars - jump.offset)
        guard !Task.isCancelled else { return }
        if fixed, jump.arrived(context()) { learn(byCharacter: true) }
    }

    /// 옆 문단으로 넘는다. 단위가 갈리는 글이 있으면 문단 끝까지 먼저 가서, 줄바꿈 하나만 남기고 넘는다.
    private func hop(_ offset: Int, up: Bool, column: CGFloat, before: String, after: String) -> Work? {
        let edge = Jump(offset - offset.signum(), before: before, after: after)
        guard edge.offset != edge.chars else {
            let hop = Hop(up: up, column: column, before: before, after: after, changes: changes)
            adjust(offset)
            return { [weak self] in _ = await self?.land(hop) }
        }
        return { [weak self] in
            await self?.measure(edge, remember: false)
            guard !Task.isCancelled, let self else { return }
            let (before, after) = self.context()
            let hop = Hop(up: up, column: column, before: before, after: after, changes: self.changes)
            self.adjust(offset.signum())
            guard await self.land(hop) else { return }
            // 글의 끝이었다. 원래 자리로 돌아간다.
            let (head, tail) = self.context()
            await self.measure(Jump(-edge.offset, before: head, after: tail), remember: false)
        }
    }

    /// 옮긴 뒤 앱이 알려 올 때까지 기다린다. 옮긴 직후의 문맥은 키보드가 짐작한 값이다.
    private func wait(since seen: Int) async {
        for _ in 0..<30 where changes == seen {
            try? await Task.sleep(for: .milliseconds(5))
        }
        // 알림이 온 뒤에도 문맥이 조금 늦게 바뀐다.
        try? await Task.sleep(for: .milliseconds(15))
        unsettled = false
    }

    /// 옮기고 기다린다. 앱이 알려 왔으면 true.
    @discardableResult
    private func send(_ offset: Int) async -> Bool {
        let seen = changes, original = context()
        adjust(offset)
        await wait(since: seen)
        // 문맥이 바뀌었는데 알림이 없으면 짐작한 값이다. 늦는 앱을 조금 더 기다린다.
        for _ in 0..<2 where changes == seen && context() != original && !Task.isCancelled { await wait(since: seen) }
        return changes != seen
    }

    /// 새 문단에서 칸을 맞춘다. 글의 처음이나 끝이라 넘지 못했으면 true.
    private func land(_ hop: Hop) async -> Bool {
        await wait(since: hop.changes)
        guard !Task.isCancelled else { return false }
        let (before, after) = context()
        // 글의 처음이나 끝이면 앱이 이동을 무시해 그대로다. 더 갈 곳이 없으니 같은 쪽으로 밀린 걸음도 버린다.
        if (before, after) == (hop.before, hop.after) {
            while case .line(let up)? = queue.first, up == hop.up { queue.removeFirst() }
            return true
        }
        guard hop.up || before.hasSuffix("\n") else { return false }
        let offset = layout.landing(up: hop.up, before: before, after: after, column: hop.column)
        if offset != 0, let work = go(Jump(offset, before: before, after: after)) { await work() }
        return false
    }
}
