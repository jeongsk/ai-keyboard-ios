import XCTest

/// OpenRouter 사용량 화면. 서버와 키보드 응답은 모두 가짜라 네트워크를 쓰지 않는다.
@MainActor
final class OpenRouterUsageUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDown() async throws {
        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Form은 화면 밖의 행을 만들지 않으므로 밀어서 찾는다.
    private func reveal(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let target = element(id)
        for _ in 0..<6 where !(target.exists && target.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(target.exists, "\(id)가 없다", file: file, line: line)
        return target
    }

    private func openAISettings(_ arguments: [String]) {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
        reveal("aiSettings").tap()
        XCTAssertTrue(element("aiEnabled").waitForExistence(timeout: 5))
    }

    private func openUsage(_ arguments: [String]) {
        openAISettings(arguments)
        reveal("openRouterUsage").tap()
        XCTAssertTrue(app.navigationBars["OpenRouter 사용량"].waitForExistence(timeout: 5))
    }

    private func screenshot(_ name: String) {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: root.appending(path: "build/\(name).png"))
    }

    func testLimitedKeyAndPeriods() {
        openUsage(["-reset", "-usageStub", "limited"])
        XCTAssertTrue(element("serverToday").waitForExistence(timeout: 5))
        XCTAssertEqual(element("serverToday").value as? String, "$0.0123")
        XCTAssertEqual(element("serverMonth").value as? String, "$1.25")
        XCTAssertEqual(element("serverTotal").value as? String, "$7.50")
        XCTAssertEqual(element("serverLimit").label, "키 한도(매달 초기화)")
        XCTAssertEqual(element("serverRemaining").value as? String, "$8.75")
        XCTAssertEqual(element("serverBalance").value as? String, "$12.25")
        screenshot("usage-server")

        XCTAssertEqual(reveal("usage-2026-12-24").value as? String, "$0.000081, 3회 · 입력 1,200 · 출력 300 토큰")
        XCTAssertEqual(reveal("usage-2026-11-30").label, "2026년 11월 30일")
        screenshot("usage-days")
        app.buttons["월별"].tap()
        XCTAssertTrue(element("usage-2026-12").waitForExistence(timeout: 3))
        XCTAssertEqual(element("usage-2026-12").value as? String, "$0.000581, 4회 · 입력 1,600 · 출력 400 토큰")
        XCTAssertEqual(element("usage-2026-11").value as? String, "$0.0084, 4회 · 입력 1,600 · 출력 400 토큰")
        screenshot("usage-months")
    }

    func testUnlimitedKeyWithoutBalance() {
        openUsage(["-reset", "-usageStub", "unlimited"])
        XCTAssertTrue(element("serverLimit").waitForExistence(timeout: 5))
        XCTAssertEqual(element("serverLimit").value as? String, "없음")
        XCTAssertFalse(element("serverRemaining").exists)
        XCTAssertEqual(element("serverBalance").value as? String, "이 키로는 볼 수 없음")
    }

    func testServerErrorKeepsDeviceTotals() {
        openUsage(["-reset", "-usageStub", "error"])
        XCTAssertTrue(element("usageError").waitForExistence(timeout: 5))
        XCTAssertFalse(element("serverToday").exists)
        XCTAssertTrue(reveal("usage-2026-12-24").exists)
    }

    /// 키보드 확장이 App Group에 쓴 합계를 앱이 읽고, 지울 수 있다.
    func testKeyboardRequestIsCountedAndDeleted() throws {
        // 앞서 남은 기록을 지운다.
        openUsage(["-reset", "-aiStub", "결과 글"])
        clearIfNeeded()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("openRouterUsage").waitForExistence(timeout: 5))
        for _ in 0..<4 where !element("aiEngineRefine").isHittable { app.swipeDown(velocity: .slow) }
        element("aiEngineRefine").tap()
        app.buttons["OpenRouter"].firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()

        for _ in 0..<4 where !element("sample").isHittable { app.swipeDown(velocity: .slow) }
        element("sample").tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
        app.keys["r"].tap()
        app.keys["k"].tap()
        app.buttons["ai-open"].tap()
        XCTAssertTrue(app.buttons["ai-refine"].waitForExistence(timeout: 3))
        app.buttons["ai-refine"].tap()
        let applied = app.buttons["ai-apply"].waitForExistence(timeout: 5)
        if !applied, element("ai-error").exists, element("ai-error").label.contains("전체 접근 허용") {
            throw XCTSkip("이 시뮬레이터는 키보드의 전체 접근이 꺼져 있다")
        }
        XCTAssertTrue(applied)

        openUsage([])
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'usage-'")).firstMatch
        for _ in 0..<6 where !row.exists { app.swipeUp(velocity: .slow) }
        XCTAssertEqual(row.value as? String, "$0.000027, 1회 · 입력 120 · 출력 30 토큰")
        clearIfNeeded()
        XCTAssertTrue(reveal("usageEmpty").exists)
    }

    private func clearIfNeeded() {
        for _ in 0..<4 { app.swipeUp() }
        guard element("deleteUsage").exists else { return }
        element("deleteUsage").tap()
        app.buttons["모두 지우기"].firstMatch.tap()
        XCTAssertTrue(element("usageEmpty").waitForExistence(timeout: 3))
    }
}
