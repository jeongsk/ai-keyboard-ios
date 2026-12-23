import Foundation
import KeyboardCore

/// 앱과 키보드가 App Group으로 나눠 쓰는 값.
enum SharedSettings {
    private static let group = "group.com.anpigon.aikeyboard"
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: group) ?? .standard

    static let autoConvertKey = "autoConvert"
    static let hapticsKey = "haptics"
    static let exceptionsKey = "exceptions"
    static let autoCorrectKey = "autoCorrect"
    static let suggestionsKey = "suggestions"
    static let learningKey = "learning"

    static var autoConvert: Bool { flag(autoConvertKey, default: true) }
    static var haptics: Bool { flag(hapticsKey, default: true) }
    static var autoCorrect: Bool { flag(autoCorrectKey, default: true) }
    static var suggestions: Bool { flag(suggestionsKey, default: true) }
    /// 자주 쓰는 단어 기억하기. 기본 켜짐.
    static var learning: Bool { flag(learningKey, default: true) }

    private static func flag(_ key: String, default value: Bool) -> Bool {
        defaults.object(forKey: key) as? Bool ?? value
    }

    static var exceptions: [String] {
        get { defaults.stringArray(forKey: exceptionsKey) ?? [] }
        set { defaults.set(newValue, forKey: exceptionsKey) }
    }

    static var userStore: UserStore {
        let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            ?? URL.documentsDirectory
        return UserStore(directory: directory) { learning }
    }
}
