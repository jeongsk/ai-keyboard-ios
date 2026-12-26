import XCTest

/// 이모지 검색과 추천 줄의 이모지.
@MainActor
final class EmojiSearchUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var value: String {
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    override func setUp() async throws {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    override func tearDown() async throws {
        app.terminate()
        app.launch() // 설정을 되돌린다.
    }

    private func focus() {
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
        let label = app.keys["q"].label
        if label != "ㅂ", label != "ㅃ" { app.keys["language"].tap() }
    }

    private func type(_ keys: String) { for key in keys { app.keys[String(key)].tap() } }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openSearch() {
        app.keys["language"].press(forDuration: 0.8)
        XCTAssertTrue(element("menu-emoji").waitForExistence(timeout: 3))
        element("menu-emoji").tap()
        XCTAssertTrue(element("emoji-search").waitForExistence(timeout: 3))
        shot("emoji-panel")
        element("emoji-search").tap()
        XCTAssertTrue(element("emoji-query").waitForExistence(timeout: 3))
        sleep(1)
    }

    func testSearchTypesIntoQueryNotField() {
        focus()
        type("dkssud")
        openSearch()
        type("toddlf")
        XCTAssertEqual(element("emoji-query").label, "생일")
        XCTAssertEqual(value, "안녕")
        shot("emoji-search")
        app.keys["🎂"].firstMatch.tap()
        XCTAssertEqual(value, "안녕🎂")
        shot("emoji-search-picked")
        // 스페이스를 두 번 눌러도 결과가 그대로다.
        app.keys["space"].tap()
        app.keys["space"].tap()
        XCTAssertTrue(app.keys["🎂"].firstMatch.exists)
        // 이어서 다른 말을 찾는다. 지우기도 검색어에만 듣는다.
        for _ in 0..<6 { app.keys["delete"].tap() }
        XCTAssertEqual(element("emoji-query").label, "이모지 검색")
        XCTAssertEqual(value, "안녕🎂")
        app.keys["language"].tap()
        type("heart")
        XCTAssertEqual(element("emoji-query").label.lowercased(), "heart")
        app.keys["return"].tap()
        XCTAssertEqual(value.count, 4)
        XCTAssertEqual(value, "안녕🎂❤️")
        app.keys["language"].tap()
        type("qnpfr")
        XCTAssertTrue(element("emoji-no-result").waitForExistence(timeout: 2))
        element("emoji-search-close").tap()
        XCTAssertFalse(element("emoji-query").exists)
        type("sk")
        XCTAssertEqual(value, "안녕🎂❤️나")
    }

    func testSearchInDark() throws {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        focus()
        openSearch()
        type("zjvl")
        XCTAssertEqual(element("emoji-query").label, "커피")
        XCTAssertTrue(app.keys["☕"].firstMatch.waitForExistence(timeout: 2))
        try checkAppearance(dark: true)
        shot("emoji-search-dark")
        // 빈칸만 있으면 Return이 최근 쓴 이모지를 넣지 않는다.
        for _ in 0..<4 { app.keys["delete"].tap() }
        app.keys["space"].tap()
        app.keys["return"].tap()
        XCTAssertEqual(value, "")
    }

    func testHintIsAppendedAfterWord() {
        focus()
        type("cnrgkgo")
        XCTAssertEqual(value, "축하해")
        let hint = app.buttons["candidate-2"]
        XCTAssertTrue(hint.waitForExistence(timeout: 3))
        XCTAssertEqual(hint.label, "🎉")
        shot("emoji-hint")
        hint.tap()
        XCTAssertEqual(value, "축하해🎉")
        app.keys["delete"].tap()
        XCTAssertEqual(value, "축하해")
    }

    func testHintCanBeTurnedOff() {
        let toggle = app.switches["emojiHints"].firstMatch
        for _ in 0..<8 where !toggle.isHittable { app.swipeUp(velocity: .slow) }
        toggle.switches.firstMatch.tap()
        for _ in 0..<8 where !field.isHittable { app.swipeDown(velocity: .slow) }
        app.swipeDown()
        focus()
        type("cnrgkgo")
        XCTAssertEqual(value, "축하해")
        sleep(1)
        XCTAssertNotEqual(app.buttons["candidate-2"].exists ? app.buttons["candidate-2"].label : "", "🎉")
    }
}
