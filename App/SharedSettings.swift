import Foundation

/// 앱과 키보드가 App Group으로 나눠 쓰는 값.
enum SharedSettings {
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: "group.com.anpigon.aikeyboard") ?? .standard

    static let autoConvertKey = "autoConvert"
    static let hapticsKey = "haptics"
    static let exceptionsKey = "exceptions"

    static var autoConvert: Bool { defaults.object(forKey: autoConvertKey) as? Bool ?? true }
    static var haptics: Bool { defaults.object(forKey: hapticsKey) as? Bool ?? true }

    static var exceptions: [String] {
        get { defaults.stringArray(forKey: exceptionsKey) ?? [] }
        set { defaults.set(newValue, forKey: exceptionsKey) }
    }
}
