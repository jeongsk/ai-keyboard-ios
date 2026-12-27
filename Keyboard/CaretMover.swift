import CoreText
import UIKit

/// 글을 줄로 나눠 커서가 한 줄 위나 아래로 갈 거리를 잰다. 거리와 길이는 모두 UTF-16 단위다(`adjustTextPosition`과 같다).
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

/// 스페이스를 길게 누른 채 끄는 동안 커서를 옮긴다.
/// 문단을 넘으면 앱이 새 문맥을 보낼 때까지 기다려야 하므로 걸음을 줄 세워 하나씩 옮긴다.
@MainActor
final class CaretMover {
    var context: () -> (before: String, after: String) = { ("", "") }
    var adjust: (Int) -> Void = { _ in }
    var layout = CaretLayout(width: 370)

    private enum Move { case side(Int), line(up: Bool) }
    private var queue: [Move] = []
    private var task: Task<Void, Never>?
    /// 위아래로 이어 갈 때 지키는 가로 자리. 짧은 줄을 지나도 돌아온다.
    private var column: CGFloat?
    private var changes = 0
    private var idle: (() -> Void)?

    /// 앱이 글이나 커서가 바뀌었다고 알렸다.
    func contextChanged() { changes += 1 }

    func move(dx: Int, dy: Int) {
        for _ in 0..<abs(dy) { queue.append(.line(up: dy < 0)) }
        if dx != 0 { queue.append(.side(dx)) }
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

    private func run() {
        guard task == nil else { return }
        // 기다릴 일이 없는 걸음은 바로 옮긴다.
        while !queue.isEmpty {
            guard let hop = perform(queue.removeFirst()) else { continue }
            task = Task { [weak self] in
                await self?.land(hop)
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

    private func perform(_ move: Move) -> Hop? {
        switch move {
        case .side(let steps):
            column = nil
            for _ in 0..<abs(steps) {
                let (before, after) = context()
                adjust(CaretLayout.side(left: steps < 0, before: before, after: after))
            }
        case .line(let up):
            let (before, after) = context()
            let column = column ?? layout.column(before: before, after: after)
            self.column = column
            switch layout.step(up: up, before: before, after: after, column: column) {
            case .stay: break
            case .move(let offset): adjust(offset)
            case .hop(let offset):
                let hop = Hop(up: up, column: column, before: before, after: after, changes: changes)
                adjust(offset)
                return hop
            }
        }
        return nil
    }

    private func land(_ hop: Hop) async {
        // 옮긴 직후의 문맥은 키보드가 짐작한 값이라, 앱이 알려 줄 때까지 기다린다.
        for _ in 0..<30 where changes == hop.changes {
            try? await Task.sleep(for: .milliseconds(5))
        }
        // 알림이 온 뒤에도 문맥이 조금 늦게 바뀐다.
        try? await Task.sleep(for: .milliseconds(15))
        guard !Task.isCancelled else { return }
        let (before, after) = context()
        // 글의 처음이나 끝이면 앱이 이동을 무시해 그대로다. 더 갈 곳이 없으니 같은 쪽으로 밀린 걸음도 버린다.
        if (before, after) == (hop.before, hop.after) {
            while case .line(let up)? = queue.first, up == hop.up { queue.removeFirst() }
            return
        }
        guard hop.up || before.hasSuffix("\n") else { return }
        let offset = layout.landing(up: hop.up, before: before, after: after, column: hop.column)
        if offset != 0 { adjust(offset) }
    }
}
