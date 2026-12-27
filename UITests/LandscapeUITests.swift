import Network
import XCTest

/// 앱은 세로 전용이라 시험이 직접 내주는 페이지를 Safari로 열어 가로 자판을 본다. 화면은 결과에 붙여 둔다.
/// 가로로 돌린 Safari 주소 칸은 글자를 치면 키보드를 내려 쓰지 않는다(자판을 나누지 않아도 같다).
@MainActor
final class LandscapeUITests: XCTestCase {
    private var safari: XCUIApplication!
    private var server: NWListener!

    override func setUp() async throws {
        let app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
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
        XCUIDevice.shared.system.open(URL(string: "http://127.0.0.1:8767/")!)
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
        server.cancel()
    }

    private func shot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(_ ids: String...) { for id in ids { safari.keys[id].tap() } }

    func testTypingOnTheSplitKeyboard() {
        let field = safari.webViews.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        XCTAssertTrue(safari.keys["space"].waitForExistence(timeout: 10), "AI 키보드가 뜨지 않음")
        XCTAssertFalse(safari.keys["space2"].exists, "세로는 그대로")

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(safari.keys["space2"].waitForExistence(timeout: 10), "가로에서 나뉘지 않음")
        sleep(2)
        let q = safari.keys["q"].frame, p = safari.keys["p"].frame, t = safari.keys["t"].frame, y = safari.keys["y"].frame
        print("LANDSCAPE screen \(safari.frame) q \(q) t \(t) y \(y) p \(p) height \(safari.keys["space"].frame)")
        if safari.keys["q"].label != "ㅂ" { tap("language") }
        XCTAssertFalse(safari.keys["1"].exists, "숫자 줄은 없다")
        // 화면 아래에서 첫 줄까지. 더 높으면 카카오톡의 입력 칸이 가려진다.
        XCTAssertLessThan(safari.frame.maxY - q.minY, 190)
        shot("korean")
        tap("g", "k", "s", "space2", "numbers", "1", "0")
        tap("numbers", "period")
        XCTAssertEqual(field.value as? String, "한 10.")
        tap("numbers")
        shot("numbers")
        tap("@")
        tap("symbols")
        shot("symbols")
        tap("£")
        XCTAssertEqual(field.value as? String, "한 10.@£")
        tap("numbers", "language")
        shot("english")
        safari.keys["w"].press(forDuration: 0.7)
        XCTAssertEqual(field.value as? String, "한 10.@£2")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(safari.keys["space2"].waitForNonExistence(timeout: 10), "세로로 돌아오면 한 덩어리")
        XCTAssertEqual(safari.keys["q"].frame.height, 43, accuracy: 1, "세로 키 높이는 그대로")
        shot("portrait")
    }
}
