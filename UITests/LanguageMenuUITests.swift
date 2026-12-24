import XCTest

/// 실제 키보드에서 한/영 키 메뉴, 이모지 판, 빠른 설정을 눌러 본다.
@MainActor
final class LanguageMenuUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }

    override func setUp() async throws {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
        let label = app.keys["q"].label
        if label != "ㅂ", label != "ㅃ" { app.keys["language"].tap() }
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func openMenu() {
        app.keys["language"].press(forDuration: 0.8)
        XCTAssertTrue(element("menu-emoji").waitForExistence(timeout: 3))
    }

    func testEmojiInsertAndDelete() {
        app.keys["r"].tap()
        app.keys["k"].tap()
        openMenu()
        screenshot("menu")
        element("menu-emoji").tap()
        XCTAssertTrue(element("emoji-list").waitForExistence(timeout: 3))
        screenshot("emoji")
        app.keys["😀"].firstMatch.tap()
        XCTAssertEqual(field.value as? String, "가😀")
        element("emoji-delete").tap()
        XCTAssertEqual(field.value as? String, "가")
        element("emoji-tab-3").tap()
        screenshot("emoji-tab")
        element("emoji-back").tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 3))
        app.keys["s"].tap()
        XCTAssertEqual((field.value as? String)?.first, "가")
    }

    func testQuickSettingsOpensAndCloses() {
        openMenu()
        element("menu-settings").tap()
        XCTAssertTrue(element("quick-autoConvert").waitForExistence(timeout: 3))
        screenshot("quick-settings")
        element("quick-close").tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 3))
    }
}
