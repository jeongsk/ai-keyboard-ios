import XCTest

/// 앱에서 켠 뒤 실제 칸에서 두 번 눌러 쌍자음이 되는지 본다.
@MainActor
final class DoubleTapUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }
    private var value: String { field.value as? String ?? "" }

    private func start(on: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        if on {
            let toggle = app.switches["doubleTap"].firstMatch
            for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "double-tap-settings"
            shot.lifetime = .keepAlways
            add(shot)
            toggle.switches.firstMatch.tap()
            XCTAssertEqual(toggle.value as? String, "1")
            for _ in 0..<5 where !field.isHittable { app.swipeDown() }
        }
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        // 사전을 읽을 때까지 기다린다.
        sleep(3)
        if !["ㅂ", "ㅃ"].contains(app.keys["q"].label) { app.keys["language"].tap() }
    }

    func testDoubleTapMakesTenseConsonants() {
        start(on: true)
        app.keys["q"].doubleTap()
        for key in "kd" { app.keys[String(key)].tap() }
        XCTAssertEqual(value, "빵")
        app.keys["space"].tap()
        for key in "dh" { app.keys[String(key)].tap() }
        app.keys["q"].doubleTap()
        app.keys["k"].tap()
        XCTAssertEqual(value, "빵 오빠")
        app.keys["space"].tap()
        for key in "gk" { app.keys[String(key)].tap() }
        app.keys["r"].doubleTap()
        app.keys["y"].tap()
        XCTAssertEqual(value, "빵 오빠 학교")
    }

    func testDoubleTapMakesYVowels() {
        start(on: true)
        app.keys["d"].tap()
        app.keys["o"].doubleTap()
        for key in "rl" { app.keys[String(key)].tap() }
        XCTAssertEqual(value, "얘기")
        app.keys["space"].tap()
        for key in "tpr" { app.keys[String(key)].tap() }
        app.keys["p"].doubleTap()
        XCTAssertEqual(value, "얘기 세계")
        app.keys["space"].tap()
        XCTAssertEqual(value, "얘기 세계 ")
    }

    /// 간격 단계는 켰을 때만 보이고 고른 값이 남는다. 간격 자체는 KeyboardCore 시험이 잰다.
    func testIntervalPickerIsSavedAndHidden() {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        let toggle = app.switches["doubleTap"].firstMatch
        let picker = app.segmentedControls["doubleTapInterval"]
        func scrollToToggle() {
            for _ in 0..<5 where !toggle.isHittable { app.swipeUp(velocity: .slow) }
        }
        scrollToToggle()
        XCTAssertFalse(picker.exists)
        toggle.switches.firstMatch.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 3), app.debugDescription)
        if !picker.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(picker.buttons["보통"].isSelected)
        picker.buttons["길게"].tap()
        XCTAssertTrue(picker.buttons["길게"].isSelected)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "double-tap-interval"
        shot.lifetime = .keepAlways
        add(shot)

        app.terminate()
        app.launchArguments = []
        app.launch()
        scrollToToggle()
        XCTAssertTrue(picker.waitForExistence(timeout: 3))
        XCTAssertTrue(picker.buttons["길게"].isSelected)
        toggle.switches.firstMatch.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 3))

        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    func testOffByDefault() {
        start(on: false)
        app.keys["q"].doubleTap()
        XCTAssertEqual(value, "ㅂㅂ")
    }
}
