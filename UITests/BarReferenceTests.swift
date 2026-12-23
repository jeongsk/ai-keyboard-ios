import XCTest

/// 순정 추천 줄 사진과 후보를 누른 뒤의 동작. 순정 한글·영문 키보드만 켠 상태에서 돌린다.
@MainActor
final class BarReferenceTests: XCTestCase {
    func testNativeBar() throws {
        let mode = XCUIDevice.shared.appearance == .dark ? "dark" : "light"
        let app = XCUIApplication()
        app.launch()
        let field = app.descendants(matching: .any)["sample"].firstMatch
        field.tap()
        sleep(2)
        try XCTSkipIf(app.keys["language"].exists, "AI 키보드가 켜져 있으면 건너뛴다")
        if app.keyboards.keys["ㅂ"].exists {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 42, dy: 833)).tap()
            sleep(1)
        }
        func keys(_ text: String) {
            for key in text { app.keyboards.keys[key == " " ? "space" : String(key)].firstMatch.tap() }
        }
        func bar(_ column: Int) {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 67 + 134 * column, dy: 568)).tap()
            sleep(1)
        }
        var log: [String] = []
        func note(_ label: String) { log.append("\(label): [\(field.value as? String ?? "")]") }
        func clear() { app.buttons["clearSample"].tap(); sleep(1) }

        keys("Teh")
        sleep(1)
        try shot("\(mode)-typing")
        note("typed Teh")
        keys(" ")
        note("Teh space")
        sleep(1)
        try shot("\(mode)-after")
        clear()
        keys("Teh")
        sleep(1)
        bar(0)
        note("tap left(quoted)")
        clear()
        keys("Hel")
        sleep(1)
        bar(1)
        note("tap middle")
        keys(" ")
        note("tap middle, space")
        keys(" ")
        note("tap middle, space, space")
        clear()
        keys("Hel")
        sleep(1)
        bar(1)
        app.keyboards.keys["more"].firstMatch.tap()
        keys(".")
        note("tap middle, period")
        // 우리 쪽 CompareTests/testOurBar와 나란히 놓을 사진. 앞에 두면 다음 자동 대문자가 어긋난다.
        clear()
        XCTAssertTrue(app.keyboards.keys["R"].waitForExistence(timeout: 3) || app.keyboards.keys["more"].exists)
        if app.keyboards.keys["more"].exists, !app.keyboards.keys["r"].exists, !app.keyboards.keys["R"].exists { app.keyboards.keys["more"].firstMatch.tap() }
        keys("Recieve")
        sleep(1)
        try shot("\(mode)-recieve")
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        try log.joined(separator: "\n").write(to: root.appending(path: "build/ref2/\(mode)-behavior.txt"), atomically: true, encoding: .utf8)
    }

    private func shot(_ name: String) throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: root.appending(path: "build/ref2/\(name).png"))
    }
}
