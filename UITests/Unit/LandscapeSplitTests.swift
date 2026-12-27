import UIKit
import XCTest

/// 가로 화면에서 좌우로 나눈 자판.
@MainActor
final class LandscapeSplitTests: XCTestCase {
    private var view: KeyboardView!
    private var actions: [KeyAction] = []
    private var downs = 0
    private final class Finger {}

    override func setUp() async throws {
        view = KeyboardView()
        actions = []
        downs = 0
        view.onAction = { [unowned self] in actions.append($0) }
        view.onTouchDown = { [unowned self] in downs += 1 }
        view.splitEnabled = true
        resize(724)
    }

    private func resize(_ width: CGFloat) {
        view.frame = CGRect(x: 0, y: 0, width: width, height: view.preferredHeight(width: width))
        view.layoutIfNeeded()
    }

    /// 화면에 놓인 키의 이름과 자리(지구본 포함).
    private var frames: [String: CGRect] {
        Dictionary(uniqueKeysWithValues: view.subviews.compactMap { sub in
            guard let id = sub.accessibilityIdentifier, !sub.isHidden, sub.frame.minY >= KeyboardView.barHeight else { return nil }
            return (id, sub.frame)
        })
    }

    private func tap(_ point: CGPoint) {
        let finger = Finger()
        view.touchDown(ObjectIdentifier(finger), at: point)
        view.touchUp(ObjectIdentifier(finger))
    }

    private func center(_ id: String) -> CGPoint {
        let frame = frames[id]!
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func testKeysFitWithoutOverlap() {
        for width: CGFloat in [568, 667, 724, 800, 932] {
            resize(width)
            for plane in [KeyboardState.Plane.letters, .numbers, .symbols] {
                for globe in [false, true] {
                    view.state.plane = plane
                    view.state.needsGlobe = globe
                    let all = Array(frames)
                    XCTAssertGreaterThan(all.count, 30, "\(width) \(plane)")
                    for (index, a) in all.enumerated() {
                        XCTAssertTrue(view.bounds.contains(a.value), "\(width) \(a)")
                        for b in all[(index + 1)...] {
                            XCTAssertFalse(a.value.insetBy(dx: 0.1, dy: 0.1).intersects(b.value), "\(width) \(plane) \(a) \(b)")
                        }
                    }
                }
            }
        }
    }

    func testEveryKeyTypesItself() {
        for plane in [KeyboardState.Plane.letters, .numbers, .symbols] {
            view.state.plane = plane
            for (id, frame) in frames where id.count == 1 {
                actions = []
                tap(CGPoint(x: frame.midX, y: frame.midY))
                XCTAssertEqual(actions, [plane == .letters ? .letter(Character(id)) : .symbol(id)], id)
            }
        }
        view.state.plane = .letters
        actions = []
        tap(center("comma"))
        tap(center("period"))
        XCTAssertEqual(actions, [.symbol(","), .symbol(".")])
    }

    func testMiddleTypesNothing() {
        for y in stride(from: KeyboardView.barHeight + 1, to: view.bounds.height, by: 3) {
            tap(CGPoint(x: view.bounds.midX, y: y))
        }
        // ㅅ 바로 옆 빈 곳을 눌러도 안쪽으로 나온 아랫줄 ㅎ이 들어가지 않는다.
        let t = frames["t"]!
        tap(CGPoint(x: t.maxX + 20, y: t.maxY - 1))
        XCTAssertEqual(actions, [])
        XCTAssertEqual(downs, 0, "소리와 진동도 없다")
        // 키에 가까운 틈은 그 키가 받는다.
        tap(CGPoint(x: t.maxX + 5, y: t.midY))
        XCTAssertEqual(actions, [.letter("t")])
    }

    func testDraggingIntoTheMiddleKeepsTheKey() {
        let finger = Finger()
        view.touchDown(ObjectIdentifier(finger), at: center("t"))
        view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: view.bounds.midX, y: center("t").y))
        view.touchUp(ObjectIdentifier(finger))
        XCTAssertEqual(actions, [.letter("t")])
    }

    /// 숫자 줄은 없고, 판마다 세로 배치와 같은 글자가 있다.
    func testEachPlaneHasTheSameCharactersAsPortrait() {
        for plane in [KeyboardState.Plane.letters, .numbers, .symbols] {
            view.state.plane = plane
            resize(724)
            let split = Set(frames.keys.filter { $0.count == 1 })
            resize(402)
            XCTAssertEqual(split, Set(frames.keys.filter { $0.count == 1 }), "\(plane)")
        }
    }

    func testOnlyTheSplitKeyboardIsLower() {
        XCTAssertEqual(view.preferredHeight(width: 724), KeyboardView.splitHeight)
        XCTAssertEqual(view.preferredHeight(width: 440), KeyboardView.height)
        view.splitEnabled = false
        XCTAssertEqual(view.preferredHeight(width: 724), KeyboardView.height)
    }

    func testBothSpacesWork() {
        for id in ["space", "space2"] {
            actions = []
            tap(center(id))
            XCTAssertEqual(actions, [.space], id)
            // 밀면 한/영.
            let finger = Finger()
            let start = center(id)
            view.touchDown(ObjectIdentifier(finger), at: start)
            view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: start.x + 60, y: start.y))
            view.touchUp(ObjectIdentifier(finger))
            XCTAssertEqual(actions, [.space, .language], id)
            // 길게 누르면 커서.
            var moved = 0
            view.onCursorMove = { dx, _ in moved += dx }
            view.touchDown(ObjectIdentifier(finger), at: start)
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            view.touchMove(ObjectIdentifier(finger), to: CGPoint(x: start.x + 30, y: start.y))
            view.touchUp(ObjectIdentifier(finger))
            XCTAssertEqual(moved, 3, id)
        }
    }

    func testPortraitAndTurnedOffKeepTheLayout() {
        let plain = KeyboardView()
        func same(_ width: CGFloat) -> Bool {
            plain.frame = CGRect(x: 0, y: 0, width: width, height: KeyboardView.height)
            plain.layoutIfNeeded()
            resize(width)
            return Set(plain.subviews.compactMap(\.accessibilityIdentifier)) == Set(view.subviews.compactMap(\.accessibilityIdentifier))
        }
        XCTAssertTrue(same(375))
        XCTAssertTrue(same(440))
        XCTAssertFalse(same(724))
        view.splitEnabled = false
        XCTAssertTrue(same(724))
        XCTAssertNil(frames["1"])
    }

    func testRotatingDropsHeldKeys() {
        let finger = Finger()
        view.touchDown(ObjectIdentifier(finger), at: center("q"))
        resize(402)
        view.touchUp(ObjectIdentifier(finger))
        XCTAssertEqual(actions, [])
    }

    func testSlideIsOffWhileSplit() {
        var slides = 0
        view.onSlide = { _ in slides += 1 }
        view.isVoiceOverRunning = { false }
        view.slideEnabled = true
        let finger = Finger()
        view.touchDown(ObjectIdentifier(finger), at: center("q"))
        for id in ["w", "e", "r", "t"] { view.touchMove(ObjectIdentifier(finger), to: center(id)) }
        view.touchUp(ObjectIdentifier(finger))
        XCTAssertEqual(slides, 0)
        XCTAssertEqual(actions, [.letter("t")])
    }
}
