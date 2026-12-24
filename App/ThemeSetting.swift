import Foundation

extension SharedSettings {
    static let themeKey = "theme"

    /// 키보드 색 테마. 읽지 못하거나 모르는 값이면 순정.
    static var theme: KeyboardTheme {
        defaults.string(forKey: themeKey).flatMap(KeyboardTheme.init) ?? .standard
    }

    #if DEBUG
    /// 시험용: "-reset"이면 순정으로 되돌리고, "-theme" 바로 뒤 이름의 테마를 고른다.
    static func applyThemeArguments(_ arguments: [String]) {
        if arguments.contains("-reset") { defaults.removeObject(forKey: themeKey) }
        if let index = arguments.firstIndex(of: "-theme"), index + 1 < arguments.count {
            defaults.set(arguments[index + 1], forKey: themeKey)
        }
    }
    #endif
}
