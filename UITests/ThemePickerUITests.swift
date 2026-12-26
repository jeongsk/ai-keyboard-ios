import XCTest

/// 앱에서 고른 테마가 키보드가 다음에 뜰 때 반영되는지. 앱과 키보드 확장을 끝내지 않고 이어서 바꾼다.
@MainActor
final class ThemePickerUITests: XCTestCase {
    private var app: XCUIApplication!
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    override func setUp() async throws {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    override func tearDown() async throws {
        app.terminate()
        app.launch() // "-reset"으로 순정으로 되돌린다.
    }

    func testChosenThemeAppearsNextTime() throws {
        let original = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = original }
        XCUIDevice.shared.appearance = .light

        XCTAssertEqual(try keyColor(), [255, 255, 255])
        try choose("navy")
        XCTAssertEqual(try keyColor(), [0xFB, 0xFC, 0xFF])
        try choose("sand")
        XCTAssertEqual(try keyColor(), [0xFF, 0xFA, 0xF0])
        // 테마는 그대로 두고 시스템만 어둡게 바꾼다.
        app.swipeDown(velocity: .fast)
        XCUIDevice.shared.appearance = .dark
        let darkColor = try keyColor()
        try checkAppearance(dark: true)
        XCTAssertEqual(darkColor, [0x46, 0x3B, 0x2D])
        app.swipeDown(velocity: .fast)
        XCUIDevice.shared.appearance = .light
        try choose("standard")
        XCTAssertEqual(try keyColor(), [255, 255, 255])
    }

    private func choose(_ name: String) throws {
        // 자판이 내려가지 않고 남아 목록 아래쪽을 가릴 수 있다.
        app.swipeDown(velocity: .fast)
        let link = element("themeSettings")
        // 위 막대나 자판에 가리면 탭을 빼앗기므로 둘 사이에 다 보일 때까지 조금씩 끈다.
        for _ in 0..<20 {
            let top = app.navigationBars.firstMatch.frame.maxY
            let key = app.keys["q"]
            let bottom = key.exists ? key.frame.minY - 60 : app.frame.maxY - 40
            if link.exists, link.frame.minY >= top, link.frame.maxY <= bottom { break }
            let down = link.exists && link.frame.minY < top
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 8, dy: 330))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: down ? 120 : -180)),
                        withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        link.tap()
        let row = element("theme-\(name)")
        XCTAssertTrue(element("theme-standard").waitForExistence(timeout: 5))
        // 아래쪽 행은 스크롤해야 만들어진다.
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        row.tap()
        XCTAssertTrue(row.isSelected)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "picker-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.navigationBars.buttons.firstMatch.tap()
        let field = element("sample")
        // 칸이 위 막대 밑에 걸치면 눌러도 포커스가 가지 않고 맨 위로 올라가기만 한다.
        let bar = app.navigationBars.firstMatch
        for _ in 0..<8 where !field.isHittable || field.frame.minY < bar.frame.maxY { app.swipeDown(velocity: .slow) }
    }

    /// 써 보기 칸을 눌러 키보드를 띄우고 q 키 왼쪽 위 안쪽의 색을 읽는다.
    private func keyColor() throws -> [UInt8] {
        element("sample").tap()
        let key = app.keys["q"]
        XCTAssertTrue(key.waitForExistence(timeout: 10))
        sleep(1)
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        let point = CGPoint(x: (key.frame.minX + 6) * scale, y: (key.frame.minY + 8) * scale)
        let pixel = try XCTUnwrap(image.cropping(to: CGRect(x: point.x.rounded(), y: point.y.rounded(), width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Array(bytes.prefix(3))
    }
}
