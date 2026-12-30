import UIKit
import XCTest

/// 누른 손끝이 조금 밀려도 옆 글자가 들어가지 않는다.
@MainActor
final class KeySlipTests: XCTestCase {
    private var view: KeyboardView!
    private var actions: [KeyAction] = []
    private final class Finger {}

    override func setUp() async throws {
        view = KeyboardView()
        actions = []
        view.onAction = { [unowned self] in actions.append($0) }
        view.isVoiceOverRunning = { true } // 슬라이드 입력과 겹치지 않게 한다.
        resize(402)
    }

    private func resize(_ width: CGFloat) {
        view.frame = CGRect(x: 0, y: 0, width: width, height: view.preferredHeight(width: width))
        view.layoutIfNeeded()
    }

    private func frame(_ id: String) -> CGRect {
        view.subviews.first { $0.accessibilityIdentifier == id && !$0.isHidden }!.frame
    }

    private func center(_ id: String) -> CGPoint { CGPoint(x: frame(id).midX, y: frame(id).midY) }

    /// `start`를 누른 채 `points`를 차례로 지나 뗀다.
    private func drag(_ start: String, _ points: CGPoint...) -> [KeyAction] {
        actions = []
        let finger = Finger()
        view.touchDown(ObjectIdentifier(finger), at: center(start))
        for point in points { view.touchMove(ObjectIdentifier(finger), to: point) }
        view.touchUp(ObjectIdentifier(finger))
        return actions
    }

    /// `id`의 오른쪽 경계에서 `distance`만큼 밖.
    private func rightOf(_ id: String, _ distance: CGFloat) -> CGPoint {
        CGPoint(x: frame(id).maxX + distance, y: frame(id).midY)
    }

    private func leftOf(_ id: String, _ distance: CGFloat) -> CGPoint {
        CGPoint(x: frame(id).minX - distance, y: frame(id).midY)
    }

    /// 옆 키와의 경계(틈의 가운데)를 막 넘은 거리.
    private var justOver: CGFloat { (frame("w").minX - frame("q").maxX) / 2 + 1 }

    func testSmallSlipKeepsTheFirstKey() {
        XCTAssertEqual(drag("q", rightOf("q", justOver)), [.letter("q")])
        XCTAssertEqual(drag("q", rightOf("q", 13)), [.letter("q")])
        XCTAssertEqual(drag("w", leftOf("w", 13)), [.letter("w")])
    }

    func testClearPushTypesTheNeighbor() {
        XCTAssertEqual(drag("q", rightOf("q", 14.5)), [.letter("w")])
        XCTAssertEqual(drag("q", center("w")), [.letter("w")])
    }

    func testRowsUseTheSameRule() {
        for (start, dy) in [("e", CGFloat(1)), ("d", CGFloat(-1))] {
            let f = frame(start)
            let edge = dy > 0 ? f.maxY : f.minY
            let near = CGPoint(x: f.midX, y: edge + dy * 13)
            let far = CGPoint(x: f.midX, y: edge + dy * 14.5)
            XCTAssertEqual(drag(start, near), [.letter(Character(start))], start)
            // 그 자리를 처음부터 눌렀을 때의 글자가 들어간다.
            actions = []
            let finger = Finger()
            view.touchDown(ObjectIdentifier(finger), at: far)
            view.touchUp(ObjectIdentifier(finger))
            let other = actions
            XCTAssertNotEqual(other, [.letter(Character(start))], start)
            XCTAssertEqual(drag(start, far), other, start)
        }
    }

    func testAfterSwitchingTheNewKeyHolds() {
        XCTAssertEqual(drag("q", center("w"), leftOf("w", 13)), [.letter("w")])
        XCTAssertEqual(drag("q", center("w"), leftOf("w", 14.5)), [.letter("q")])
    }

    func testNumbersAndSymbolsUseTheSameRule() {
        for plane in [KeyboardState.Plane.numbers, .symbols] {
            view.state.plane = plane
            let (first, second) = plane == .numbers ? ("1", "2") : ("[", "]")
            XCTAssertEqual(drag(first, rightOf(first, 13)), [.symbol(first)])
            XCTAssertEqual(drag(first, rightOf(first, 14.5)), [.symbol(second)])
        }
    }

    func testSplitKeyboard() {
        view.splitEnabled = true
        resize(724)
        XCTAssertEqual(drag("e", rightOf("e", 13)), [.letter("e")])
        XCTAssertEqual(drag("e", rightOf("e", 14.5)), [.letter("r")])
        // 가운데 빈 곳으로 밀면 잡고 있던 키가 그대로다.
        XCTAssertEqual(drag("t", CGPoint(x: view.bounds.midX, y: center("t").y)), [.letter("t")])
    }

    /// shift·123에서 끌어다 떼기와 기능 키에서 시작한 터치는 경계를 넘으면 바로 옮긴다.
    func testOtherKeysSwitchAtTheBoundary() {
        let q = frame("q"), slip = justOver // 숫자판에는 q와 w가 없어 미리 잰다.
        let nearW = CGPoint(x: q.maxX + slip, y: q.midY)
        XCTAssertEqual(drag("shift", nearW), [.shift, .letter("w"), .shiftRelease])

        let shift = frame("shift"), z = frame("z")
        let nearZ = CGPoint(x: (shift.maxX + z.minX) / 2 + 1, y: z.midY)
        XCTAssertEqual(drag("shift", nearZ), [.shift, .letter("z"), .shiftRelease])

        view.state.plane = .letters
        let numbers = center("numbers")
        actions = []
        let finger = Finger()
        view.touchDown(ObjectIdentifier(finger), at: numbers)
        view.state.plane = .numbers // 컨트롤러가 하는 일
        view.layoutIfNeeded()
        let one = frame("1")
        view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: one.maxX + slip, y: one.midY))
        view.touchUp(ObjectIdentifier(finger))
        XCTAssertEqual(actions, [.numbers, .symbol("2"), .letters])
    }

    func testAlternateSurvivesASmallSlip() {
        view.longPressEnabled = true
        view.layoutIfNeeded()
        for (distance, expected) in [(CGFloat(13), KeyAction.symbol("1")), (14.5, .letter("w"))] {
            actions = []
            let finger = Finger()
            view.touchDown(ObjectIdentifier(finger), at: center("q"))
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
            view.touchMove(ObjectIdentifier(finger), to: rightOf("q", distance))
            view.touchUp(ObjectIdentifier(finger))
            XCTAssertEqual(actions, [expected])
        }
    }
}
