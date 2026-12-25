import XCTest

/// 첫 화면 맨 아래에 설치한 버전이 보이고, 누르면 업데이트 내역과 최신 버전 확인이 나온다.
@MainActor
final class VersionUITests: XCTestCase {
    private var app: XCUIApplication!

    /// `latest`는 GitHub 대신 쓸 최신 버전.
    private func open(latest: String) {
        app = XCUIApplication()
        app.launchArguments = ["-updateStub", latest]
        app.launch()
        let version = app.staticTexts["appVersion"]
        for _ in 0..<8 where !(version.exists && version.isHittable) { app.swipeUp() }
        XCTAssertTrue(version.isHittable)
        XCTAssertNotNil(version.label.firstMatch(of: /버전 \d+\.\d+\.\d+ \(\d+\)$/), version.label)
        screenshot("version")
        version.tap()
        XCTAssertTrue(app.navigationBars["업데이트 내역"].waitForExistence(timeout: 5))
        app.buttons["checkUpdate"].tap()
        XCTAssertTrue(app.staticTexts["updateResult"].waitForExistence(timeout: 5))
    }

    private var result: String { app.staticTexts["updateResult"].label }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testHistoryAndNewerVersion() {
        open(latest: "99.0.0")
        XCTAssertTrue(result.hasPrefix("새 버전 99.0.0이 있습니다"), result)
        XCTAssertTrue(app.staticTexts["시험 항목"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '(설치됨)'")).firstMatch.exists)
        screenshot("changelog")
    }

    func testInstalledIsNewerThanPublished() {
        open(latest: "0.9")
        XCTAssertEqual(result, "공개된 버전(0.9)보다 새 버전입니다.")
    }

    func testOffline() {
        open(latest: "offline")
        XCTAssertTrue(result.hasPrefix("확인하지 못했습니다"), result)
    }
}
