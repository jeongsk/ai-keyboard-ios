import UIKit
import XCTest

/// 스페이스를 길게 눌러 커서를 옮기는 거리 계산과, 끄는 손동작.
@MainActor
final class CaretMoverTests: XCTestCase {
    /// iOS에서 잰 대로 흉내 낸 글 칸: 앞은 이전 문단까지, 뒤는 이 문단 끝까지만 알려 주고, 글을 벗어나는 이동은 무시하며, 새 문맥은 늦게 온다.
    @MainActor
    private final class Host {
        let text: NSString
        var caret: Int
        var shown: Int
        var changed: () -> Void = {}
        /// Safari처럼 `adjustTextPosition`을 글자 단위로 센다.
        var byCharacter: Bool
        /// Safari처럼 문맥을 앞뒤로 이 글자 수까지만 알려 준다.
        var limit = Int.max
        var document: UUID? = UUID()
        /// 옮긴 뒤 새 문맥을 알려 주기까지 걸리는 시간.
        var delay = 20
        /// 커서가 섰던 자리와 받은 이동.
        private(set) var visited: [Int] = []
        private(set) var offsets: [Int] = []

        init(_ text: String, caret: Int, byCharacter: Bool = false) {
            self.text = text as NSString
            self.caret = caret
            self.byCharacter = byCharacter
            shown = caret
        }

        var context: (before: String, after: String) {
            let head = text.substring(to: shown) as NSString
            var start = 0
            let last = head.range(of: "\n", options: .backwards)
            if last.location != NSNotFound {
                let previous = head.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: last.location))
                start = previous.location == NSNotFound ? 0 : previous.location + 1
            }
            let tail = text.substring(from: shown)
            return (String(head.substring(from: start).suffix(limit)), String(tail.prefix { $0 != "\n" }.prefix(limit)))
        }

        private func target(_ offset: Int) -> Int? {
            guard byCharacter else { return (0...text.length).contains(caret + offset) ? caret + offset : nil }
            let all = text as String
            let count = text.substring(to: caret).count + offset
            return (0...all.count).contains(count) ? all.prefix(count).utf16.count : nil
        }

        func adjust(_ offset: Int) {
            offsets.append(offset)
            guard let target = target(offset) else { return }
            // 키보드는 아는 글 안의 이동이면 UTF-16으로 짐작한 문맥을 바로 보여 준다.
            let known = context
            if (-known.before.utf16.count...known.after.utf16.count).contains(offset) {
                shown = min(max(shown + offset, 0), text.length)
            }
            caret = target
            visited.append(target)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(self.delay))
                self.shown = self.caret
                self.changed()
            }
        }
    }

    private func mover(_ host: Host) -> CaretMover {
        let mover = CaretMover()
        mover.context = { host.context }
        mover.adjust = { host.adjust($0) }
        mover.document = { host.document }
        host.changed = { [weak mover] in mover?.contextChanged() }
        return mover
    }

    /// 한 걸음씩 옮기고 커서 자리를 모은다.
    private func walk(_ host: Host, _ steps: [(Int, Int)]) async -> [Int] {
        let mover = mover(host)
        var carets: [Int] = []
        for (dx, dy) in steps {
            mover.move(dx: dx, dy: dy)
            try? await Task.sleep(for: .milliseconds(dy == 0 ? 60 : 260))
            carets.append(host.caret)
        }
        return carets
    }

    func testMovesBetweenParagraphsKeepingTheColumn() async {
        // 가운데 줄이 짧아도 세 번째 줄에서 원래 칸으로 돌아온다.
        let host = Host("가나다라마\n바사\n아자차카타", caret: 4)
        let carets = await walk(host, [(0, 1), (0, 1), (0, 1), (0, -1), (0, -1), (0, -1)])
        XCTAssertEqual(carets, [8, 13, 13, 8, 4, 4], "끝과 처음에서는 그대로 있는다")
    }

    func testCrossesEmptyLines() async {
        let host = Host("가나다\n\n라마바", caret: 2)
        let carets = await walk(host, [(0, 1), (0, 1), (0, -1), (0, -1)])
        XCTAssertEqual(carets, [4, 7, 4, 2])
    }

    /// 빠르게 끌어 한꺼번에 온 걸음도 순서대로 옮긴다.
    func testQueuedStepsRunInOrder() async {
        let host = Host("가나다\n라마바\n사아자\n차카타", caret: 1)
        let mover = mover(host)
        mover.move(dx: 0, dy: 3)
        mover.move(dx: 1, dy: 0)
        await withCheckedContinuation { done in mover.finish { done.resume() } }
        XCTAssertEqual(host.caret, 14)
    }

    /// 다른 키를 누르면 남은 걸음은 버린다.
    func testCancelDropsQueuedSteps() async {
        let host = Host("가나다\n라마바\n사아자", caret: 1)
        let mover = mover(host)
        mover.move(dx: 0, dy: 2)
        mover.cancel()
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(host.caret, 4)
    }

    // MARK: 이모지

    private static let emoji = "ab👨‍👩‍👧c👍d🇰🇷ef"

    /// 옮기고 다 끝날 때까지 기다린 뒤의 커서 자리.
    private func move(_ mover: CaretMover, _ host: Host, dx: Int = 0, dy: Int = 0) async -> Int {
        mover.move(dx: dx, dy: dy)
        await withCheckedContinuation { done in mover.finish { done.resume() } }
        try? await Task.sleep(for: .milliseconds(60))
        return host.caret
    }

    private func assertWhole(_ host: Host, _ message: String = "", line: UInt = #line) {
        let text = host.text
        for caret in host.visited where !host.byCharacter && caret < text.length {
            XCTAssertEqual(text.rangeOfComposedCharacterSequence(at: caret).location, caret, "이모지 가운데 \(message)", line: line)
        }
    }

    func testStepsSidewaysAcrossEmojiInBothUnits() async {
        for byCharacter in [false, true] {
            let host = Host(Self.emoji, caret: 0, byCharacter: byCharacter)
            let mover = mover(host)
            var carets: [Int] = []
            for dx in Array(repeating: 1, count: 10) + Array(repeating: -1, count: 10) {
                carets.append(await move(mover, host, dx: dx))
            }
            XCTAssertEqual(carets, [1, 2, 10, 11, 13, 14, 18, 19, 20, 20, 19, 18, 14, 13, 11, 10, 2, 1, 0, 0], "글자 단위 \(byCharacter)")
            assertWhole(host)
        }
    }

    func testManyStepsAtOnceAcrossEmojiInBothUnits() async {
        for byCharacter in [false, true] {
            let host = Host(Self.emoji, caret: 0, byCharacter: byCharacter)
            let mover = mover(host)
            let right = await move(mover, host, dx: 6)
            let left = await move(mover, host, dx: -4)
            XCTAssertEqual([right, left], [14, 2], "글자 단위 \(byCharacter)")
            assertWhole(host)
        }
    }

    /// 남은 글자 수보다 UTF-16 거리가 길면 글자 단위 칸은 이동을 무시한다.
    func testLastEmojiBeforeTheEnd() async {
        for byCharacter in [false, true] {
            let host = Host("abc👨‍👩‍👧", caret: 3, byCharacter: byCharacter)
            let mover = mover(host)
            let right = await move(mover, host, dx: 1)
            let left = await move(mover, host, dx: -1)
            XCTAssertEqual([right, left], [11, 3], "글자 단위 \(byCharacter)")
        }
    }

    /// 같은 이모지가 이어지면 지나친 자리의 문맥도 가려던 자리와 비슷하다.
    func testRepeatedEmoji() async {
        for byCharacter in [false, true] {
            let host = Host("👍👍👍👍👍👍", caret: 0, byCharacter: byCharacter)
            let mover = mover(host)
            var carets: [Int] = []
            for dx in [1, 1, 1, -1] { carets.append(await move(mover, host, dx: dx)) }
            XCTAssertEqual(carets, [2, 4, 6, 4], "글자 단위 \(byCharacter)")
        }
    }

    /// 남은 글자보다 긴 이동은 무시된다. 같은 이모지가 이어져 도착한 것처럼 보여도 속지 않는다.
    func testIgnoredMoveBetweenRepeatedFlags() async {
        for byCharacter in [false, true] {
            let host = Host("🇰🇷🇰🇷🇰🇷", caret: 4, byCharacter: byCharacter)
            let mover = mover(host)
            var carets: [Int] = []
            for dx in [1, 1, -1, -1, -1] { carets.append(await move(mover, host, dx: dx)) }
            XCTAssertEqual(carets, [8, 12, 8, 4, 0], "글자 단위 \(byCharacter)")
        }
    }

    /// 앱이 늦게 알려 오면 키보드가 짐작한 문맥으로 단위를 정하지 않는다.
    func testSlowFieldIsNotMistakenForUTF16() async {
        let host = Host("ab👨‍👩‍👧cd👨‍👩‍👧efghijklmnopqrstuvwxyz", caret: 2, byCharacter: true)
        host.delay = 250
        let mover = mover(host)
        var carets: [Int] = []
        for dx in [1, 2, 1] {
            mover.move(dx: dx, dy: 0)
            try? await Task.sleep(for: .milliseconds(1200))
            carets.append(host.caret)
        }
        XCTAssertEqual(carets, [10, 12, 20])
    }

    /// 단위를 알면 문맥이 이상하게 와도 되돌리지 않는다.
    func testKnownUnitIsNotCorrected() async {
        let host = Host("abc\nd👨‍👩‍👧e👍f\nghi", caret: 5)
        let mover = mover(host)
        _ = await move(mover, host, dx: 1)
        let seen = host.offsets.count
        mover.context = {
            let now = host.context
            return host.offsets.count > seen ? (now.before + " ", now.after) : now
        }
        mover.move(dx: 0, dy: 1)
        try? await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(Array(host.offsets.dropFirst(seen).prefix(2)), [4, 1])
    }

    func testMovesUpAndDownAcrossEmojiInBothUnits() async {
        let texts: [(String, Int)] = [
            ("ab👨‍👩‍👧cdef\nghijklm\nnopqrst", 13),
            ("abcdefg\nhi👨‍👩‍👧jklm\nnopqrst", 18),
            ("abc👍def\n🇰🇷ghij\nk👨‍👩‍👧lmnop", 6),
            ("👨‍👩‍👧👍\n\nab🇰🇷\n👍", 8),
        ]
        for (text, caret) in texts {
            var results: [[Int]] = []
            for byCharacter in [false, true] {
                let host = Host(text, caret: caret, byCharacter: byCharacter)
                let mover = mover(host)
                var carets: [Int] = []
                for dy in [1, 1, 1, 1, -1, -1, -1, -1] { carets.append(await move(mover, host, dy: dy)) }
                assertWhole(host, text)
                results.append(carets)
            }
            XCTAssertEqual(results[1], results[0], text)
        }
    }

    /// 문단을 넘으면 옆 문단에 서고, 글의 처음과 끝에서는 원래 자리에 있는다.
    func testEmojiParagraphHopsAndTextEnds() async {
        for byCharacter in [false, true] {
            let host = Host("👨‍👩‍👧abcd\n👨‍👩‍👧abcd", caret: 10, byCharacter: byCharacter)
            let mover = mover(host)
            let top = await move(mover, host, dy: -1)
            let down = await move(mover, host, dy: 1)
            let bottom = await move(mover, host, dy: 1)
            let up = await move(mover, host, dy: -1)
            XCTAssertEqual([top, down, bottom, up], [10, 23, 23, 10], "글자 단위 \(byCharacter)")
            assertWhole(host)
        }
    }

    func testQueuedLineAndSideStepsWithEmoji() async {
        for byCharacter in [false, true] {
            let host = Host("👍가나\n👍라마\n👍사아\n👍차카", caret: 2, byCharacter: byCharacter)
            let mover = mover(host)
            mover.move(dx: 0, dy: 3)
            mover.move(dx: 2, dy: 0)
            let caret = await move(mover, host)
            XCTAssertEqual(caret, 19, "글자 단위 \(byCharacter)")
        }
    }

    /// 긴 문단은 문맥이 잘려 온다.
    func testTruncatedContext() async {
        let text = String(repeating: "abcdefghij", count: 15) + "👨‍👩‍👧" + String(repeating: "klmnopqrst", count: 15)
        for byCharacter in [false, true] {
            let host = Host(text, caret: 150, byCharacter: byCharacter)
            host.limit = 100
            let mover = mover(host)
            let right = await move(mover, host, dx: 1)
            let left = await move(mover, host, dx: -1)
            XCTAssertEqual([right, left], [158, 150], "글자 단위 \(byCharacter)")
        }
    }

    /// 알아낸 단위는 같은 글 칸에서만 쓴다.
    func testForgetsTheUnitWhenTheFieldChanges() async {
        let host = Host("👍👨‍👩‍👧🇰🇷abcdefgh", caret: 0, byCharacter: true)
        let mover = mover(host)
        _ = await move(mover, host, dx: 1)
        var seen = host.offsets.count
        _ = await move(mover, host, dx: 1)
        XCTAssertEqual(Array(host.offsets.dropFirst(seen)), [1], "아는 단위로 한 번에 옮긴다")

        host.byCharacter = false
        host.document = UUID()
        seen = host.offsets.count
        let caret = await move(mover, host, dx: 1)
        XCTAssertEqual(caret, 14)
        XCTAssertEqual(Array(host.offsets.dropFirst(seen)), [4])
    }

    func testDoesNotRememberTheUnitWithoutADocument() async {
        let host = Host("👍👨‍👩‍👧abcdefghij", caret: 0, byCharacter: true)
        host.document = nil
        let mover = mover(host)
        _ = await move(mover, host, dx: 1)
        let seen = host.offsets.count
        let caret = await move(mover, host, dx: 1)
        XCTAssertEqual(caret, 10)
        XCTAssertEqual(Array(host.offsets.dropFirst(seen)), [8, -7], "다시 잰다")
    }

    func testDoesNotStopInsideEmoji() async {
        let host = Host("가👨‍👩‍👧나", caret: 1)
        let carets = await walk(host, [(1, 0), (1, 0), (-1, 0), (-1, 0)])
        XCTAssertEqual(carets, [9, 10, 9, 1])

        let lines = Host("가나다라\n👨‍👩‍👧👨‍👩‍👧👨‍👩‍👧", caret: 2)
        let down = await walk(lines, [(0, 1)])
        XCTAssertTrue([5, 13, 21, 29].contains(down[0]), "\(down)")
    }

    /// 한 문단이 칸 폭에서 꺾이면 화면 줄을 따라 움직인다.
    func testMovesWithinAWrappedParagraph() {
        let layout = CaretLayout(width: 370)
        let text = String(repeating: "가나다라마 바사아자차 ", count: 10)
        let before = String(text.prefix(60)), after = String(text.dropFirst(60))
        let column = layout.column(before: before, after: after)
        guard case .move(let up) = layout.step(up: true, before: before, after: after, column: column),
              case .move(let down) = layout.step(up: false, before: before, after: after, column: column) else {
            return XCTFail("같은 문단 안에서 옮겨야 한다")
        }
        XCTAssertTrue((-30 ... -15).contains(up), "\(up)")
        XCTAssertTrue((15 ... 30).contains(down), "\(down)")
    }

    func testEmptyFieldStays() {
        XCTAssertEqual(CaretLayout(width: 370).step(up: true, before: "", after: "", column: 0), .stay)
    }

    // MARK: 손동작

    private final class Finger {}

    /// 스페이스를 길게 누른 뒤 지난 자리마다 옮긴 (글자, 줄)의 합.
    private func drag(_ points: [CGVector]) -> (dx: Int, dy: Int) {
        let view = KeyboardView()
        view.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        view.layoutIfNeeded()
        var total = (dx: 0, dy: 0)
        view.onCursorMove = { total.dx += $0; total.dy += $1 }
        let finger = Finger()
        let start = view.subviews.first { $0.accessibilityIdentifier == "space" }!.center
        view.touchDown(ObjectIdentifier(finger), at: start)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        for point in points {
            view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: start.x + point.dx, y: start.y + point.dy))
        }
        view.touchUp(ObjectIdentifier(finger))
        return total
    }

    func testDraggingUpAndDownMovesLines() {
        XCTAssertTrue(drag((1...40).map { CGVector(dx: 0, dy: -$0) }) == (0, -2))
        XCTAssertTrue(drag((1...40).map { CGVector(dx: 0, dy: $0) }) == (0, 2))
        // 대각선은 둘 다 움직인다.
        let diagonal = drag((1...60).map { CGVector(dx: $0, dy: -$0) })
        XCTAssertGreaterThan(diagonal.dx, 3)
        XCTAssertLessThan(diagonal.dy, 0)
    }

    /// 옆으로 길게 끌 때 조금 기울어도 줄이 바뀌지 않는다.
    func testSlightSlopeStaysOnTheLine() {
        let sideways = drag((1...140).map { CGVector(dx: Double($0), dy: Double($0) * -0.25) })
        XCTAssertEqual(sideways.dy, 0)
        XCTAssertEqual(sideways.dx, 15)
    }
}
