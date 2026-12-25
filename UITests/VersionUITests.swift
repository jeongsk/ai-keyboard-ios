import XCTest

/// 첫 화면 맨 아래에 설치한 버전과 빌드 번호가 보인다.
@MainActor
final class VersionUITests: XCTestCase {
    func testVersionIsShownAtTheBottom() {
        let app = XCUIApplication()
        app.launch()
        let version = app.staticTexts["appVersion"]
        for _ in 0..<8 where !(version.exists && version.isHittable) { app.swipeUp() }
        XCTAssertTrue(version.isHittable)
        XCTAssertNotNil(version.label.wholeMatch(of: /버전 \d+\.\d+\.\d+ \(\d+\)/), version.label)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "version"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
