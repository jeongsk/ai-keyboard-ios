import XCTest

/// 3단계: AI 줄. 시뮬레이터에서 "-aiStub"로 실제 AI 대신 정해진 결과를 쓴다.
@MainActor
final class AITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }

    override func setUp() async throws {
        app = XCUIApplication()
        app.launchArguments = ["-reset", "-aiStub", "결과 글"]
        app.launch()
        app.launchArguments = []
    }

    override func tearDown() async throws {
        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    // MARK: - 도구

    private var value: String {
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    // 적용이 늦게 반영되는 경우까지 최대 3초 기다린다.
    private func expectValue(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(3)
        while value != expected && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTAssertEqual(value, expected, file: file, line: line)
    }

    private func focus() {
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2) // 판별기와 추천기를 배경에서 읽는 시간
    }

    private func relaunch(_ arguments: [String]) {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
        app.launchArguments = []
    }

    private func tap(_ ids: String...) {
        for id in ids { app.keys[id].tap() }
    }

    private func type(_ keys: String) {
        for key in keys {
            if key == " " { tap("space") }
            else if key == "\n" { tap("return") }
            else if key.isUppercase { tap("shift", key.lowercased()) }
            else { tap(String(key)) }
        }
    }

    private func korean(_ on: Bool) {
        if (app.keys["q"].label == "ㅂ" || app.keys["q"].label == "ㅃ") != on {
            tap("language")
        }
    }

    private func candidate(_ index: Int) -> XCUIElement { app.buttons["candidate-\(index)"] }

    private func openAI() {
        XCTAssertTrue(app.buttons["ai-open"].waitForExistence(timeout: 3))
        app.buttons["ai-open"].tap()
        XCTAssertTrue(app.buttons["ai-refine"].waitForExistence(timeout: 3))
    }

    private func screenshot(_ name: String) {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: root.appending(path: "build/\(name).png"))
    }

    // MARK: - AI 줄

    func testRefinePreviewApplyAndUndo() {
        focus()
        korean(true)
        type("rksk")
        XCTAssertEqual(value, "가나")
        openAI()
        screenshot("ai-menu")
        app.buttons["ai-refine"].tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 5))
        let result = app.descendants(matching: .any)["ai-result"].firstMatch
        XCTAssertTrue(result.exists)
        XCTAssertEqual(result.value as? String, "결과 글")
        screenshot("ai-preview")
        app.buttons["ai-apply"].tap()
        expectValue("결과 글")
        XCTAssertTrue(candidate(0).waitForExistence(timeout: 3))
        XCTAssertEqual(candidate(0).label, "↩ 되돌리기")
        candidate(0).tap()
        expectValue("가나")
    }

    func testToneMenuAndChoice() {
        focus()
        korean(true)
        type("rksk")
        openAI()
        app.buttons["ai-tones"].tap()
        XCTAssertTrue(app.buttons["ai-tone-0"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["ai-tone-0"].label, "정중하게")
        XCTAssertEqual(app.buttons["ai-tone-1"].label, "친근하게")
        XCTAssertEqual(app.buttons["ai-tone-2"].label, "짧게")
        app.buttons["ai-tone-2"].tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 5))
        app.buttons["ai-apply"].tap()
        expectValue("결과 글")
    }

    func testKeyClosesMenuAndStillTypes() {
        focus()
        korean(true)
        openAI()
        tap("r")
        XCTAssertEqual(value, "ㄱ")
        XCTAssertFalse(app.buttons["ai-refine"].exists)
        XCTAssertTrue(app.buttons["ai-open"].waitForExistence(timeout: 3))
    }

    func testCloseLeavesTextUnchangedAndCancels() {
        focus()
        korean(true)
        type("rksk")
        XCTAssertEqual(value, "가나")
        openAI()
        app.buttons["ai-close"].tap()
        XCTAssertFalse(app.buttons["ai-refine"].exists)
        XCTAssertEqual(value, "가나")

        openAI()
        app.buttons["ai-refine"].tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 5))
        app.buttons["ai-close"].tap()
        XCTAssertFalse(app.buttons["ai-apply"].exists)
        XCTAssertEqual(value, "가나")

        // 로딩 중 닫으면 늦게 온 결과를 버린다.
        openAI()
        app.buttons["ai-refine"].tap()
        app.buttons["ai-close"].tap()
        sleep(1)
        XCTAssertFalse(app.buttons["ai-apply"].exists)
        XCTAssertFalse(app.buttons["ai-result"].exists)
        XCTAssertEqual(value, "가나")
    }

    func testErrorShowsMessageAndRetry() {
        relaunch(["-reset", "-aiStub", "error"])
        focus()
        korean(true)
        type("rksk")
        openAI()
        app.buttons["ai-refine"].tap()
        let error = app.descendants(matching: .any)["ai-error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertEqual(error.label, "인터넷에 연결되어 있지 않아요. 연결을 확인한 뒤 다시 시도해 주세요.")
        XCTAssertTrue(app.buttons["ai-retry"].exists)
        XCTAssertEqual(value, "가나")
    }

    func testRewriteUndoDisappearsAfterNextKey() {
        focus()
        korean(true)
        type("rksk")
        openAI()
        app.buttons["ai-refine"].tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 5))
        app.buttons["ai-apply"].tap()
        expectValue("결과 글")
        XCTAssertTrue(candidate(0).waitForExistence(timeout: 3))
        XCTAssertEqual(candidate(0).label, "↩ 되돌리기")
        tap("s")
        XCTAssertTrue(app.buttons["↩ 되돌리기"].waitForNonExistence(timeout: 2))
    }

    func testSensitiveFieldsHideAIButton() {
        relaunch(["-fields"])
        for id in ["url", "noCorrection", "phone"] {
            let box = app.textFields[id]
            XCTAssertTrue(box.waitForExistence(timeout: 5))
            box.tap()
            XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
            sleep(1)
            XCTAssertFalse(app.buttons["ai-open"].exists, "\(id)에는 AI 버튼이 없어야 한다")
        }
    }

    /// 다듬기만 맞춤법 규칙을 거친 글을 보여 주고, 바꾸면 표시 없이 그 글이 들어간다.
    func testRefineAppliesSpellingRulesOnlyToRefine() {
        relaunch(["-reset", "-aiStub", "금새 됬어"])
        focus()
        type("gk")
        let result = app.descendants(matching: .any)["ai-result"].firstMatch
        openAI()
        app.buttons["ai-tones"].tap()
        app.buttons["ai-tone-0"].tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 3))
        XCTAssertEqual(result.value as? String, "금새 됬어")
        app.buttons["ai-close"].tap()
        openAI()
        app.buttons["ai-refine"].tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 3))
        XCTAssertEqual(result.value as? String, "금세 됐어")
        app.buttons["ai-apply"].tap()
        expectValue("금세 됐어")
    }

    func testEmptyFieldShowsNotice() {
        focus()
        XCTAssertEqual(value, "")
        openAI()
        app.buttons["ai-refine"].tap()
        let error = app.descendants(matching: .any)["ai-error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 3))
        XCTAssertTrue(error.label.contains("고칠 글이 없어요"))
        XCTAssertEqual(value, "")
    }
}
