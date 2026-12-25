import XCTest

/// 담아 둔 글. iOS의 붙여넣기 단추를 실제로 누른다. 시뮬레이터에서 전체 접근을 켠 뒤 돌린다.
@MainActor
final class ClipUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { element("sample") }
    private var value: String {
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    override func tearDown() async throws {
        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func enableClips(auto: Bool = false) {
        // 기능이 꺼진 채 키보드가 뜨면 앞 시험이 남긴 글이 지워진다.
        focus()
        app.terminate()
        app.launch()
        let link = element("clips")
        for _ in 0..<8 where !(link.exists && link.isHittable) { app.swipeUp() }
        link.tap()
        let toggle = app.switches["clipsEnabled"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0", "기본은 꺼짐이어야 합니다")
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        if auto {
            let auto = app.switches["autoClips"].firstMatch
            for _ in 0..<5 where !(auto.exists && auto.isHittable) { app.swipeUp(velocity: .slow) }
            auto.switches.firstMatch.tap()
            XCTAssertEqual(auto.value as? String, "1")
        }
        screenshot(auto ? "clip-settings-auto" : "clip-settings")
        app.terminate()
        app.launchArguments = []
        app.launch()
    }

    private func focus() {
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
    }

    private func openPhrases() {
        app.keys["language"].press(forDuration: 0.8)
        XCTAssertTrue(element("menu-phrases").waitForExistence(timeout: 3))
        element("menu-phrases").tap()
        XCTAssertTrue(element("phrase-back").waitForExistence(timeout: 3))
    }

    private func openClips() {
        openPhrases()
        element("phrase-clips").tap()
        XCTAssertTrue(element("clip-back").waitForExistence(timeout: 3))
    }

    private func paste(_ text: String) {
        UIPasteboard.general.string = text
        sleep(1)
        let button = app.buttons.matching(NSPredicate(format: "label IN {'붙여넣기', 'Paste'} OR identifier == 'clip-paste'")).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 3))
        button.tap()
        sleep(1)
    }

    func testOffByDefault() {
        focus()
        openPhrases()
        XCTAssertFalse(element("phrase-clips").exists)
    }

    func testSaveInsertUndoAndClear() throws {
        enableClips()
        focus()
        openClips()
        XCTAssertTrue(element("clip-empty").exists)
        paste("복사한 첫 글")
        XCTAssertTrue(element("clip-0").waitForExistence(timeout: 3))
        paste("둘째 글\n다음 줄")
        XCTAssertTrue(element("clip-0").label.hasPrefix("둘째 글, "), element("clip-0").label)
        paste("123456")
        XCTAssertEqual(element("clip-notice").label, "인증번호일 수 있어 담지 않았어요")
        XCTAssertFalse(element("clip-2").exists)
        screenshot("clip-list")

        element("clip-1").tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertEqual(value, "복사한 첫 글")
        app.buttons["candidate-0"].tap()
        sleep(2)
        XCTAssertEqual(value, "")

        // 판을 연 채 앱이 끝나도 20초마다 다시 그리는 일이 키보드를 멈추지 않는다.
        openClips()
        app.terminate()
        sleep(25)
        app.launch()
        focus()
        openClips()
        XCTAssertTrue(element("clip-1").exists)
        element("clip-0").swipeLeft()
        // 앱 화면에도 같은 이름의 단추가 있어 키보드 안의 것을 고른다.
        let top = element("clip-list").frame.minY
        let delete = app.buttons.matching(NSPredicate(format: "label == '지우기'")).allElementsBoundByIndex.first { $0.frame.midY > top }
        try XCTUnwrap(delete).tap()
        sleep(1)
        XCTAssertFalse(element("clip-1").exists)
        XCTAssertTrue(element("clip-0").label.hasPrefix("복사한 첫 글, "))
        element("clip-clear").tap()
        XCTAssertTrue(element("clip-empty").waitForExistence(timeout: 3))
    }

    /// 시뮬레이터는 허용할지 묻지 않고 바로 막는다. 그러면 저절로 담기가 멈춰야 한다. 허용해 두었으면 담긴다.
    func testAutoCaptureStoresOrStops() {
        enableClips(auto: true)
        UIPasteboard.general.string = "저절로 담길 글"
        sleep(1)
        focus()
        sleep(1)
        openClips()
        screenshot("clip-auto")
        if element("clip-0").exists {
            XCTAssertTrue(element("clip-0").label.hasPrefix("저절로 담길 글, "))
            element("clip-stop-auto").tap()
            XCTAssertFalse(element("clip-stop-auto").exists)
        } else {
            XCTAssertFalse(element("clip-stop-auto").exists)
            XCTAssertTrue(element("clip-notice").label.contains("멈췄어요"), element("clip-notice").label)
        }
        print("CLIP captured \(element("clip-0").exists)")
    }
}
