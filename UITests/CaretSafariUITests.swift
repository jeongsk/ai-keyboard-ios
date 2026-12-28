import Network
import XCTest

/// Safari의 글 칸은 커서를 글자 단위로 옮긴다. 스페이스를 끌어 이모지를 지날 때 다른 글자와 같은 자리에 서는지 본다.
@MainActor
final class CaretSafariUITests: XCTestCase {
    private var safari: XCUIApplication!
    private var server: NWListener!
    private var field: XCUIElement { safari.webViews.textViews.firstMatch }

    /// 글과 처음 커서 자리(글자 수).
    private static let pages: [(text: String, caret: Int)] = [
        ("abXcdefghijklmnopqrs", 0), ("ab👨‍👩‍👧cdefghijklmnopqrs", 0), ("ab👍cdefghijklmnopqrs", 0), ("ab🇰🇷cdefghijklmnopqrs", 0),
        ("abcdefghijklmnopXqrs", 20), ("abcdefghijklmnop👨‍👩‍👧qrs", 20),
        ("abXcdef\nghijklm\nnopqrst", 5), ("ab👨‍👩‍👧cdef\nghijklm\nnopqrst", 5),
        ("abcdefg\nhiXjklm\nnopqrst", 13), ("abcdefg\nhi👨‍👩‍👧jklm\nnopqrst", 13),
        ("abcX", 3), ("abc👨‍👩‍👧", 3),
        ("abXcd", 4), ("ab👨‍👩‍👧cd", 4),
    ]

    override func setUp() async throws {
        continueAfterFailure = false
        safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        server = try NWListener(using: .tcp, on: 8768)
        let pages = Self.pages
        server.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                let path = String(decoding: data ?? Data(), as: UTF8.self).split(separator: " ").dropFirst().first ?? "/0"
                let page = pages[min(Int(path.dropFirst()) ?? 0, pages.count - 1)]
                let start = page.text.prefix(page.caret).utf16.count
                let html = """
                <meta charset=utf-8><meta name=viewport content='width=device-width'>
                <textarea autocorrect=off style='width:90%;height:120px;font-size:17px'>\(page.text)</textarea>
                <button id=b>none</button>
                <script>
                const t = document.querySelector('textarea'), b = document.querySelector('#b');
                t.addEventListener('focus', () => setTimeout(() => { t.setSelectionRange(\(start), \(start)); }, 700));
                document.addEventListener('selectionchange', () => { b.textContent = 'at ' + t.selectionStart; });
                </script>
                """
                let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        server.start(queue: .global())
    }

    override func tearDown() async throws { server.cancel() }

    /// 끈 뒤 커서 앞의 글자 수.
    private func drag(_ page: Int, dx: CGFloat, dy: CGFloat = 0) throws -> Int {
        safari.launch()
        XCUIDevice.shared.system.open(URL(string: "http://127.0.0.1:8768/\(page)")!)
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        let key = safari.keys["space"]
        XCTAssertTrue(key.waitForExistence(timeout: 10), "AI 키보드가 뜨지 않음")
        sleep(2)
        let space = key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // 스크립트가 놓은 커서는 Safari가 키보드에 알리지 않는다. 한 걸음 갔다 와서 문맥을 새로 받는다.
        if Self.pages[page].caret > 0 {
            for dx: CGFloat in [-10, 10] {
                space.press(forDuration: 0.7, thenDragTo: space.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
                sleep(1)
            }
        }
        space.press(forDuration: 0.7, thenDragTo: space.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        let label = safari.webViews.buttons.firstMatch.label
        let offset = try XCTUnwrap(Int(label.replacingOccurrences(of: "at ", with: "")), label)
        return (Self.pages[page].text as NSString).substring(to: offset).count
    }

    /// 옆으로 가면 이모지도 다른 글자 하나와 같다.
    func testSidewaysPassesEmojiLikeAnyCharacter() throws {
        for (plain, emojis, dx) in [(0, [1, 2, 3], 60), (4, [5], -60), (10, [11], 60)] as [(Int, [Int], CGFloat)] {
            let expected = try drag(plain, dx: dx)
            XCTAssertNotEqual(expected, Self.pages[plain].caret, "커서가 움직이지 않음")
            for page in emojis {
                XCTAssertEqual(try drag(page, dx: dx), expected, Self.pages[page].text)
            }
        }
    }

    /// 위아래는 가로 자리를 지키므로 넓은 이모지 뒤에서는 X 글보다 뒤에 선다. 이모지 글의 기대값은 문맥이 정확할 때
    /// 글자 폭으로 계산한 자리이고, Safari가 이모지 앞뒤 문맥을 조금 다르게 줄 때가 있어 한 글자까지 본다.
    /// 글의 처음과 끝에서는 그대로 있는다.
    func testUpAndDownWithEmoji() throws {
        for (page, dy, expected, tolerance) in [
            (6, 40, 21, 0), (7, 40, 23, 1),
            (8, 40, 20, 0), (9, 40, 21, 1),
            (8, -40, 4, 0), (9, -40, 5, 1),
            (12, -40, 4, 0), (13, -40, 4, 0), (12, 40, 4, 0), (13, 40, 4, 0),
        ] as [(Int, CGFloat, Int, Int)] {
            let actual = try drag(page, dx: 0, dy: dy)
            XCTAssertLessThanOrEqual(abs(actual - expected), tolerance, "\(Self.pages[page].text) \(dy): \(actual), 기대 \(expected)")
        }
    }
}
