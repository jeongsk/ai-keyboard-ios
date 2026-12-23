import UIKit
import XCTest

/// XCUITest로는 손가락 순서를 못 만들어서 터치 처리를 직접 부른다.
@MainActor
final class KeyboardViewTests: XCTestCase {
    private var view: KeyboardView!
    private var actions: [KeyAction] = []
    private final class Finger {}

    override func setUp() async throws {
        view = KeyboardView()
        view.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        view.layoutIfNeeded()
        actions = []
        view.onAction = { [unowned self] in actions.append($0) }
    }

    private func center(_ id: String) -> CGPoint {
        view.subviews.first { $0.accessibilityIdentifier == id }!.center
    }

    private func down(_ finger: Finger, _ id: String) { view.touchDown(ObjectIdentifier(finger), at: center(id)) }
    private func up(_ finger: Finger) { view.touchUp(ObjectIdentifier(finger)) }

    func testRolloverCommitsEarlierKeyInOrder() {
        let a = Finger(), b = Finger()
        down(a, "r")
        down(b, "k")
        XCTAssertEqual(actions, [.letter("r")])
        up(a)
        up(b)
        XCTAssertEqual(actions, [.letter("r"), .letter("k")])
    }

    func testHeldShiftCoversSeveralLetters() {
        let shift = Finger(), a = Finger(), b = Finger()
        down(shift, "shift")
        down(a, "r")
        up(a)
        down(b, "t")
        // 글자를 떼기 전에 shift를 먼저 떼도 그 글자는 shift 안에 들어간다.
        up(shift)
        up(b)
        XCTAssertEqual(actions, [.shift, .letter("r"), .letter("t"), .shiftRelease])
    }

    func testDragFromShiftTypesOneLetter() {
        let finger = Finger()
        down(finger, "shift")
        view.touchMove(ObjectIdentifier(finger), to: center("r"))
        up(finger)
        XCTAssertEqual(actions, [.shift, .letter("r"), .shiftRelease])
    }

    func testPlainShiftTap() {
        let finger = Finger()
        down(finger, "shift")
        up(finger)
        XCTAssertEqual(actions, [.shift, .shiftRelease])
    }

    private func drag(_ finger: Finger, by dx: CGFloat) {
        let start = center("delete")
        view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: start.x + dx, y: start.y))
    }

    func testSwipeDeleteArmsCancelsAndCommits() {
        var armed: [Bool] = []
        view.canSwipeDelete = { true }
        view.onLineArm = { armed.append($0) }
        let a = Finger()
        down(a, "delete")
        drag(a, by: -8)    // 아직 밀기가 아니다
        drag(a, by: -45)
        drag(a, by: -20)   // 되돌아오면 취소
        up(a)
        XCTAssertEqual(actions, [.deletePress, .cancelDelete])
        XCTAssertEqual(armed, [true, false])

        actions = []
        down(a, "delete")
        drag(a, by: -50)
        up(a)
        XCTAssertEqual(actions, [.deletePress, .deleteLine])

        actions = []
        down(a, "delete")
        up(a)
        XCTAssertEqual(actions, [.deletePress])
    }

    func testNoSwipeAfterRepeatStartsOrWhenNotAllowed() {
        view.canSwipeDelete = { true }
        let a = Finger()
        down(a, "delete")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.8))
        drag(a, by: -60)
        up(a)
        XCTAssertFalse(actions.contains(.deleteLine))
        XCTAssertTrue(actions.contains(.backspace))

        view.canSwipeDelete = { false }
        actions = []
        down(a, "delete")
        drag(a, by: -60)
        up(a)
        XCTAssertEqual(actions, [.deletePress])
    }
}
