import UIKit
import XCTest

/// 글자 키를 길게 눌러 숫자·기호 넣기. 다른 손동작과 부딪치지 않는지 직접 터치로 본다.
@MainActor
final class LongPressTests: XCTestCase {
    private var view: KeyboardView!
    private var actions: [KeyAction] = []
    private var slides = 0
    private final class Finger {}

    override func setUp() async throws {
        view = KeyboardView()
        view.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        view.layoutIfNeeded()
        actions = []
        slides = 0
        view.onAction = { [unowned self] in actions.append($0) }
        view.onSlide = { [unowned self] _ in slides += 1 }
        view.isVoiceOverRunning = { false }
        view.longPressEnabled = true
    }

    private func key(_ id: String) -> UIView { view.subviews.first { $0.accessibilityIdentifier == id }! }
    private func down(_ finger: Finger, _ id: String) { view.touchDown(ObjectIdentifier(finger), at: key(id).center) }
    private func move(_ finger: Finger, to id: String) { view.touchMove(ObjectIdentifier(finger), to: key(id).center) }
    private func up(_ finger: Finger, cancelled: Bool = false) { view.touchUp(ObjectIdentifier(finger), cancelled: cancelled) }
    private func wait(_ seconds: TimeInterval = 0.5) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
    private func labels(in view: UIView) -> [String] {
        view.subviews.flatMap { labels(in: $0) + [($0 as? UILabel)?.text].compactMap { $0 } }
    }

    func testHoldTypesAlternateOnRelease() {
        for (id, text) in [("q", "1"), ("r", "4"), ("p", "0"), ("a", "-"), ("l", "@"), ("c", "?"), ("v", "!"), ("m", "~")] {
            actions = []
            let finger = Finger()
            down(finger, id)
            wait()
            XCTAssertEqual(actions, [], "떼기 전에는 넣지 않는다")
            up(finger)
            XCTAssertEqual(actions, [.symbol(text)])
        }
    }

    /// 한글과 영문 자판의 26개 키 모두, 모서리에 적힌 글자가 그대로 들어간다.
    func testEveryKeyTypesTheHintItShows() {
        view.showsHints = true
        for korean in [true, false] {
            view.state.korean = korean
            for id in "qwertyuiopasdfghjklzxcvbnm".map(String.init) {
                let shown = labels(in: key(id)).filter { !$0.isEmpty }
                XCTAssertEqual(shown.count, 2, "원래 글자와 표시: \(id) \(shown)")
                actions = []
                let finger = Finger()
                down(finger, id)
                wait(0.45)
                up(finger)
                guard case .symbol(let typed)? = actions.first else { XCTFail("\(id): \(actions)"); continue }
                XCTAssertEqual(actions.count, 1)
                XCTAssertTrue(shown.contains(typed), "\(id): 표시 \(shown), 입력 \(typed)")
            }
        }
    }

    func testShortPressTypesLetter() {
        for seconds in [0.2, 0.3] {
            actions = []
            let finger = Finger()
            down(finger, "r")
            wait(seconds)
            up(finger)
            wait()
            XCTAssertEqual(actions, [.letter("r")], "\(seconds)초")
        }
    }

    func testOffTypesLetter() {
        view.longPressEnabled = false
        let finger = Finger()
        down(finger, "r")
        wait()
        up(finger)
        XCTAssertEqual(actions, [.letter("r")])
    }

    func testMovingAwayTypesThatLetter() {
        let finger = Finger()
        down(finger, "r")
        wait()
        move(finger, to: "t")
        wait()
        up(finger)
        XCTAssertEqual(actions, [.letter("t")])
    }

    func testCancelTypesNothing() {
        let finger = Finger()
        down(finger, "r")
        wait()
        up(finger, cancelled: true)
        XCTAssertEqual(actions, [])
    }

    /// 앞 손가락을 떼어도 뒤 손가락의 길게 누르기는 이어진다.
    func testRolloverKeepsSecondHold() {
        let a = Finger(), b = Finger()
        down(a, "r")
        down(b, "k")
        up(a)
        wait()
        up(b)
        XCTAssertEqual(actions, [.letter("r"), .symbol("&")])
    }

    /// 숫자로 바뀐 뒤 다른 키를 누르면 숫자부터 넣는다.
    func testNextKeyCommitsAlternateFirst() {
        let a = Finger(), b = Finger()
        down(a, "r")
        wait()
        down(b, "t")
        up(b)
        up(a)
        XCTAssertEqual(actions, [.symbol("4"), .letter("t")])
    }

    /// 첫 글자에서 머뭇거리다 그어도 슬라이드가 된다.
    func testSlideAfterPauseStillSlides() {
        view.slideEnabled = true
        let finger = Finger()
        down(finger, "h")
        wait()
        for id in ["g", "f", "d", "e"] { move(finger, to: id) }
        up(finger)
        XCTAssertEqual(actions, [])
        XCTAssertEqual(slides, 1)
    }

    func testCoverCancelsHold() {
        let finger = Finger()
        down(finger, "r")
        view.cover = UIView()
        wait()
        up(finger)
        XCTAssertEqual(actions, [])
    }

    func testHintsOnlyWhenOn() {
        XCTAssertFalse(labels(in: key("r")).contains("4"))
        view.showsHints = true
        XCTAssertTrue(labels(in: key("r")).contains("4"))
        view.longPressEnabled = false
        XCTAssertFalse(labels(in: key("r")).contains("4"))
    }

    func testNumberPlaneIsUnchanged() {
        view.state.plane = .numbers
        let finger = Finger()
        down(finger, "4")
        wait()
        up(finger)
        XCTAssertEqual(actions, [.symbol("4")])
    }
}
