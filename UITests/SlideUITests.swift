import XCTest

/// 앱에서 슬라이드 입력을 켜고 실제 칸에 단어가 들어가는지 본다. XCUITest는 직선으로만 끌 수 있다.
@MainActor
final class SlideUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }

    private var value: String {
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    private func start(slide: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        app.launchArguments = []
        if slide {
            let toggle = app.switches["slideTyping"].firstMatch
            for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
            toggle.switches.firstMatch.tap()
            XCTAssertEqual(toggle.value as? String, "1")
            for _ in 0..<5 where !field.isHittable { app.swipeDown() }
        }
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(3)
    }

    private func korean(_ on: Bool) {
        let label = app.keys["q"].label
        if (label == "ㅂ" || label == "ㅃ") != on { app.keys["language"].tap() }
    }

    private func drag(_ from: String, _ to: String) {
        let middle = CGVector(dx: 0.5, dy: 0.5)
        app.keys[from].coordinate(withNormalizedOffset: middle)
            .press(forDuration: 0.02, thenDragTo: app.keys[to].coordinate(withNormalizedOffset: middle),
                   withVelocity: 500, thenHoldForDuration: 0)
        usleep(700_000)
    }

    func testSlideInsertsSwapsAndUndoes() {
        start(slide: true)
        korean(false)
        drag("t", "o")
        XCTAssertEqual(value, "To ", "문장 첫머리는 대문자")
        drag("i", "t")
        let two = value
        XCTAssertTrue(two.hasPrefix("To ") && two.hasSuffix(" ") && two.count > 4, two)

        // 다른 후보를 누르면 덧붙이지 않고 바꾼다.
        let other = app.buttons["candidate-0"]
        XCTAssertTrue(other.waitForExistence(timeout: 2))
        let word = other.label
        other.tap()
        usleep(500_000)
        XCTAssertEqual(value, "To \(word) ")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "slide"
        shot.lifetime = .keepAlways
        add(shot)

        app.keys["delete"].tap()
        usleep(500_000)
        XCTAssertEqual(value, "To ")

        korean(true)
        drag("s", "k")
        XCTAssertEqual(value, "To 나 ")
        app.keys["delete"].tap()
        usleep(500_000)
        XCTAssertEqual(value, "To ")
    }

    func testOffByDefaultTypesOneKey() {
        start(slide: false)
        korean(true)
        drag("s", "k")
        XCTAssertEqual(value, "ㅏ")
    }
}
