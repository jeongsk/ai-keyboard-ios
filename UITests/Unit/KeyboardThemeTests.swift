import UIKit
import XCTest

/// 테마 색의 대비와, 뷰에 전해지는지.
@MainActor
final class KeyboardThemeTests: XCTestCase {
    private typealias RGB = (r: Double, g: Double, b: Double)

    /// 순정은 배경을 칠하지 않는다. 뒤가 비치는 시스템 배경을 빈 화면에서 잰 값으로 대신한다.
    private func systemBackground(_ dark: Bool) -> UIColor {
        dark ? UIColor(red: 32 / 255, green: 32 / 255, blue: 32 / 255, alpha: 1)
            : UIColor(red: 224 / 255, green: 225 / 255, blue: 232 / 255, alpha: 1)
    }

    /// 화면에서 실제로 만나는 (글자, 바탕) 쌍 전부. 바탕은 아래에서 위로 겹치는 순서다.
    private static let pairs: [(name: String, text: KeyPath<ThemeColors, UIColor>, on: [KeyPath<ThemeColors, UIColor>])] = [
        ("키 글자", \.text, [\.key]),
        ("눌린 키 글자", \.text, [\.pressedKey]),
        ("길게 누르기 표시", \.barText, [\.key]),
        ("한/A 표시", \.hint, [\.key]),
        ("눌린 스페이스의 한/A 표시", \.hint, [\.pressedKey]),
        ("글자 확대와 메뉴", \.text, [\.popup]),
        ("강조한 메뉴 항목", \.text, [\.popup, \.menuHighlight]),
        ("추천 줄", \.barText, []),
        ("강조한 추천", \.barTextHighlighted, [\.barHighlight]),
        ("패널 제목과 버튼", \.text, []),
        ("AI 안내", \.aiText, []),
        ("AI 결과", \.aiText, [\.key]),
        ("AI 결과의 바뀐 낱말", \.mark, [\.key]),
        ("이모지 머리글과 탭", \.secondaryText, []),
        ("고른 이모지 탭", \.accent, []),
        ("빠른 설정 꺼짐 표시", \.secondaryText, [\.key]),
        ("빠른 설정 켜짐 표시", \.accent, [\.key]),
        ("검색 키와 바꾸기", \.accentText, [\.accent]),
        ("문구 둘째 줄", \.barTextHighlighted, []),
        ("눌린 문구", \.text, [\.pressedKey]),
        ("눌린 문구 둘째 줄", \.barTextHighlighted, [\.pressedKey]),
    ]

    /// 순정은 지금 모양을 그대로 두기로 해서 iOS 색의 대비가 4.5에 못 미치는 쌍이 남는다.
    private static let standardBelowAA: Set<String> = [
        "밝음 한/A 표시", // 1.73
        "밝음 눌린 스페이스의 한/A 표시", // 1.61
        "밝음 이모지 머리글과 탭", // 3.09
        "밝음 고른 이모지 탭", // 2.70
        "밝음 빠른 설정 꺼짐 표시", // 3.44
        "밝음 빠른 설정 켜짐 표시", // 3.52
        "밝음 검색 키와 바꾸기", // 3.52
        "어두움 한/A 표시", // 2.14
        "어두움 눌린 스페이스의 한/A 표시", // 1.69
        "어두움 빠른 설정 꺼짐 표시", // 4.11
        "어두움 빠른 설정 켜짐 표시", // 3.00
        "어두움 검색 키와 바꾸기", // 3.23
    ]

    func testEveryPairMeetsAA() {
        for theme in KeyboardTheme.allCases {
            for dark in [false, true] {
                var below: Set<String> = []
                for pair in Self.pairs {
                    let ratio = contrast(pair.text, on: pair.on, theme, dark)
                    guard ratio < 4.5 else { continue }
                    below.insert("\(dark ? "어두움" : "밝음") \(pair.name)")
                    if theme != .standard {
                        XCTFail("\(theme.title) \(dark ? "어두움" : "밝음") \(pair.name): \(ratio)")
                    }
                }
                if theme == .standard {
                    let expected = Self.standardBelowAA.filter { $0.hasPrefix(dark ? "어두움" : "밝음") }
                    XCTAssertEqual(below, expected, "순정의 예외 목록이 실제와 다르다")
                }
            }
        }
    }

    /// 고대비는 이름값을 하도록 모든 쌍이 AAA(7:1) 이상이어야 한다.
    func testContrastThemeMeetsAAA() {
        for dark in [false, true] {
            for pair in Self.pairs {
                let ratio = contrast(pair.text, on: pair.on, .contrast, dark)
                XCTAssertGreaterThanOrEqual(ratio, 7, "\(dark ? "어두움" : "밝음") \(pair.name)")
            }
        }
    }

    /// 순정 말고는 뒤에 비치는 화면에 따라 대비가 달라지지 않게 불투명해야 한다.
    func testOtherThemesAreOpaque() throws {
        for theme in KeyboardTheme.allCases where theme != .standard {
            for dark in [false, true] {
                let colors = theme.colors(dark: dark)
                for color in [try XCTUnwrap(colors.background), colors.key, colors.pressedKey, colors.popup,
                              colors.menuHighlight, colors.barHighlight, colors.accent, colors.text, colors.mark] {
                    XCTAssertEqual(color.cgColor.alpha, 1)
                }
            }
        }
        XCTAssertNil(KeyboardTheme.standard.colors(dark: false).background)
    }

    /// 모든 테마는 시스템의 밝음·어두움을 따른다. 순정은 색 표 하나가 알아서 바뀐다.
    func testEveryThemeFollowsSystemAppearance() throws {
        for theme in KeyboardTheme.allCases where theme != .standard {
            let light = try XCTUnwrap(theme.colors(dark: false).background)
            let dark = try XCTUnwrap(theme.colors(dark: true).background)
            XCTAssertNotEqual(hex(light), hex(dark), theme.title)
        }
        // 전에 한쪽뿐이던 색은 그대로다.
        XCTAssertEqual(hex(try XCTUnwrap(KeyboardTheme.sand.colors(dark: false).background)), "EADFCB")
        XCTAssertEqual(hex(try XCTUnwrap(KeyboardTheme.navy.colors(dark: true).background)), "141C2E")
    }

    /// 자판 배경은 맨 아래에서 시스템 배경으로 흐려진다. 배경 바로 위의 글자(이모지 판, 빠른 설정, AI 패널)는
    /// 테마 배경 쪽 끝(위의 시험들)뿐 아니라 시스템 배경 쪽 끝에서도 읽혀야 한다.
    func testTextOnFadedBackgroundStaysReadable() {
        let direct: [KeyPath<ThemeColors, UIColor>] = [\.text, \.aiText, \.secondaryText, \.hint, \.accent, \.barText]
        for theme in KeyboardTheme.allCases where theme != .standard {
            for dark in [false, true] {
                let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
                let base = blend(systemBackground(dark), over: (0, 0, 0), traits)
                for role in direct {
                    let top = blend(theme.colors(dark: dark)[keyPath: role], over: base, traits)
                    let (a, b) = (luminance(top), luminance(base))
                    XCTAssertGreaterThanOrEqual((max(a, b) + 0.05) / (min(a, b) + 0.05), theme == .contrast ? 7 : 4.5,
                                                "\(theme.title) \(dark ? "어두움" : "밝음") \(role)")
                }
            }
        }
    }

    /// 맨 아래 가장자리는 시스템 배경에 가깝고, 흐리기 위쪽은 테마 배경 그대로다.
    func testBackgroundFadesIntoSystemBackground() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        window.overrideUserInterfaceStyle = .light
        window.backgroundColor = systemBackground(false)
        let keyboard = KeyboardView()
        keyboard.theme = .contrast
        window.addSubview(keyboard)
        window.isHidden = false
        defer { window.isHidden = true }
        let above = CGPoint(x: 1, y: KeyboardView.height - ThemeBackground.fadeHeight - 4)
        let bottom = CGPoint(x: 1, y: KeyboardView.height - 1)
        XCTAssertEqual(pixel(window, above), "B0B0B8")
        // 마지막 픽셀의 가운데는 끝보다 조금 위라 완전히 같지는 않다.
        let red = try XCTUnwrap(Int(pixel(window, bottom).prefix(2), radix: 16))
        XCTAssertEqual(Double(red), 0xE0, accuracy: 3)
    }

    /// 슬라이드 경로는 고른 테마의 강조색이다.
    func testSlideTrailUsesThemeAccent() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        window.overrideUserInterfaceStyle = .light
        let keyboard = KeyboardView()
        keyboard.frame = window.bounds
        window.addSubview(keyboard)
        window.isHidden = false
        defer { window.isHidden = true }
        keyboard.theme = .contrast
        keyboard.slideEnabled = true
        keyboard.isVoiceOverRunning = { false }
        window.layoutIfNeeded()
        func center(_ id: String) throws -> CGPoint {
            try XCTUnwrap(keyboard.subviews.first { $0.accessibilityIdentifier == id }).center
        }
        let finger = NSObject()
        keyboard.touchDown(ObjectIdentifier(finger), at: try center("h"))
        keyboard.touchMove(ObjectIdentifier(finger), to: try center("o"))
        let trail = try XCTUnwrap(keyboard.subviews.first { $0 is SlideTrailView })
        let line = try XCTUnwrap(trail.layer.sublayers?.first as? CAShapeLayer)
        let accent = KeyboardTheme.contrast.colors(dark: false).accent.withAlphaComponent(0.35)
        XCTAssertEqual(line.strokeColor, accent.cgColor)
    }

    /// 키보드가 다시 뜰 때 뷰는 그대로일 수 있다. 이미 만든 뷰도 새 색으로 바뀌어야 한다.
    func testChangingThemeRecolorsExistingViews() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        window.overrideUserInterfaceStyle = .light
        window.backgroundColor = systemBackground(false)
        let keyboard = KeyboardView()
        window.addSubview(keyboard)
        window.isHidden = false
        defer { window.isHidden = true }

        let corner = CGPoint(x: 12, y: 60) // q 키 안쪽
        let gap = CGPoint(x: 200, y: 48) // 추천 줄과 첫 줄 사이
        XCTAssertEqual(pixel(window, corner), hex(.white))
        for theme in [KeyboardTheme.navy, .sand, .sage, .contrast] {
            keyboard.theme = theme
            // 테마를 둔 채 시스템 밝기만 바꿔도 이미 만든 뷰가 새 색으로 칠해져야 한다.
            for dark in [false, true, false] {
                window.overrideUserInterfaceStyle = dark ? .dark : .light
                let colors = theme.colors(dark: dark)
                let name = "\(theme.title) \(dark ? "어두움" : "밝음")"
                XCTAssertEqual(pixel(window, corner), hex(colors.key), name)
                XCTAssertEqual(pixel(window, gap), hex(try XCTUnwrap(colors.background)), name)
                XCTAssertEqual(keyboard.traitCollection.userInterfaceStyle, dark ? .dark : .light, name)
            }
        }
        keyboard.theme = .standard
        XCTAssertEqual(pixel(window, corner), hex(.white))
        XCTAssertEqual(pixel(window, gap), hex(systemBackground(false)))
    }

    // MARK: - 도구

    private func contrast(_ text: KeyPath<ThemeColors, UIColor>, on layers: [KeyPath<ThemeColors, UIColor>],
                          _ theme: KeyboardTheme, _ dark: Bool) -> Double {
        let colors = theme.colors(dark: dark)
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        var base = blend(colors.background ?? systemBackground(dark), over: (0, 0, 0), traits)
        for layer in layers { base = blend(colors[keyPath: layer], over: base, traits) }
        let top = blend(colors[keyPath: text], over: base, traits)
        let (a, b) = (luminance(top), luminance(base))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private func blend(_ color: UIColor, over base: RGB, _ traits: UITraitCollection) -> RGB {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r * a + base.r * (1 - a), g * a + base.g * (1 - a), b * a + base.b * (1 - a))
    }

    private func luminance(_ color: RGB) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
    }

    private func hex(_ color: UIColor) -> String {
        let c = blend(color, over: (0, 0, 0), UITraitCollection(userInterfaceStyle: .light))
        return String(format: "%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded()))
    }

    private func pixel(_ window: UIWindow, _ point: CGPoint) -> String {
        window.layoutIfNeeded()
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let height = window.bounds.height
        context.draw(image.cgImage!, in: CGRect(x: -point.x, y: point.y - height + 1, width: window.bounds.width, height: height))
        return String(format: "%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }
}
