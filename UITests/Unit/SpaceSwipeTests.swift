import UIKit
import XCTest

/// 스페이스를 옆으로 밀어 한/영 전환하는 동작을 직접 터치로 확인한다.
@MainActor
final class SpaceSwipeTests: XCTestCase {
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
    private func up(_ finger: Finger, cancelled: Bool = false) {
        view.touchUp(ObjectIdentifier(finger), cancelled: cancelled)
    }

    private func drag(_ finger: Finger, dx: CGFloat, dy: CGFloat = 0) {
        let start = center("space")
        view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: start.x + dx, y: start.y + dy))
    }

    private func visibleSpaceTexts() -> [String] {
        guard let space = view.subviews.first(where: { $0.accessibilityIdentifier == "space" }) else { return [] }
        var texts: [String] = []
        func walk(_ node: UIView) {
            if let label = node as? UILabel, !label.isHidden, let text = label.text, !text.isEmpty {
                texts.append(text)
            }
            for child in node.subviews { walk(child) }
        }
        walk(space)
        return texts
    }

    func testSwipeLeftSwitchesLanguageWithoutSpace() {
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: -50)
        up(finger)
        XCTAssertEqual(actions, [.language])
    }

    func testSwipeRightSwitchesLanguageWithoutSpace() {
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: 50)
        up(finger)
        XCTAssertEqual(actions, [.language])
    }

    func testThirtyNinePointsStillTypesSpace() {
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: 39)
        up(finger)
        XCTAssertEqual(actions, [.space])
    }

    func testMostlyVerticalMoveDoesNotSwitch() {
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: 50, dy: 70)
        up(finger)
        XCTAssertEqual(actions, [.space])
    }

    func testReturnCancelsSwipe() {
        var armed: [Bool] = []
        view.onSpaceArm = { armed.append($0) }
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: 50)
        drag(finger, dx: 20) // 누른 자리 쪽으로 되돌아옴
        up(finger)
        XCTAssertTrue(actions.isEmpty)
        XCTAssertEqual(armed, [true, false])
    }

    func testReturnThenSwipeAgainRearms() {
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: 50)
        drag(finger, dx: 20)
        drag(finger, dx: 50)
        up(finger)
        XCTAssertEqual(actions, [.language])
    }

    func testArmedStaysWithoutCursorAfterDelay() {
        var moves: [Int] = []
        var ends = 0
        view.onCursorMove = { dx, _ in moves.append(dx) }
        view.onCursorEnd = { ends += 1 }
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: 50)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
        drag(finger, dx: 55)
        up(finger)
        XCTAssertEqual(actions, [.language])
        XCTAssertTrue(moves.isEmpty)
        XCTAssertEqual(ends, 0)
    }

    func testLongPressThenDragMovesCursorOnly() {
        var moves: [Int] = []
        var ends = 0
        view.onCursorMove = { dx, _ in moves.append(dx) }
        view.onCursorEnd = { ends += 1 }
        let finger = Finger()
        down(finger, "space")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
        drag(finger, dx: 60)
        up(finger)
        XCTAssertTrue(actions.isEmpty)
        XCTAssertFalse(moves.isEmpty)
        XCTAssertEqual(ends, 1)
    }

    func testOtherKeyWhileArmedSwitchesThenTypesOnce() {
        let space = Finger(), letter = Finger()
        down(space, "space")
        drag(space, dx: 50)
        down(letter, "r")
        XCTAssertEqual(actions, [.language])
        up(letter)
        up(space)
        XCTAssertEqual(actions, [.language, .letter("r")])
        XCTAssertEqual(actions.filter { $0 == .language }.count, 1)
    }

    func testOtherKeyAfterDisarmDoesNothingForSpace() {
        let space = Finger(), letter = Finger()
        down(space, "space")
        drag(space, dx: 50)
        drag(space, dx: 20)
        down(letter, "r")
        up(letter)
        up(space)
        XCTAssertEqual(actions, [.letter("r")])
    }

    func testCancelledTouchDoesNothingAndRestoresDisplay() {
        var armed: [Bool] = []
        view.onSpaceArm = { armed.append($0) }
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: 50)
        XCTAssertEqual(visibleSpaceTexts(), ["English"])
        up(finger, cancelled: true)
        XCTAssertTrue(actions.isEmpty)
        XCTAssertEqual(armed, [true, false])
        XCTAssertEqual(visibleSpaceTexts(), ["한"])
    }

    func testDisabledSettingTypesSpace() {
        view.spaceSwipeEnabled = false
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: 60)
        up(finger)
        XCTAssertEqual(actions, [.space])
    }

    func testPromptShowsTargetLanguageWhileArmed() {
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: 50)
        XCTAssertEqual(visibleSpaceTexts(), ["English"])
        drag(finger, dx: 20)
        XCTAssertEqual(visibleSpaceTexts(), ["한"])
        drag(finger, dx: 50)
        XCTAssertEqual(visibleSpaceTexts(), ["English"])
        up(finger)
        XCTAssertEqual(actions, [.language])
        XCTAssertEqual(visibleSpaceTexts(), ["한"])

        // 영문 자판에서는 한국어를 보여 준다.
        var state = view.state
        state.korean = false
        view.state = state
        actions = []
        down(finger, "space")
        drag(finger, dx: -50)
        XCTAssertEqual(visibleSpaceTexts(), ["한국어"])
        up(finger)
        XCTAssertEqual(actions, [.language])
        XCTAssertEqual(visibleSpaceTexts(), ["A"])
    }

    /// 자동 대문자나 늦게 온 문맥 때문에 판이 다시 그려지는 상황.
    private func redraw() {
        var state = view.state
        state.shifted.toggle()
        view.state = state
    }

    func testRedrawWhileHoldingStillTypesSpace() {
        let finger = Finger()
        down(finger, "space")
        redraw()
        up(finger)
        XCTAssertEqual(actions, [.space])
    }

    func testRedrawWhileArmedKeepsPromptAndSwitchesOnce() {
        let finger = Finger()
        down(finger, "space")
        drag(finger, dx: 50)
        redraw()
        XCTAssertEqual(visibleSpaceTexts(), ["English"])
        up(finger)
        XCTAssertEqual(actions, [.language])
        XCTAssertEqual(visibleSpaceTexts(), ["한"])
    }

    func testRedrawWhileHoldingStillMovesCursor() {
        var moves: [Int] = []
        view.onCursorMove = { dx, _ in moves.append(dx) }
        let finger = Finger()
        down(finger, "space")
        redraw()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
        drag(finger, dx: 60)
        up(finger)
        XCTAssertTrue(actions.isEmpty)
        XCTAssertFalse(moves.isEmpty)
    }

    func testNumberPlanesHaveNoSecondLanguageKey() {
        func frame(_ id: String) -> CGRect? { view.subviews.first { $0.accessibilityIdentifier == id }?.frame }
        let space = frame("space")
        let languageEnd = frame("language")!.maxX
        for plane in [KeyboardState.Plane.numbers, .symbols] {
            view.state.plane = plane
            XCTAssertNil(frame("language"))
            XCTAssertEqual(frame("space"), space)
            XCTAssertEqual(frame("numbers")!.maxX, languageEnd, accuracy: 0.5)
        }
        view.state.plane = .letters
        XCTAssertNotNil(frame("language"))
    }
}
