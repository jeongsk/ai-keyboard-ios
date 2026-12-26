import XCTest

/// 백업 파일을 만들고, 앱을 비운 뒤 가져온다.
@MainActor
final class BackupUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDown() async throws { launch(["-reset"]) }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func launch(_ arguments: [String]) {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 첫 화면에서 목록을 내려 들어간다.
    private func open(_ id: String) {
        let link = element(id)
        for _ in 0..<6 where !(link.exists && link.isHittable) { app.swipeUp(velocity: .slow) }
        link.tap()
    }

    private func closeAlert(_ title: String) {
        let alert = app.alerts[title]
        XCTAssertTrue(alert.waitForExistence(timeout: 10), app.debugDescription)
        alert.buttons["확인"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    }

    private func file(version: Int = 1, phrases: Int = 1, learned: Bool = true) throws -> String {
        var json: [String: Any] = [
            "format": "ai-keyboard-backup", "version": version, "createdAt": "2026-12-26T00:00:00Z", "appVersion": "1.9.0",
            "settings": ["slideTyping": true, "theme": "navy", "hapticStrength": 9, "doubleTapInterval": 2, "autoClips": true, "aiStub": "가짜"],
            "dictionary": ["words": ["코덱스"], "shortcuts": ["ㅈㅅ": "죄송합니다"]],
            "exceptions": ["gksrmf"],
            "phrases": (0..<phrases).map { ["id": UUID().uuidString, "title": "문구\($0)", "text": "내용 \($0)"] },
        ]
        if learned { json["learned"] = ["words": ["날씨": 3], "pairs": ["records": 1, "entries": ["오늘": ["날씨": [1, 0]]]]] }
        return String(decoding: try JSONSerialization.data(withJSONObject: json), as: UTF8.self)
    }

    func testPreviewShowsChangesAndKeepsWhatIsThere() throws {
        launch(["-reset"])
        app.openPhrases()
        app.addPhrase("원래", "원래 문구")

        let content = try file()
        launch(["-importBackup", content])
        open("backup")
        XCTAssertTrue(element("confirmImport").waitForExistence(timeout: 5))
        XCTAssertTrue(element("change-slideTyping").exists)
        XCTAssertTrue(element("change-theme").exists)
        XCTAssertTrue(element("change-doubleTapInterval").exists)
        // 범위를 벗어난 값과 받지 않는 이름은 보이지 않는다.
        for key in ["hapticStrength", "autoClips", "aiStub"] { XCTAssertFalse(element("change-\(key)").exists, key) }
        XCTAssertEqual(element("dictionarySummary").label, "단어 1개, 줄임말 1개, 예외 단어 1개를 더합니다.")
        screenshot("backup-preview")
        app.swipeUp()
        XCTAssertEqual(element("phrasesSummary").label, "문구 1개를 더합니다.")
        XCTAssertEqual(element("learnedSummary").label, "단어 1개, 조합 1개를 더합니다.")
        element("confirmImport").tap()
        closeAlert("가져왔습니다")

        // 같은 파일을 다시 가져오면 더할 것이 없다.
        launch(["-importBackup", content])
        open("backup")
        XCTAssertTrue(app.staticTexts["지금과 같습니다."].waitForExistence(timeout: 5))
        XCTAssertEqual(element("dictionarySummary").label, "단어 0개, 줄임말 0개, 예외 단어 0개를 더합니다.")
        element("cancelImport").tap()
        XCTAssertTrue(element("confirmImport").waitForNonExistence(timeout: 5))

        launch([])
        app.openPhrases()
        XCTAssertTrue(app.staticTexts["원래"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["문구0"].exists)
    }

    func testBadFilesChangeNothing() throws {
        launch(["-reset", "-importBackup", "{}"])
        open("backup")
        closeAlert("가져오지 못했습니다")
        launch(["-reset", "-importBackup", try file(version: 2)])
        open("backup")
        XCTAssertTrue(app.staticTexts["더 새로운 앱에서 만든 백업입니다. 앱을 업데이트해 주세요."].waitForExistence(timeout: 5))
        closeAlert("가져오지 못했습니다")

        // 문구가 넘치면 문구만 넣지 못하고 나머지는 넣을 수 있다.
        launch(["-reset"])
        app.openPhrases()
        app.addPhrase("원래", "원래 문구")
        launch(["-importBackup", try file(phrases: 50, learned: false)])
        open("backup")
        XCTAssertTrue(element("confirmImport").waitForExistence(timeout: 5))
        app.swipeUp()
        XCTAssertTrue(element("phrasesTooMany").waitForExistence(timeout: 3))
        XCTAssertFalse(element("importPhrases").isEnabled)
        XCTAssertFalse(element("importLearned").exists)
        element("confirmImport").tap()
        closeAlert("가져왔습니다")
        launch([])
        app.openPhrases()
        XCTAssertTrue(app.staticTexts["원래"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["문구0"].exists)
    }

    func testUnknownDoubleTapIntervalIsIgnored() throws {
        let content = try file().replacingOccurrences(of: "\"doubleTapInterval\":2", with: "\"doubleTapInterval\":3")
        XCTAssertTrue(content.contains("\"doubleTapInterval\":3"))
        launch(["-reset", "-importBackup", content])
        open("backup")
        XCTAssertTrue(element("change-slideTyping").waitForExistence(timeout: 5))
        XCTAssertFalse(element("change-doubleTapInterval").exists)
    }

    func testDamagedPhrasesStopTheBackup() {
        launch(["-reset", "-damagedPhrases"])
        open("backup")
        element("exportBackup").tap()
        closeAlert("백업하지 못했습니다")
    }

    /// iOS의 파일 화면으로 저장하고 다시 고른다.
    func testRoundTripThroughFiles() {
        launch(["-reset"])
        app.openPhrases()
        app.addPhrase("주소", "가짜시 시험로 1")
        app.navigationBars.buttons.firstMatch.tap()
        open("backup")
        screenshot("backup")
        element("exportBackup").tap()
        let save = app.buttons.matching(NSPredicate(format: "label IN %@", ["저장", "이동", "Save", "Move"])).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 20), app.debugDescription)
        screenshot("files-save")
        save.tap()
        // 앞선 시험이 같은 이름으로 남긴 파일이 있으면 iOS가 묻는다. 그 창은 앱의 요소로 잡히지 않는다.
        if !app.alerts["백업했습니다"].waitForExistence(timeout: 5) {
            let names = NSPredicate(format: "label IN %@", ["대치", "Replace"])
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(names).firstMatch
            let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentManagerUICore.Service").buttons.matching(names).firstMatch
            if system.exists { system.tap() } else if files.exists { files.tap() } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.515)).tap()
            }
        }
        closeAlert("백업했습니다")

        launch(["-reset"])
        open("backup")
        element("importBackup").tap()
        let saved = app.cells.matching(NSPredicate(format: "label CONTAINS %@", "AI 키보드 백업")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 20), app.debugDescription)
        screenshot("files-open")
        saved.tap()
        if !element("confirmImport").waitForExistence(timeout: 5) {
            app.buttons.matching(NSPredicate(format: "label IN %@", ["열기", "Open"])).firstMatch.tap()
        }
        XCTAssertTrue(element("confirmImport").waitForExistence(timeout: 10), app.debugDescription)
        element("confirmImport").tap()
        closeAlert("가져왔습니다")
        launch([])
        app.openPhrases()
        XCTAssertTrue(app.staticTexts["주소"].waitForExistence(timeout: 5))
    }
}
