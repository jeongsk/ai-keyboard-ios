import XCTest

/// 답장 제안. 받은 메시지를 iOS ‘붙여넣기’ 단추로 받고 "-aiStub" 결과를 후보로 쓴다. 전체 접근이 켜진 시뮬레이터가 필요하다.
@MainActor
final class ReplyUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var value: String {
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    override func tearDown() async throws {
        UIPasteboard.general.string = ""
        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    private func start(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-reset"] + arguments
        app.launch()
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
    }

    private func openReply() {
        XCTAssertTrue(app.buttons["ai-open"].waitForExistence(timeout: 3))
        app.buttons["ai-open"].tap()
        XCTAssertTrue(app.buttons["ai-reply"].waitForExistence(timeout: 3))
        app.buttons["ai-reply"].tap()
    }

    private func paste(_ text: String) {
        UIPasteboard.general.string = text
        sleep(1)
        let button = app.buttons.matching(NSPredicate(format: "label IN {'붙여넣기', 'Paste'} OR identifier == 'ai-paste'")).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 3))
        button.tap()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testPastePickAndUndo() {
        start(["-aiStub", "1. 네, 좋아요! 몇 시에 볼까요?\\n2. 내일은 조금 어려울 것 같아요. 모레는 어떠세요?\\n3. 무슨 일 있으세요?"])
        let q = app.keys["q"].label
        if q != "ㅂ", q != "ㅃ" { app.keys["language"].tap() }
        for key in "rk" { app.keys[String(key)].tap() }
        app.keys["space"].tap()
        XCTAssertEqual(value, "가 ")
        openReply()
        shot("reply-paste")
        paste("123456")
        XCTAssertTrue(element("ai-error").label.hasPrefix("인증번호일 수 있어"), element("ai-error").label)
        paste("내일 시간 되세요?")
        XCTAssertTrue(app.buttons["ai-reply-2"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["ai-reply-0"].label, "네, 좋아요! 몇 시에 볼까요?")
        shot("reply-candidates")
        app.buttons["ai-retry"].tap()
        XCTAssertTrue(app.buttons["ai-reply-2"].waitForExistence(timeout: 5))
        app.buttons["ai-reply-1"].tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertEqual(value, "가 내일은 조금 어려울 것 같아요. 모레는 어떠세요?")
        app.buttons["candidate-0"].tap()
        sleep(2)
        XCTAssertEqual(value, "가 ")
    }

    func testErrorKeepsMessageForRetry() {
        start(["-aiStub", "error"])
        openReply()
        paste("내일 시간 되세요?")
        XCTAssertTrue(element("ai-error").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["ai-retry"].waitForExistence(timeout: 5))
        app.buttons["ai-retry"].tap()
        XCTAssertTrue(app.buttons["ai-retry"].waitForExistence(timeout: 5))
        app.buttons["ai-close"].tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 3))
        XCTAssertEqual(value, "")
    }

    /// 키가 없으면 메시지를 받기 전에 알린다. 시험 시뮬레이터에는 키를 저장하지 않는다.
    func testMissingKeyIsExplainedBeforePasting() {
        start([])
        openReply()
        XCTAssertTrue(element("ai-error").waitForExistence(timeout: 3))
        XCTAssertTrue(element("ai-error").label.contains("API 키를 입력"), element("ai-error").label)
        XCTAssertFalse(element("ai-paste").exists)
        shot("reply-no-key")
    }
}
