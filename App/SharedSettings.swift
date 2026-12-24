import AIText
import Foundation
import KeyboardCore

/// AI 엔진 종류.
enum AIEngine: String, CaseIterable {
    case apple, openRouter

    var title: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .openRouter: "OpenRouter"
        }
    }
}

/// 앱과 키보드가 App Group으로 나눠 쓰는 값.
enum SharedSettings {
    private static let group = "group.com.anpigon.aikeyboard"
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: group) ?? .standard

    static let autoConvertKey = "autoConvert"
    static let hapticsKey = "haptics"
    static let exceptionsKey = "exceptions"
    static let autoCorrectKey = "autoCorrect"
    static let suggestionsKey = "suggestions"
    static let spaceSwipeKey = "spaceSwipe"
    static let learningKey = "learning"
    static let aiEnabledKey = "aiEnabled"
    static let aiEngineRefineKey = "aiEngineRefine"
    static let aiEngineToneKey = "aiEngineTone"
    static let aiEngineTranslateKey = "aiEngineTranslate"
    static let aiModelKey = "aiModel"
    #if DEBUG
    static let aiStubKey = "aiStub"
    #endif

    static var autoConvert: Bool { flag(autoConvertKey, default: true) }
    static var haptics: Bool { flag(hapticsKey, default: true) }
    static var autoCorrect: Bool { flag(autoCorrectKey, default: true) }
    static var suggestions: Bool { flag(suggestionsKey, default: true) }
    /// 스페이스를 옆으로 밀어 한/영 전환. 기본 켜짐.
    static var spaceSwipe: Bool { flag(spaceSwipeKey, default: true) }
    /// 자주 쓰는 단어 기억하기. 기본 켜짐.
    static var learning: Bool { flag(learningKey, default: true) }
    static var aiEnabled: Bool { flag(aiEnabledKey, default: true) }

    static var aiEngineRefine: AIEngine { engine(aiEngineRefineKey) }
    static var aiEngineTone: AIEngine { engine(aiEngineToneKey) }
    static var aiEngineTranslate: AIEngine { engine(aiEngineTranslateKey) }

    static var aiModel: String {
        get {
            let value = defaults.string(forKey: aiModelKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? OpenRouterClient.defaultModel : value
        }
        set { defaults.set(newValue, forKey: aiModelKey) }
    }

    static func aiEngine(for task: AITask) -> AIEngine {
        switch task {
        case .refine: aiEngineRefine
        case .tone: aiEngineTone
        case .translate: aiEngineTranslate
        }
    }

    #if DEBUG
    /// 시험용 AI 결과. nil이면 실제 엔진을 쓴다.
    static var aiStub: String? {
        get { defaults.string(forKey: aiStubKey) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: aiStubKey)
            } else {
                defaults.removeObject(forKey: aiStubKey)
            }
        }
    }
    #endif

    private static func flag(_ key: String, default value: Bool) -> Bool {
        defaults.object(forKey: key) as? Bool ?? value
    }

    private static func engine(_ key: String) -> AIEngine {
        guard let raw = defaults.string(forKey: key) else { return .apple }
        return AIEngine(rawValue: raw) ?? .apple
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
