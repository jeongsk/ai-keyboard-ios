import XCTest

/// 시스템이 어두운 상태에서 앱만 밝게 강제해도 키보드가 창 모양을 따르는지 본다.
@MainActor
final class ThemeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        app = XCUIApplication()
    }

    override func tearDown() async throws {
        app.terminate()
    }

    func testKeyboardFollowsForcedLight() throws {
        let original = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = original }
        XCUIDevice.shared.appearance = .dark

        // 앱만 밝게 강제하면 키 배경이 흰색이라 밝다.
        XCTAssertGreaterThanOrEqual(try keyBrightness(launch: ["-reset", "-forceLight"]), 0.95)
        // 강제하지 않으면 시스템을 따라 어두워진다.
        let brightness = try keyBrightness(launch: ["-reset"])
        try checkAppearance(dark: true)
        XCTAssertLessThan(brightness, 0.5)
    }

    /// 앱을 띄워 sample 칸을 누르고, q 키 왼쪽 위 안쪽 픽셀의 밝기를 잰다.
    private func keyBrightness(launch arguments: [String]) throws -> CGFloat {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
        let field = app.descendants(matching: .any)["sample"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        let key = app.keys["q"]
        XCTAssertTrue(key.waitForExistence(timeout: 10))
        sleep(2)
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        let point = CGPoint(x: key.frame.minX + 6, y: key.frame.minY + 8)
        return brightness(of: image, at: point, scale: scale)
    }

    /// CGImage를 1x1 sRGB 컨텍스트에 그려 픽셀 밝기(0...1)를 읽는다.
    private func brightness(of image: CGImage, at point: CGPoint, scale: CGFloat) -> CGFloat {
        let x = min(max(Int(point.x * scale), 0), image.width - 1)
        let y = min(max(Int(point.y * scale), 0), image.height - 1)
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                          bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.draw(image, in: CGRect(x: -CGFloat(x), y: -CGFloat(image.height - 1 - y),
                                           width: CGFloat(image.width), height: CGFloat(image.height)))
        }
        let r = CGFloat(pixel[0]) / 255, g = CGFloat(pixel[1]) / 255, b = CGFloat(pixel[2]) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
}
