import XCTest

/// 입력 칸 종류별 시작 자판, return 표시, 동시에 누르기. TypingTests와 같은 시뮬레이터 상태에서 돌린다.
@MainActor
final class FieldTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        app = XCUIApplication()
        app.launchArguments = ["-fields"]
        app.launch()
    }

    private func focus(_ id: String) -> XCUIElement {
        let field = app.textFields[id]
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10), "\(id): AI 키보드가 뜨지 않음")
        sleep(2)
        screenshot(id)
        return field
    }

    private func tap(_ ids: String...) {
        for id in ids { app.keys[id].tap() }
    }

    private func assertNotConverted(_ id: String) {
        let field = focus(id)
        XCTAssertEqual(app.keys["q"].label, "q", "영문 자판, 자동 대문자 없이 시작")
        for key in "dkssud" { tap(String(key)) }
        tap("space")
        XCTAssertEqual(field.value as? String, "dkssud ")
    }

    func testURL() { assertNotConverted("url") }
    func testEmail() { assertNotConverted("email") }

    func testNumberPad() {
        let field = focus("number")
        XCTAssertTrue(app.keys["1"].exists, "숫자판으로 시작")
        tap("1", "2")
        XCTAssertEqual(field.value as? String, "12")
    }

    func testSearchReturnKey() {
        _ = focus("search")
        XCTAssertEqual(app.keys["return"].label, "검색")
    }

    func testSendReturnKey() {
        _ = focus("send")
        XCTAssertEqual(app.keys["return"].label, "보내기")
    }

    /// 두 손가락이 같은 때에 닿아도 둘 다 입력된다.
    func testTwoSimultaneousTouches() {
        let field = focus("send")
        if app.keys["q"].label != "ㅂ" { tap("language") }
        app.keys["g"].twoFingerTap()
        XCTAssertEqual(field.value as? String, "ㅎㅎ")
    }

    /// shift에서 글자로 끌면 그 글자 하나만 쌍자음이 된다.
    func testDragFromShift() {
        let field = focus("send")
        if app.keys["q"].label != "ㅂ" { tap("language") }
        app.keys["shift"].press(forDuration: 0.1, thenDragTo: app.keys["r"])
        XCTAssertEqual(app.keys["r"].label, "ㄱ")
        tap("k", "r")
        XCTAssertEqual(field.value as? String, "깍")
    }

    private func screenshot(_ name: String) {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: root.appending(path: "build/field-\(name).png"))
    }
}
