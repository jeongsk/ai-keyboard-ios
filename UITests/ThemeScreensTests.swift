import XCTest

/// 테마마다 자판, 추천 줄, AI 패널, 한/영 키 메뉴, 이모지 판, 문구 판, 빠른 설정을 찍어 build/themes/ 에 저장한다.
/// 테마와 밝기는 환경 변수로 고른다: TEST_RUNNER_THEME=sage TEST_RUNNER_MODE=dark
@MainActor
final class ThemeScreensTests: XCTestCase {
    private var app: XCUIApplication!
    private var theme: String { ProcessInfo.processInfo.environment["THEME"] ?? "standard" }
    private var mode: String { ProcessInfo.processInfo.environment["MODE"] ?? "light" }
    private var label: String { ProcessInfo.processInfo.environment["LABEL"] ?? theme }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func record(_ name: String) throws {
        Thread.sleep(forTimeInterval: 0.6)
        let dir = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "build/themes/\(label)-\(mode)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appending(path: "\(name).png"))
    }

    /// 고른 테마가 다음 시험에 남지 않게 순정으로 되돌린다.
    override func tearDown() async throws {
        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    private func openMenu() {
        app.keys["language"].press(forDuration: 0.8)
        XCTAssertTrue(element("menu-emoji").waitForExistence(timeout: 3))
    }

    func testEveryScreen() throws {
        let original = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = original }
        XCUIDevice.shared.appearance = mode == "dark" ? .dark : .light

        app = XCUIApplication()
        app.launchArguments = ["-reset", "-aiStub", "결과 글", "-theme", theme]
        app.launch()
        app.openPhrases()
        app.addPhrase("주소", "가짜시 시험구 예시로 1\n2층")
        app.addPhrase("", "안녕하세요. 확인하고 연락드리겠습니다.")
        app.addPhrase("계좌", "예시은행 000-000-000")
        try record("app-phrases")
        element("addPhrase").tap()
        try record("app-editor")
        app.terminate()
        app.launchArguments = ["-aiStub", "결과 글", "-theme", theme]
        app.launch()
        element("sample").tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
        if ["ㅂ", "ㅃ"].contains(app.keys["q"].label) { app.keys["language"].tap() }
        for key in "recieve" { app.keys[String(key)].tap() }
        try record("bar")
        app.keys["language"].tap()
        try record("korean")
        app.keys["numbers"].tap()
        try record("numbers")
        app.keys["numbers"].tap()

        openMenu()
        try record("menu")
        element("menu-emoji").tap()
        XCTAssertTrue(element("emoji-list").waitForExistence(timeout: 3))
        try record("emoji")
        element("emoji-back").tap()

        openMenu()
        element("menu-phrases").tap()
        XCTAssertTrue(element("phrase-list").waitForExistence(timeout: 3))
        try record("phrases")
        element("phrase-back").tap()

        openMenu()
        element("menu-settings").tap()
        XCTAssertTrue(element("quick-autoConvert").waitForExistence(timeout: 3))
        try record("quick")
        element("quick-close").tap()

        app.buttons["ai-open"].tap()
        XCTAssertTrue(app.buttons["ai-refine"].waitForExistence(timeout: 3))
        try record("ai-menu")
        app.buttons["ai-refine"].tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 5))
        try record("ai-preview")

        app.terminate()
        app.launchArguments = ["-fields"]
        app.launch()
        element("search").tap()
        XCTAssertTrue(app.keys["return"].waitForExistence(timeout: 10))
        sleep(1)
        try record("search")
    }
}
