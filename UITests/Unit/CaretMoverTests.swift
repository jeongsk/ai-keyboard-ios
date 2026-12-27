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

        init(_ text: String, caret: Int) {
            self.text = text as NSString
            self.caret = caret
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
            return (head.substring(from: start), String(tail.prefix { $0 != "\n" }))
        }

        func adjust(_ offset: Int) {
            guard (0...text.length).contains(caret + offset) else { return }
            caret += offset
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(20))
                self.shown = self.caret
                self.changed()
            }
        }
    }

    private func mover(_ host: Host) -> CaretMover {
        let mover = CaretMover()
        mover.context = { host.context }
        mover.adjust = { host.adjust($0) }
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
