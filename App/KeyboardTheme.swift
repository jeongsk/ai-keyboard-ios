import UIKit

/// 키보드 색 테마. 색은 모두 이 파일에서 정한다. 키 모양과 위치, 소리는 바꾸지 않는다.
enum KeyboardTheme: String, CaseIterable, Identifiable {
    case standard, contrast, sage, sand, navy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "순정"
        case .contrast: "고대비"
        case .sage: "세이지"
        case .sand: "모래"
        case .navy: "밤바다"
        }
    }

    func colors(dark: Bool) -> ThemeColors {
        switch self {
        case .standard: .standard
        case .contrast: dark ? .contrastDark : .contrastLight
        case .sage: dark ? .sageDark : .sageLight
        case .sand: dark ? .sandDark : .sandLight
        case .navy: dark ? .navyDark : .navyLight
        }
    }
}

struct ThemeColors: Sendable {
    /// 자판 뒤. nil이면 칠하지 않아 시스템 배경이 그대로 보인다.
    var background: UIColor?
    var key: UIColor
    var pressedKey: UIColor
    /// 글자 확대와 한/영 키 메뉴.
    var popup: UIColor
    var menuHighlight: UIColor
    /// 키, 메뉴, 패널의 글자.
    var text: UIColor
    /// AI 결과와 안내 글.
    var aiText: UIColor
    /// 머리글, 고르지 않은 탭, 꺼진 표시.
    var secondaryText: UIColor
    /// 스페이스의 '한/A' 표시와 못 쓰는 항목.
    var hint: UIColor
    var barText: UIColor
    var barTextHighlighted: UIColor
    var barHighlight: UIColor
    var separator: UIColor
    /// 검색·보내기 키, 바꾸기 버튼, 고른 탭, 켜진 표시.
    var accent: UIColor
    var accentText: UIColor
    /// AI 다듬기 미리 보기에서 바뀐 낱말.
    var mark: UIColor
}

// MARK: - 색

extension UIColor {
    static func dynamic(_ light: UIColor, _ dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
}

private func hex(_ value: UInt32) -> UIColor {
    UIColor(red: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1)
}

extension ThemeColors {
    /// 순정(iOS 27) 화면에서 잰 색. 어두운 화면의 키는 배경 위 반투명 흰색이다.
    static let standard = ThemeColors(
        background: nil,
        key: .dynamic(.white, UIColor(white: 1, alpha: 0.163)),
        pressedKey: .dynamic(UIColor(red: 0.80, green: 0.81, blue: 0.84, alpha: 1), UIColor(white: 1, alpha: 0.34)),
        popup: .dynamic(.white, UIColor(white: 0.42, alpha: 1)),
        menuHighlight: .systemBlue.withAlphaComponent(0.35),
        text: .label,
        aiText: .dynamic(UIColor(white: 0, alpha: 0.9), UIColor(white: 1, alpha: 0.9)),
        secondaryText: .secondaryLabel,
        hint: .tertiaryLabel,
        barText: .dynamic(UIColor(white: 0, alpha: 0.7), UIColor(white: 1, alpha: 0.6)),
        barTextHighlighted: .dynamic(UIColor(white: 0, alpha: 0.8), .white),
        barHighlight: .dynamic(UIColor(white: 1, alpha: 0.31), UIColor(white: 1, alpha: 0.37)),
        separator: .separator,
        accent: .systemBlue,
        accentText: .white,
        // 순정의 파랑은 작은 글자에는 대비가 모자라 더 진하게(어두운 화면은 더 밝게) 쓴다.
        mark: .dynamic(hex(0x0060C8), hex(0x7CC0FF)))

    // 아래 테마는 뒤에 비치는 화면과 관계없이 대비가 일정하도록 모두 불투명한 색을 쓴다.

    /// 고대비는 모든 글자가 7:1 이상이다.
    static let contrastLight = ThemeColors(
        background: 0xB0B0B8, key: 0xFFFFFF, pressedKey: 0xC7C7CC, popup: 0xFFFFFF, menuHighlight: 0xFFD60A,
        text: 0x000000, secondaryText: 0x000000, barHighlight: 0xFFFFFF, separator: 0x3A3A3C,
        accent: 0x001F5C, accentText: 0xFFFFFF)
    static let contrastDark = ThemeColors(
        background: 0x000000, key: 0x3A3A3C, pressedKey: 0x545458, popup: 0x545458, menuHighlight: 0x0040A0,
        text: 0xFFFFFF, secondaryText: 0xFFFFFF, barHighlight: 0x545458, separator: 0xAEAEB2,
        accent: 0xFFE45C, accentText: 0x000000)

    static let sageLight = ThemeColors(
        background: 0xDCE5DA, key: 0xFBFDF9, pressedKey: 0xC8D5C5, popup: 0xFFFFFF, menuHighlight: 0xCFE3D0,
        text: 0x1D2B20, secondaryText: 0x4A5A4D, barHighlight: 0xF3F8F1, separator: 0xAFBFAD,
        accent: 0x2F6B45, accentText: 0xFFFFFF)
    static let sageDark = ThemeColors(
        background: 0x1B241E, key: 0x36443A, pressedKey: 0x465549, popup: 0x4A5B4F, menuHighlight: 0x2F6B45,
        text: 0xEEF5EE, secondaryText: 0xB9C9BC, barHighlight: 0x44554A, separator: 0x4A5A4E,
        accent: 0x93D3A5, accentText: 0x10251A)

    static let sandLight = ThemeColors(
        background: 0xEADFCB, key: 0xFFFAF0, pressedKey: 0xDECFB5, popup: 0xFFFCF6, menuHighlight: 0xF0D9B8,
        text: 0x3A2E1F, secondaryText: 0x63533D, barHighlight: 0xF8F0E0, separator: 0xC7B798,
        accent: 0x8A4B1F, accentText: 0xFFFFFF)
    static let sandDark = ThemeColors(
        background: 0x292219, key: 0x463B2D, pressedKey: 0x574A39, popup: 0x5C4E3B, menuHighlight: 0x87501F,
        text: 0xF7EEDF, secondaryText: 0xD6C7AB, barHighlight: 0x544735, separator: 0x584A37,
        accent: 0xEDB47C, accentText: 0x2B1B0A)

    static let navyLight = ThemeColors(
        background: 0xDAE0EE, key: 0xFBFCFF, pressedKey: 0xC6D0E6, popup: 0xFFFFFF, menuHighlight: 0xCBDBF8,
        text: 0x141C2E, secondaryText: 0x44516F, barHighlight: 0xF2F5FD, separator: 0xACB8D3,
        accent: 0x2C5291, accentText: 0xFFFFFF)
    static let navyDark = ThemeColors(
        background: 0x141C2E, key: 0x2D3A56, pressedKey: 0x3D4C6C, popup: 0x45557A, menuHighlight: 0x2C5291,
        text: 0xEEF2FB, secondaryText: 0xB4C0DA, barHighlight: 0x3A4A6C, separator: 0x3D4B6B,
        accent: 0x8FB8FF, accentText: 0x0E1A33)

    private init(background: UInt32, key: UInt32, pressedKey: UInt32, popup: UInt32, menuHighlight: UInt32,
                 text: UInt32, secondaryText: UInt32, barHighlight: UInt32, separator: UInt32,
                 accent: UInt32, accentText: UInt32) {
        self.init(background: hex(background), key: hex(key), pressedKey: hex(pressedKey), popup: hex(popup),
                  menuHighlight: hex(menuHighlight), text: hex(text), aiText: hex(text),
                  secondaryText: hex(secondaryText), hint: hex(secondaryText), barText: hex(secondaryText),
                  barTextHighlighted: hex(text), barHighlight: hex(barHighlight), separator: hex(separator),
                  accent: hex(accent), accentText: hex(accentText), mark: hex(accent))
    }
}

// MARK: - 뷰에 전하기

/// 테마를 뷰 계층으로 전한다. 값이 바뀌면 아래 색을 쓰는 뷰가 다시 칠해진다.
struct KeyboardThemeTrait: UITraitDefinition {
    static let defaultValue = KeyboardTheme.standard
    static let affectsColorAppearance = true
}

extension UITraitCollection {
    var keyboardTheme: KeyboardTheme { self[KeyboardThemeTrait.self] }
}

extension UIColor {
    private static func themed(_ role: @escaping @Sendable (ThemeColors) -> UIColor) -> UIColor {
        UIColor { traits in
            role(traits.keyboardTheme.colors(dark: traits.userInterfaceStyle == .dark)).resolvedColor(with: traits)
        }
    }

    static let themeBackground = themed { $0.background ?? .clear }
    static let key = themed { $0.key }
    static let pressedKey = themed { $0.pressedKey }
    static let popup = themed { $0.popup }
    static let menuHighlight = themed { $0.menuHighlight }
    static let themeText = themed { $0.text }
    static let aiText = themed { $0.aiText }
    static let themeSecondaryText = themed { $0.secondaryText }
    static let themeHint = themed { $0.hint }
    static let barText = themed { $0.barText }
    static let barTextHighlighted = themed { $0.barTextHighlighted }
    static let barHighlight = themed { $0.barHighlight }
    static let themeSeparator = themed { $0.separator }
    static let themeAccent = themed { $0.accent }
    static let themeAccentText = themed { $0.accentText }
    static let themeMark = themed { $0.mark }
}
