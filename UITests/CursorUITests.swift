import XCTest

/// 스페이스를 길게 누른 채 끌어 커서를 위아래로 옮긴 뒤, 친 글자가 들어간 자리로 커서 자리를 본다.
@MainActor
final class CursorUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.textViews["lines"] }

    private func open(_ text: String) {
        app = XCUIApplication()
        app.launchArguments = ["-lines"]
        app.launchEnvironment = ["LINES_TEXT": text]
        app.launch()
        // 글 아래 빈 곳을 누르면 커서가 글 끝에 선다.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.95)).tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10), "AI 키보드가 뜨지 않음")
        sleep(2)
        // 숫자판에서는 조합 없이 한 글자씩 들어간다.
        app.keys["numbers"].tap()
    }

    private func drag(dx: CGFloat, dy: CGFloat) {
        let space = app.keys["space"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        space.press(forDuration: 0.7, thenDragTo: space.withOffset(CGVector(dx: dx, dy: dy)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
        usleep(500_000)
    }

    private var value: String { field.value as? String ?? "" }

    func testUpAndDownAcrossLines() {
        open("abcdef\nab\n\nabcdef")
        app.keys["1"].tap()
        XCTAssertEqual(value, "abcdef\nab\n\nabcdef1")
        drag(dx: 0, dy: -60)
        app.keys["2"].tap()
        XCTAssertEqual(value, "abcdef2\nab\n\nabcdef1", "세 줄 위 같은 칸")
        drag(dx: 0, dy: 22)
        app.keys["3"].tap()
        XCTAssertEqual(value, "abcdef2\nab3\n\nabcdef1", "한 줄 아래, 짧은 줄은 끝")
        drag(dx: -20, dy: 0)
        app.keys["4"].tap()
        XCTAssertEqual(value, "abcdef2\na4b3\n\nabcdef1", "옆으로 두 글자")
    }

    func testMovesInsideAWrappedParagraph() {
        let text = String(repeating: "가나다라마 바사아자차 ", count: 12)
        open(text)
        drag(dx: 0, dy: -40)
        app.keys["1"].tap()
        let at = value.distance(from: value.startIndex, to: value.firstIndex(of: "1") ?? value.startIndex)
        let lines = Double(text.count - at)
        XCTAssertTrue((30...60).contains(lines), "두 줄쯤 위여야 한다: \(lines)글자 앞")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
    }
}
