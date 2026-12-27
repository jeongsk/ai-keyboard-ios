import Network
import XCTest

/// 가로 화면에서 자판 자리를 덮는 판들을 열어 본다. 전체 접근을 켠 시뮬레이터에서 돌린다. 화면은 결과에 붙여 둔다.
@MainActor
final class LandscapePanelUITests: XCTestCase {
    private var app: XCUIApplication!
    private var safari: XCUIApplication!
    private var server: NWListener!
    private var field: XCUIElement { safari.webViews.textViews.firstMatch }

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        server = try NWListener(using: .tcp, on: 8767)
        server.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
                let page = "<meta name=viewport content='width=device-width'><textarea style='width:90%;height:90px;font-size:17px'></textarea>"
                let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(page.utf8.count)\r\nConnection: close\r\n\r\n\(page)"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        server.start(queue: .global())
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
        server.cancel()
        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { safari.descendants(matching: .any)[id].firstMatch }

    private func shot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func openField() {
        safari.launch()
        XCUIDevice.shared.system.open(URL(string: "http://127.0.0.1:8767/")!)
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        XCTAssertTrue(safari.keys["space"].waitForExistence(timeout: 10), "AI 키보드가 뜨지 않음")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(safari.keys["space2"].waitForExistence(timeout: 10), "가로에서 나뉘지 않음")
        sleep(2)
        if !["ㅂ", "ㅃ"].contains(safari.keys["q"].label) { safari.keys["language"].tap() }
    }

    private func open(_ item: String, _ shown: String) {
        safari.keys["language"].press(forDuration: 0.8)
        XCTAssertTrue(element(item).waitForExistence(timeout: 3))
        if item == "menu-emoji" { shot("menu") }
        element(item).tap()
        XCTAssertTrue(element(shown).waitForExistence(timeout: 3))
        sleep(1)
    }

    func testMenuPanels() {
        app.launchArguments = ["-reset"]
        app.launch()
        // 담아 둔 글은 기본이 꺼져 있다.
        let clips = app.descendants(matching: .any)["clips"].firstMatch
        for _ in 0..<8 where !(clips.exists && clips.isHittable) { app.swipeUp() }
        clips.tap()
        let toggle = app.switches["clipsEnabled"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.tap()
        app.terminate()
        app.launchArguments = []
        app.launch()
        app.openPhrases()
        for index in 1...4 { app.addPhrase("title \(index)", "phrase \(index)") }
        openField()

        open("menu-emoji", "emoji-list")
        shot("emoji")
        // 한 줄에 여덟 개보다 많이 보인다.
        XCTAssertEqual(safari.keys["😃"].firstMatch.frame.midY, safari.keys["🙂"].firstMatch.frame.midY, accuracy: 1)
        safari.keys["😀"].firstMatch.tap()
        XCTAssertEqual(field.value as? String, "😀")
        element("emoji-search").tap()
        sleep(1)
        shot("emoji-search")
        for key in ["z", "j", "v", "l"] { safari.keys[key].tap() }
        sleep(1)
        shot("emoji-search-results")
        element("emoji-search-close").tap()
        if element("emoji-back").exists { element("emoji-back").tap() }

        open("menu-settings", "quick-close")
        shot("quick-settings")
        element("quick-close").tap()

        open("menu-phrases", "phrase-back")
        shot("phrases")
        XCTAssertTrue(element("phrase-2").isHittable, "세 번째 문구까지 보인다")
        element("phrase-clips").tap()
        sleep(1)
        shot("clips")
    }

    /// 웹 입력 칸에서도 문구의 커서 자리로 간다. 커서 뒤의 이모지는 UTF-16 길이와 글자 수가 다르다.
    func testPhraseCaretInSafari() {
        app.launchArguments = ["-reset"]
        app.launch()
        app.openPhrases()
        let tail = "b 👨‍👩‍👧🇰🇷 end"
        app.addPhrase("", "a{커서}\(tail)")
        app.addPhrase("", "a{커서}\n\(tail)")
        openField()
        for (index, rest) in [tail, "\n\(tail)"].enumerated() {
            open("menu-phrases", "phrase-back")
            element("phrase-\(index)").tap()
            sleep(1)
            XCTAssertEqual(field.value as? String, "a\(rest)")
            shot("caret-\(index)")
            XCTAssertTrue(element("candidate-0").label.contains("되돌리기"), element("candidate-0").label)
            element("candidate-0").tap()
            sleep(2)
            XCTAssertEqual(field.value as? String ?? "", "")
            open("menu-phrases", "phrase-back")
            element("phrase-\(index)").tap()
            sleep(1)
            safari.keys["period"].tap()
            XCTAssertEqual(field.value as? String, "a.\(rest)")
            // 다음 문구를 위해 비운다: 커서 앞 두 글자를 지우면 뒤만 남으므로 새로 연다.
            XCUIDevice.shared.orientation = .portrait
            safari.terminate()
            if index == 0 { openField() }
        }
    }

    func testAIPanels() {
        let long = String(repeating: "내일 오후에 시간이 되시면 잠깐 뵙고 말씀드리고 싶습니다. ", count: 6)
        app.launchArguments = ["-reset", "-aiStub", long]
        app.launch()
        openField()
        for key in ["r", "k"] { safari.keys[key].tap() }
        element("ai-open").tap()
        XCTAssertTrue(element("ai-refine").waitForExistence(timeout: 3))
        shot("ai-menu")
        element("ai-tones").tap()
        XCTAssertTrue(element("ai-tone-0").waitForExistence(timeout: 3))
        shot("ai-tones")
        element("ai-tone-0").tap()
        XCTAssertTrue(element("ai-apply").waitForExistence(timeout: 5))
        shot("ai-result")
        XCTAssertTrue(element("ai-apply").isHittable)
        element("ai-close").tap()
        element("ai-open").tap()
        element("ai-reply").tap()
        sleep(1)
        shot("ai-reply")
    }
}
