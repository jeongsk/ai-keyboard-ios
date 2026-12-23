import XCTest

/// 순정 키보드 참조 사진과 키 위치. build/ref/ 에 저장한다.
/// 시뮬레이터에 순정 한글·영문 키보드만 켜진 상태에서 돌린다. REF_MODE=light|dark
final class ReferenceTests: XCTestCase {
    func testNativeKeyboards() throws {
        let mode = XCUIDevice.shared.appearance == .dark ? "dark" : "light"
        let app = XCUIApplication()
        app.launch()
        app.descendants(matching: .any)["sample"].firstMatch.tap()
        sleep(2)
        try XCTSkipIf(app.keys["language"].exists, "AI 키보드가 켜져 있으면 건너뛴다")
        for _ in 0..<2 {
            let language = app.keyboards.keys["ㅂ"].exists ? "korean" : "english"
            try record(app, "\(mode)-\(language)")
            app.keyboards.keys["more"].firstMatch.tap()
            sleep(1)
            try record(app, "\(mode)-\(language)-123")
            app.keyboards.descendants(matching: .any)["shift"].firstMatch.tap()
            sleep(1)
            try record(app, "\(mode)-\(language)-sym")
            app.keyboards.keys["more"].firstMatch.tap()
            sleep(1)
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 42, dy: 833)).tap()
            sleep(1)
        }
    }

    private func record(_ app: XCUIApplication, _ name: String) throws {
        let dir = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "build/ref")
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appending(path: "\(name).png"))
        try app.keyboards.firstMatch.debugDescription.write(to: dir.appending(path: "\(name).txt"), atomically: true, encoding: .utf8)
    }
}
