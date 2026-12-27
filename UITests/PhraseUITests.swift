import XCTest

extension XCUIApplication {
    private func first(_ id: String) -> XCUIElement { descendants(matching: .any)[id].firstMatch }

    /// 첫 화면에서 ‘자주 쓰는 문구’로 들어간다.
    @MainActor func openPhrases() {
        let link = first("phrases")
        for _ in 0..<5 where !(link.exists && link.isHittable) { swipeUp() }
        link.tap()
        XCTAssertTrue(navigationBars["자주 쓰는 문구"].waitForExistence(timeout: 5))
    }

    @MainActor func addPhrase(_ title: String, _ text: String) {
        first("addPhrase").tap()
        XCTAssertTrue(first("phraseTitle").waitForExistence(timeout: 5))
        if !title.isEmpty {
            first("phraseTitle").tap()
            first("phraseTitle").typeText(title)
        }
        first("phraseBody").tap()
        first("phraseBody").typeText(text)
        first("savePhrase").tap()
        XCTAssertTrue(first("phraseTitle").waitForNonExistence(timeout: 5))
    }
}

/// 앱에서 넣은 문구를 전체 접근이 꺼진 키보드에서 넣고 되돌린다.
@MainActor
final class PhraseUITests: XCTestCase {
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

    private var value: String {
        let field = element("sample")
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(_ arguments: [String]) {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
    }

    private func focus(_ id: String) {
        element(id).tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
        if id == "sample", !["ㅂ", "ㅃ"].contains(app.keys["q"].label) { app.keys["language"].tap() }
    }

    /// 앱에서 문구를 넣고 입력 칸이 있는 첫 화면을 다시 연다.
    private func seed(_ phrases: [(String, String)]) {
        launch(["-reset"])
        app.openPhrases()
        for (title, text) in phrases { app.addPhrase(title, text) }
        launch([])
    }

    private func openPanel() {
        app.keys["language"].press(forDuration: 0.8)
        XCTAssertTrue(element("menu-phrases").waitForExistence(timeout: 3))
        element("menu-phrases").tap()
        XCTAssertTrue(element("phrase-back").waitForExistence(timeout: 3))
    }

    private func pick(_ index: Int) {
        openPanel()
        element("phrase-\(index)").tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 3))
        sleep(1)
    }

    private var undo: XCUIElement { app.buttons["candidate-0"] }

    private func tapUndo() {
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertTrue(undo.label.contains("되돌리기"), undo.label)
        undo.tap()
        sleep(2)
    }

    func testAddInsertAndUndoWithoutFullAccess() {
        seed([("주소", "가짜시 시험로 1"), ("", "안녕하세요 👨‍👩‍👧 🇰🇷")])
        focus("sample")
        // 빠른 설정의 안내가 보이면 전체 접근이 꺼져 있다.
        app.keys["language"].press(forDuration: 0.8)
        element("menu-settings").tap()
        XCTAssertTrue(element("quick-notice").waitForExistence(timeout: 3))
        element("quick-close").tap()

        openPanel()
        screenshot("panel")
        element("phrase-back").tap()
        pick(0)
        XCTAssertEqual(value, "가짜시 시험로 1")
        screenshot("inserted")
        tapUndo()
        XCTAssertEqual(value, "")

        pick(1)
        XCTAssertEqual(value, "안녕하세요 👨‍👩‍👧 🇰🇷")
        tapUndo()
        XCTAssertEqual(value, "")

        // 다음 키를 치면 되돌리기는 없다.
        pick(0)
        app.keys["space"].tap()
        XCTAssertFalse(undo.exists && undo.label.contains("되돌리기"))
    }

    /// 앱의 단추로 넣은 자리가 키보드에서 오늘 날짜로 들어가고 되돌려진다.
    func testDateIsFilledOnInsert() {
        launch(["-reset"])
        app.openPhrases()
        element("addPhrase").tap()
        XCTAssertTrue(element("phraseBody").waitForExistence(timeout: 5))
        element("phraseBody").tap()
        element("phraseBody").typeText("b")
        // 맨 앞을 눌러 커서를 옮긴다.
        sleep(1)
        element("phraseBody").coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 1, dy: 12)).tap()
        sleep(1)
        element("insertToday").tap()
        // 이어 누르면 앞서 넣은 것 바로 뒤에 들어간다.
        element("insertNow").tap()
        sleep(1)
        screenshot("date-editor")
        XCTAssertEqual(element("phraseBody").value as? String, "{오늘}{지금}b")
        // 이어서 치면 넣은 것 바로 뒤에 들어간다.
        app.typeText(" ")
        XCTAssertEqual(element("phraseBody").value as? String, "{오늘}{지금} b")
        element("savePhrase").tap()
        XCTAssertTrue(element("phraseBody").waitForNonExistence(timeout: 5))
        // 내용 칸을 쓰고 있지 않으면 끝에 붙고 제목에는 들어가지 않는다.
        element("addPhrase").tap()
        XCTAssertTrue(element("phraseTitle").waitForExistence(timeout: 5))
        element("phraseTitle").tap()
        element("phraseTitle").typeText("c")
        element("insertToday").tap()
        XCTAssertEqual(element("phraseTitle").value as? String, "c")
        XCTAssertEqual(element("phraseBody").value as? String, "{오늘}")
        app.buttons["취소"].firstMatch.tap()
        XCTAssertTrue(element("phraseBody").waitForNonExistence(timeout: 5))

        launch([])
        focus("sample")
        openPanel()
        screenshot("date-panel")
        element("phrase-0").tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 3))
        sleep(1)
        let day = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: .now)
        let expected = "^\(day.month!)월 \(day.day!)일(오전|오후) [0-9]{1,2}:[0-9]{2} b$"
        XCTAssertNotNil(value.range(of: expected, options: .regularExpression), value)
        tapUndo()
        XCTAssertEqual(value, "")
    }

    /// 넣은 뒤 커서가 정한 자리에 있어 바로 이어 쓴다. 되돌리면 앞뒤가 모두 사라진다.
    func testCaretGoesToTheMark() {
        launch(["-reset"])
        app.openPhrases()
        element("addPhrase").tap()
        XCTAssertTrue(element("phraseBody").waitForExistence(timeout: 5))
        element("insertCaret").tap()
        XCTAssertFalse(app.buttons["savePhrase"].isEnabled, "커서 자리만 있으면 저장하지 않는다")
        app.buttons["취소"].firstMatch.tap()
        XCTAssertTrue(element("phraseBody").waitForNonExistence(timeout: 5))
        app.addPhrase("", "안녕하세요, {커서}님 👨‍👩‍👧\n감사합니다")
        app.addPhrase("", "{커서} 드림")
        launch([])
        focus("sample")
        pick(0)
        XCTAssertEqual(value, "안녕하세요, 님 👨‍👩‍👧\n감사합니다")
        screenshot("caret")
        tapUndo()
        XCTAssertEqual(value, "")
        pick(0)
        for key in ["r", "k"] { app.keys[key].tap() }
        XCTAssertEqual(value, "안녕하세요, 가님 👨‍👩‍👧\n감사합니다")

        launch([])
        focus("sample")
        pick(1)
        XCTAssertEqual(value, " 드림")
        tapUndo()
        XCTAssertEqual(value, "")
        pick(1)
        for key in ["r", "k"] { app.keys[key].tap() }
        XCTAssertEqual(value, "가 드림")
    }

    func testMultilineInsertAndUndo() {
        seed([("", "첫째 줄\n둘째 줄"), ("", "끝 줄바꿈\n")])
        for (index, text) in ["첫째 줄\n둘째 줄", "끝 줄바꿈\n"].enumerated() {
            launch([])
            focus("sample")
            pick(index)
            XCTAssertEqual(value, text)
            tapUndo()
            XCTAssertEqual(value, "")

            // 앞에 글이 있으면 커서를 옮긴 뒤 마지막 문단만 읽혀도 되돌린다.
            app.keys["r"].tap()
            app.keys["k"].tap()
            pick(index)
            XCTAssertEqual(value, "가" + text)
            tapUndo()
            XCTAssertEqual(value, "가")
        }
    }

    func testReplacesSelectionAndUndoes() {
        seed([("", "바꾼 문구")])
        focus("sample")
        for key in "dkssud" { app.keys[String(key)].tap() }
        XCTAssertEqual(value, "안녕")
        element("sample").press(forDuration: 1.2)
        let all = app.descendants(matching: .any)["전체 선택"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
        sleep(1)
        pick(0)
        sleep(1)
        screenshot("replaced")
        XCTAssertEqual(value, "바꾼 문구")
        tapUndo()
        XCTAssertEqual(value, "안녕")
    }

    /// 여러 문단을 선택하면 다 읽지 못하므로 지우거나 넣지 않고 알린다.
    func testUnverifiedSelectionIsLeftAlone() {
        seed([("", "첫째 줄\n둘째 줄"), ("", "바꾼 문구")])
        focus("sample")
        pick(0)
        element("sample").press(forDuration: 1.2)
        let all = app.descendants(matching: .any)["전체 선택"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
        sleep(1)
        pick(1)
        sleep(1)
        screenshot("unverified")
        XCTAssertEqual(value, "첫째 줄\n둘째 줄")
        XCTAssertEqual(undo.label, "선택한 글을 못 읽어 넣지 않았어요")
    }

    func testEmailField() {
        seed([("", "test@example.com")])
        launch(["-fields"])
        focus("email")
        pick(0)
        let field = element("email")
        XCTAssertEqual(field.value as? String, "test@example.com")
        screenshot("email")
        tapUndo()
        // 빈 칸은 빈 글이나 자리 표시 글로 읽힌다.
        let left = field.value as? String ?? ""
        XCTAssertTrue(left.isEmpty || left == field.placeholderValue, left)
    }

    func testDamagedFileThenStartOver() {
        launch(["-reset", "-damagedPhrases"])
        focus("sample")
        openPanel()
        XCTAssertTrue(element("phrase-unreadable").exists)
        screenshot("unreadable")
        launch([])
        app.openPhrases()
        XCTAssertTrue(element("phrasesDamaged").waitForExistence(timeout: 3))
        XCTAssertFalse(element("addPhrase").exists)
        screenshot("damaged")
        element("startOverPhrases").tap()
        XCTAssertTrue(element("confirmStartOver").waitForExistence(timeout: 3))
        element("confirmStartOver").tap()
        XCTAssertTrue(element("damagedKept").waitForExistence(timeout: 3))
        app.addPhrase("", "새 문구")
        XCTAssertTrue(element("savedPhrase-0").waitForExistence(timeout: 3))
        XCTAssertTrue(element("damagedKept").exists)
        screenshot("started-over")
    }
}
