import UIKit
import XCTest

/// iOS는 사라진 키보드의 `view`를 놓지 않는다. 컨트롤러가 사라질 때 우리 자판은 함께 없어져야 한다.
@MainActor
final class ControllerReleaseTests: XCTestCase {
    func testKeyboardViewGoesAwayWithTheController() {
        var held: UIView?
        weak var controller: KeyboardViewController?
        weak var keyboard: KeyboardView?
        autoreleasepool {
            let made = KeyboardViewController()
            made.loadViewIfNeeded()
            held = made.view
            controller = made
            keyboard = made.view.subviews.compactMap { $0 as? KeyboardView }.first
            XCTAssertNotNil(keyboard)
        }
        XCTAssertNil(controller)
        XCTAssertNil(keyboard, "UIKit이 붙잡는 view에 자판이 남는다")
        XCTAssertEqual(held?.subviews.contains { $0 is KeyboardView }, false)
    }

    /// 누르던 손가락 등이 자판을 붙잡고 있어도, 늦게 온 터치가 사라진 컨트롤러를 부르면 안 된다.
    /// 부르면 `unowned` 참조에서 시험이 죽는다.
    func testLateTouchDoesNotReachTheGoneController() throws {
        let view = try keptAfterController()
        // 제약이 풀렸으니 크기를 직접 준다.
        view.translatesAutoresizingMaskIntoConstraints = true
        view.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        view.layoutIfNeeded()
        let key = try XCTUnwrap(view.subviews.first { $0.accessibilityIdentifier == "r" })
        final class Finger {}
        let finger = ObjectIdentifier(Finger())
        view.touchDown(finger, at: key.center)
        view.touchUp(finger)
    }

    func testCoverGoesAwayWithTheController() throws {
        let view = try keptAfterController { $0.cover = UIView() }
        XCTAssertNil(view.cover, "덮은 화면의 콜백이 남는다")
    }

    private func keptAfterController(_ prepare: (KeyboardView) -> Void = { _ in }) throws -> KeyboardView {
        var keyboard: KeyboardView?
        weak var controller: KeyboardViewController?
        autoreleasepool {
            let made = KeyboardViewController()
            made.loadViewIfNeeded()
            keyboard = made.view.subviews.compactMap { $0 as? KeyboardView }.first
            keyboard.map(prepare)
            controller = made
        }
        XCTAssertNil(controller)
        return try XCTUnwrap(keyboard)
    }
}
