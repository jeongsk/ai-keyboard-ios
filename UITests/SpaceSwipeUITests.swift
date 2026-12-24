import XCTest

/// 스페이스를 옆으로 밀어 한/영을 바꾸고 글 칸에 공백이 생기지 않는지 본다.
@MainActor
final class SpaceSwipeUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }

    override func setUp() async throws {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        app.launchArguments = []
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
    }

    private var value: String {
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    private var isKorean: Bool {
        let label = app.keys["q"].label
        return label == "ㅂ" || label == "ㅃ"
    }

    private func tap(_ ids: String...) {
        for id in ids { app.keys[id].tap() }
    }

    private func korean(_ on: Bool) {
        if isKorean != on { tap("language") }
    }

    private func swipeSpace() {
        let space = app.keys["space"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        space.press(forDuration: 0.05, thenDragTo: space.withOffset(CGVector(dx: 80, dy: 0)),
                    withVelocity: .fast, thenHoldForDuration: 0)
    }

    func testSpaceSwipeTogglesLanguageWithoutSpace() {
        korean(false)
        app.buttons["clearSample"].tap()
        usleep(500_000)
        XCTAssertEqual(value, "")
        XCTAssertFalse(isKorean)

        swipeSpace()
        XCTAssertTrue(isKorean, "영문에서 밀면 한글 판이 되어야 한다")
        XCTAssertEqual(value, "")
        XCTAssertFalse(value.contains(" "))

        swipeSpace()
        XCTAssertFalse(isKorean, "다시 밀면 영문 판으로 돌아와야 한다")
        XCTAssertEqual(value, "")
        XCTAssertFalse(value.contains(" "))
    }
}
