import XCTest

/// 우리 키보드 사진과 키 위치. build/ours/ 에 저장한다(순정 쪽은 ReferenceTests).
@MainActor
final class CompareTests: XCTestCase {
    func testOurKeyboard() throws {
        let mode = XCUIDevice.shared.appearance == .dark ? "dark" : "light"
        let app = XCUIApplication()
        app.launch()
        app.descendants(matching: .any)["sample"].firstMatch.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
        for _ in 0..<2 {
            let language = app.keys["q"].label == "ㅂ" ? "korean" : "english"
            try record(app, "\(mode)-\(language)")
            if language == "english" {
                // 자동 대문자를 끈 소문자 판
                app.keys["shift"].tap()
                try record(app, "\(mode)-english-lower")
            }
            app.keys["numbers"].tap()
            try record(app, "\(mode)-\(language)-123")
            app.keys["symbols"].tap()
            try record(app, "\(mode)-\(language)-sym")
            // 숫자·기호판에는 한/영 키가 없어 글자판으로 돌아가 바꾼다.
            app.keys["numbers"].tap()
            app.keys["language"].tap()
        }
    }

    /// 누른 글자 확대 표시를 밖에서(simctl) 찍을 수 있게 길게 누른다.
    func testHoldKey() {
        let app = XCUIApplication()
        app.launch()
        app.descendants(matching: .any)["sample"].firstMatch.tap()
        XCTAssertTrue(app.keys["g"].waitForExistence(timeout: 10))
        sleep(2)
        app.keys["g"].press(forDuration: 6)
    }

    /// 추천 줄: 바뀔 글이 있는 상태.
    func testOurBar() throws {
        let mode = XCUIDevice.shared.appearance == .dark ? "dark" : "light"
        let app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        app.descendants(matching: .any)["sample"].firstMatch.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
        if app.keys["q"].label == "ㅂ" { app.keys["language"].tap() }
        for key in "recieve" { app.keys[String(key)].tap() }
        try record(app, "\(mode)-recieve")
    }

    /// 양방향 변환을 한 번씩 한 뒤 멈춰 둔다. 그동안 밖에서 footprint로 확장의 메모리를 잰다.
    func testIdleAfterConversion() {
        let app = XCUIApplication()
        app.launch()
        app.descendants(matching: .any)["sample"].firstMatch.tap()
        XCTAssertTrue(app.keys["g"].waitForExistence(timeout: 10))
        sleep(2)
        if app.keys["q"].label != "ㅂ" { app.keys["language"].tap() }
        for key in ["h", "e", "l", "l", "o", "space", "language", "d", "k", "s", "s", "u", "d", "space", "language"] {
            app.keys[key].tap()
        }
        sleep(10)
    }

    private func record(_ app: XCUIApplication, _ name: String) throws {
        sleep(1)
        let dir = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "build/ours")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appending(path: "\(name).png"))
        try app.debugDescription.write(to: dir.appending(path: "\(name).txt"), atomically: true, encoding: .utf8)
    }
}
