import UIKit
import XCTest

/// 슬라이드 입력이 켜졌을 때의 경로와, 다른 손동작과 부딪치지 않는지 직접 터치로 본다.
@MainActor
final class SlideTests: XCTestCase {
    private var view: KeyboardView!
    private var actions: [KeyAction] = []
    private var slides: [SlidePath] = []
    private var downs = 0
    private final class Finger {}

    override func setUp() async throws {
        view = KeyboardView()
        view.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        view.layoutIfNeeded()
        actions = []
        slides = []
        downs = 0
        view.onAction = { [unowned self] in actions.append($0) }
        view.onSlide = { [unowned self] in slides.append($0) }
        view.onTouchDown = { [unowned self] in downs += 1 }
        view.isVoiceOverRunning = { false }
        view.slideEnabled = true
    }

    private func center(_ id: String) -> CGPoint {
        view.subviews.first { $0.accessibilityIdentifier == id }!.center
    }

    private func down(_ finger: Finger, _ id: String) { view.touchDown(ObjectIdentifier(finger), at: center(id)) }
    private func up(_ finger: Finger, cancelled: Bool = false) { view.touchUp(ObjectIdentifier(finger), cancelled: cancelled) }

    /// 키들을 10단계씩 이어 지난다.
    private func move(_ finger: Finger, _ ids: String...) {
        for (from, to) in zip(ids, ids.dropFirst()) {
            let a = center(from), b = center(to)
            for step in 1...10 {
                let t = CGFloat(step) / 10
                view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
    }

    private var trails: Int { view.subviews.filter { $0 is SlideTrailView }.count }

    func testSlideReportsPathOnce() {
        let finger = Finger()
        down(finger, "h")
        move(finger, "h", "e", "l", "o")
        XCTAssertEqual(trails, 1)
        up(finger)
        XCTAssertEqual(actions, [])
        XCTAssertEqual(slides.count, 1)
        XCTAssertEqual(slides[0].points.first, center("h"))
        XCTAssertEqual(slides[0].points.last, center("o"))
        XCTAssertEqual(slides[0].centers.count, 26)
        XCTAssertEqual(slides[0].centers["p"], center("p"))
        XCTAssertEqual(slides[0].pitch, 39.47, accuracy: 0.1)
        XCTAssertEqual(downs, 1, "키 소리와 진동은 누를 때 한 번만")
    }

    /// 가까운 키만 도는 단어도 시작된다.
    func testShortLoopIsASlide() {
        let finger = Finger()
        down(finger, "w")
        move(finger, "w", "a", "s")
        up(finger)
        XCTAssertEqual(slides.count, 1)
        XCTAssertEqual(actions, [])
    }

    func testSlipToNeighborTypesThatKey() {
        for (from, to) in [("e", "r"), ("e", "d"), ("d", "e"), ("g", "v")] {
            actions = []
            let finger = Finger()
            down(finger, from)
            move(finger, from, to)
            up(finger)
            XCTAssertEqual(actions, [.letter(Character(to))], "\(from)→\(to)")
        }
        XCTAssertEqual(slides, [])
    }

    /// 누른 채 손끝이 떨려도 슬라이드가 아니다.
    func testTremblingFingerIsATap() {
        let finger = Finger()
        down(finger, "f")
        let start = center("f")
        for i in 0..<200 { view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: start.x + (i % 2 == 0 ? 2 : -2), y: start.y)) }
        up(finger)
        XCTAssertEqual(actions, [.letter("f")])
        XCTAssertEqual(slides, [])
    }

    func testRolloverStillTypesBothLetters() {
        let a = Finger(), b = Finger()
        down(a, "r")
        down(b, "k")
        move(a, "r", "p")
        // 첫 손가락이 남아 있는 동안 시작한 손가락은 예전처럼 끌기다.
        move(b, "k", "a")
        up(a)
        up(b)
        XCTAssertEqual(actions, [.letter("r"), .letter("a")])
        XCTAssertEqual(slides, [])
        XCTAssertEqual(trails, 0)
    }

    /// 긋는 중에 다른 키를 누르면 단어를 먼저 넣는다.
    func testSecondFingerFinishesSlideFirst() {
        let a = Finger(), b = Finger()
        var order: [String] = []
        view.onSlide = { _ in order.append("slide") }
        view.onAction = { order.append("\($0)") }
        down(a, "h")
        move(a, "h", "e", "l")
        down(b, "space")
        move(a, "l", "o")
        up(a)
        up(b)
        XCTAssertEqual(order, ["slide", "space"])
    }

    /// 다른 키 위에서 떼어도 그 키의 동작은 나가지 않는다.
    func testEndingOnFunctionKeysDoesNothingElse() {
        for id in ["delete", "shift", "space", "language", "numbers", "return"] {
            actions = []
            slides = []
            let finger = Finger()
            down(finger, "t")
            move(finger, "t", id)
            up(finger)
            XCTAssertEqual(actions, [], id)
            XCTAssertEqual(slides.count, 1, id)
        }
    }

    func testCancelledSlideInsertsNothing() {
        let finger = Finger()
        down(finger, "h")
        move(finger, "h", "e", "l")
        up(finger, cancelled: true)
        XCTAssertEqual(trails, 0)

        // 긋는 중에 끄거나 패널이 덮어도 넣지 않는다.
        down(finger, "h")
        move(finger, "h", "e", "l")
        view.slideEnabled = false
        up(finger)
        view.slideEnabled = true
        down(finger, "h")
        move(finger, "h", "e", "l")
        view.cover = UIView()
        up(finger)
        XCTAssertEqual(trails, 0)
        XCTAssertEqual(slides, [])
        XCTAssertEqual(actions, [])
    }

    /// 글자 키가 아닌 곳에서 시작한 손동작은 켜져 있어도 그대로다.
    func testOtherGesturesAreUntouched() {
        view.canSwipeDelete = { true }
        let finger = Finger()
        down(finger, "delete")
        move(finger, "delete", "v")
        up(finger)
        XCTAssertEqual(actions, [.deletePress, .deleteLine])

        actions = []
        down(finger, "space")
        view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: center("space").x + 60, y: center("space").y))
        up(finger)
        XCTAssertEqual(actions, [.language])

        actions = []
        down(finger, "shift")
        move(finger, "shift", "p")
        up(finger)
        XCTAssertEqual(actions, [.shift, .letter("p"), .shiftRelease])

        actions = []
        down(finger, "numbers")
        view.state.plane = .numbers
        move(finger, "numbers", "1")
        up(finger)
        XCTAssertEqual(actions, [.numbers, .symbol("1"), .letters])

        // 숫자판의 키에서는 시작하지 않는다.
        actions = []
        down(finger, "1")
        move(finger, "1", "8")
        up(finger)
        XCTAssertEqual(actions, [.symbol("8")])

        // 스페이스를 누른 채 커서 옮기기
        view.state.plane = .letters
        actions = []
        var moved = 0
        view.onCursorMove = { dx, _ in moved += dx }
        down(finger, "space")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.6))
        view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: center("space").x + 90, y: center("space").y))
        up(finger)
        XCTAssertEqual(moved, 10)
        XCTAssertEqual(actions, [])

        // 한/영 키 길게 누르기
        var opened = 0
        view.onMenuFeedback = { opened += 1 }
        down(finger, "language")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.6))
        up(finger)
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(slides, [])
    }

    /// 꺼져 있거나 VoiceOver가 켜져 있으면 멀리 끌어도 예전처럼 마지막 키 하나다.
    func testOffKeepsOldDrag() {
        XCTAssertFalse(KeyboardView().slideEnabled)
        for voiceOver in [false, true] {
            view.slideEnabled = voiceOver
            view.isVoiceOverRunning = { voiceOver }
            actions = []
            let finger = Finger()
            down(finger, "h")
            move(finger, "h", "e", "l", "o")
            XCTAssertEqual(trails, 0)
            up(finger)
            XCTAssertEqual(actions, [.letter("o")])
        }
        XCTAssertEqual(slides, [])
    }
}
