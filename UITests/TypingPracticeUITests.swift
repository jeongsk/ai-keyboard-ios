import XCTest

/// 타자 연습을 열어 한 문장을 치고, 결과를 보고, 지운다.
final class TypingPracticeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func open(_ extra: [String] = []) {
        app.launchArguments = ["-reset"] + extra
        app.launch()
        let row = app.buttons["typingPractice"]
        for _ in 0..<20 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.buttons["startPractice"].waitForExistence(timeout: 5))
    }

    private func key(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 첫 문장 "아침에 따뜻한 커피를 마시며 창밖을 봤어요".
    private func typeFirstSentence() {
        for character in "dkcladp EkEmtgks zjvlfmf aktlau ckdqkRdmf qhkTdjdy" {
            let id: String
            if character == " " {
                id = "space"
            } else {
                if character.isUppercase { key("shift").tap() }
                id = character.lowercased()
            }
            key(id).tap()
        }
    }

    func testTypeOneSentenceSeeResultsAndClear() {
        open()
        shot("typing-intro")
        XCTAssertFalse(app.buttons["clearTyping"].exists)
        app.buttons["startPractice"].tap()
        XCTAssertTrue(app.staticTexts["practiceSentence"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["nextSentence"].isEnabled)
        typeFirstSentence()
        XCTAssertEqual(app.staticTexts["practiceTyped"].label, app.staticTexts["practiceSentence"].label)
        shot("typing-run")
        app.buttons["nextSentence"].tap()
        XCTAssertEqual(app.staticTexts["practiceProgress"].label, "2 / 16")
        app.buttons["quitPractice"].tap()

        let typed = app.descendants(matching: .any).matching(identifier: "typedCount").firstMatch
        XCTAssertTrue(typed.waitForExistence(timeout: 5))
        XCTAssertTrue(typed.label.contains("50개"), typed.label)
        XCTAssertTrue(app.staticTexts["earlyNotice"].exists)
        shot("typing-results")
        for _ in 0..<4 where !app.buttons["clearTyping"].isHittable { app.swipeUp() }
        shot("typing-results-bottom")
        XCTAssertTrue(app.staticTexts["typingPrivacy"].exists)
        app.buttons["clearTyping"].tap()
        app.buttons["모두 지우기"].tap()
        XCTAssertTrue(app.buttons["clearTyping"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(typed.exists)
    }

    /// 어두운 화면과 가장 큰 글자에서도 시작·그만두기·키가 닿는다.
    @MainActor
    func testDarkAndLargeTextStayUsable() throws {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        open(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        try checkAppearance(dark: true)
        app.buttons["startPractice"].tap()
        XCTAssertTrue(app.buttons["quitPractice"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["quitPractice"].isHittable)
        XCTAssertTrue(app.buttons["nextSentence"].isHittable)
        for id in ["q", "p", "space"] {
            XCTAssertTrue(key(id).isHittable, id)
        }
        key("q").tap()
        shot("typing-run-dark-large")
        app.buttons["quitPractice"].tap()
        XCTAssertTrue(app.buttons["startPractice"].waitForExistence(timeout: 5))
        shot("typing-intro-dark-large")
    }
}
