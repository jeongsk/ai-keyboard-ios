import XCTest

/// 4단계: 가짜 응답 없이 실제 AI 경로를 시뮬레이터에서 확인한다.
@MainActor
final class AIRealTests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }

    override func setUp() async throws {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        app.launchArguments = []
    }

    override func tearDown() async throws {
        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
        app.launchArguments = []
    }

    // MARK: - 도구

    private var value: String {
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    private func focus() {
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2) // 판별기와 추천기를 배경에서 읽는 시간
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
        if (app.keys["q"].label == "ㅂ" || app.keys["q"].label == "ㅃ") != on { tap("language") }
    }

    private func openAI() {
        XCTAssertTrue(app.buttons["ai-open"].waitForExistence(timeout: 3))
        app.buttons["ai-open"].tap()
        XCTAssertTrue(app.buttons["ai-refine"].waitForExistence(timeout: 3))
    }

    private func screenshot(_ name: String) {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: root.appending(path: "build/\(name).png"))
    }

    private func openAISettings() {
        app.swipeUp()
        app.buttons["aiSettings"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["openRouterKey"].firstMatch.waitForExistence(timeout: 5))
    }

    private var savedStatus: XCUIElement {
        app.descendants(matching: .any)["openRouterKeyStatus"].firstMatch
    }

    // MARK: - 실제 경로

    /// 가짜 응답 없이 다듬기를 눌러 60초 안에 결과나 오류가 뜨는지 본다.
    func testAppleRefine() {
        focus()
        korean(true)
        type("rksk")
        XCTAssertEqual(value, "가나")
        openAI()
        app.buttons["ai-refine"].tap()

        let apply = app.buttons["ai-apply"]
        let error = app.descendants(matching: .any)["ai-error"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline && !apply.exists && !error.exists {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        screenshot("ai-real")

        if error.exists {
            // 시험용 고정 글이라 오류 문구를 그대로 남긴다.
            XCTFail("AI 오류: \(error.label)")
        } else {
            XCTAssertTrue(apply.exists, "60초 안에 결과나 오류가 뜨지 않았습니다")
        }
    }

    /// 유효한 키는 저장하고 다시 확인하고 지운다. 네트워크 대신 가짜 응답을 쓴다.
    func testValidKeyIsCheckedAndSaved() throws {
        try enterFakeKey(stub: "valid")
        XCTAssertTrue(savedStatus.waitForExistence(timeout: 5))
        XCTAssertEqual(savedStatus.label, "저장됨 · 유효한 키예요")
        screenshot("ai-key-valid")

        app.buttons["checkOpenRouterKey"].tap()
        XCTAssertTrue(app.staticTexts["저장됨 · 유효한 키예요"].waitForExistence(timeout: 5))
        deleteFakeKey()
    }

    /// ‘키 확인’은 입력한 키를 저장하지 않고 확인만 한다.
    func testCheckButtonDoesNotSave() throws {
        try enterFakeKey(stub: "valid", then: "checkOpenRouterKey")
        XCTAssertTrue(app.staticTexts["openRouterInputValid"].waitForExistence(timeout: 5))
        XCTAssertFalse(savedStatus.exists)
        screenshot("ai-key-check")
        let key = app.descendants(matching: .any)["openRouterKey"].firstMatch
        key.tap()
        key.typeText("x")
        XCTAssertFalse(app.staticTexts["openRouterInputValid"].exists, "키를 고치면 앞 결과를 지워야 합니다")
    }

    /// OpenRouter가 거절한 키는 저장하지 않고 입력한 글도 남긴다.
    func testInvalidKeyIsNotSaved() throws {
        try enterFakeKey(stub: "invalid")
        let error = app.staticTexts["openRouterKeyError"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertFalse(savedStatus.exists)
        XCTAssertNotEqual(app.secureTextFields["openRouterKey"].value as? String, "OpenRouter API 키")
        screenshot("ai-key-invalid")
    }

    /// 연결이 없으면 저장하되 확인하지 못했다고 알린다.
    func testKeyIsSavedWhenItCannotBeChecked() throws {
        try enterFakeKey(stub: "offline")
        XCTAssertTrue(savedStatus.waitForExistence(timeout: 5))
        XCTAssertEqual(savedStatus.label, "저장됨")
        XCTAssertTrue(app.staticTexts["openRouterKeyUnknown"].exists)
        screenshot("ai-key-offline")
        deleteFakeKey()
    }

    /// 이미 저장된 키가 있으면 건드리지 않는다.
    private func enterFakeKey(stub: String, then button: String = "saveOpenRouterKey") throws {
        app.terminate()
        app.launchArguments = ["-keyStub", stub]
        app.launch()
        openAISettings()
        if savedStatus.exists {
            throw XCTSkip("이미 저장된 OpenRouter 키가 있습니다")
        }
        let key = app.descendants(matching: .any)["openRouterKey"].firstMatch
        key.tap()
        key.typeText("test-not-a-real-key")
        XCTAssertTrue(app.buttons["checkOpenRouterKey"].exists)
        app.buttons[button].tap()
    }

    private func deleteFakeKey() {
        app.buttons["deleteOpenRouterKey"].tap()
        XCTAssertTrue(savedStatus.waitForNonExistence(timeout: 5), "키를 지운 뒤 상태가 사라져야 합니다")
    }

    /// 키 없이 OpenRouter 다듬기를 고르면 키가 없다는 오류가 뜬다. 저장된 키가 있으면 실제 전송을 막기 위해 건너뛴다.
    func testOpenRouterWithoutKey() throws {
        openAISettings()
        if savedStatus.exists {
            throw XCTSkip("저장된 OpenRouter 키가 있어 실제 전송을 피합니다")
        }

        let picker = app.descendants(matching: .any)["aiEngineRefine"].firstMatch
        XCTAssertTrue(picker.exists)
        picker.tap()
        let option = app.buttons["OpenRouter"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 3))
        option.tap()

        app.navigationBars.buttons.firstMatch.tap()
        app.swipeDown()
        XCTAssertTrue(field.isHittable)
        focus()
        korean(true)
        type("rksk")
        openAI()
        app.buttons["ai-refine"].tap()

        let error = app.descendants(matching: .any)["ai-error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        screenshot("ai-nokey")

        let missingKey = "OpenRouter API 키가 없어요. 앱 설정에서 키를 입력해 주세요."
        let needsFullAccess = "OpenRouter를 쓰려면 설정에서 ‘전체 접근 허용’을 켜 주세요."
        XCTAssertTrue([missingKey, needsFullAccess].contains(error.label), "예상 밖의 오류: \(error.label)")
    }
}
