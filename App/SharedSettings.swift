import AIText
import Foundation
import KeyboardCore
import UIKit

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

/// 키 진동 세기.
enum HapticStrength: Int, CaseIterable {
    case weak, medium, strong

    var title: String {
        switch self {
        case .weak: "약하게"
        case .medium: "보통"
        case .strong: "강하게"
        }
    }

    var style: UIImpactFeedbackGenerator.FeedbackStyle {
        switch self {
        case .weak: .light
        case .medium: .medium
        case .strong: .heavy
        }
    }
}

extension DoubleTapInterval {
    var title: String {
        switch self {
        case .short: "짧게"
        case .medium: "보통"
        case .long: "길게"
        }
    }
}

/// 앱과 키보드가 App Group으로 나눠 쓰는 값.
enum SharedSettings {
    private static let group = "group.com.anpigon.aikeyboard"
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: group) ?? .standard

    static let autoConvertKey = "autoConvert"
    static let hapticsKey = "haptics"
    static let hapticStrengthKey = "hapticStrength"
    static let exceptionsKey = "exceptions"
    static let autoCorrectKey = "autoCorrect"
    static let suggestionsKey = "suggestions"
    static let emojiHintsKey = "emojiHints"
    static let spaceSwipeKey = "spaceSwipe"
    static let slideTypingKey = "slideTyping"
    static let doubleTapKey = "doubleTap"
    static let doubleTapIntervalKey = "doubleTapInterval"
    static let longPressKey = "longPress"
    static let longPressHintsKey = "longPressHints"
    static let landscapeSplitKey = "landscapeSplit"
    static let learningKey = "learning"
    static let clipsKey = "clips"
    static let autoClipsKey = "autoClips"
    static let autoClipsStoppedKey = "autoClipsStopped"
    static let fullAccessSeenKey = "fullAccessSeen"
    static let aiEnabledKey = "aiEnabled"
    static let aiEngineRefineKey = "aiEngineRefine"
    static let aiEngineToneKey = "aiEngineTone"
    static let aiEngineTranslateKey = "aiEngineTranslate"
    static let aiEngineReplyKey = "aiEngineReply"
    static let aiModelKey = "aiModel"
    #if DEBUG
    static let aiStubKey = "aiStub"
    #endif

    static var autoConvert: Bool { flag(autoConvertKey, default: true) }
    static var haptics: Bool { flag(hapticsKey, default: true) }
    static var hapticStrength: HapticStrength {
        (defaults.object(forKey: hapticStrengthKey) as? Int).flatMap(HapticStrength.init) ?? .medium
    }
    static var autoCorrect: Bool { flag(autoCorrectKey, default: true) }
    static var suggestions: Bool { flag(suggestionsKey, default: true) }
    /// 추천 줄 끝 칸에 어울리는 이모지 보이기. 추천 단어를 끄면 함께 꺼진다. 기본 켜짐.
    static var emojiHints: Bool { flag(emojiHintsKey, default: true) }
    /// 스페이스를 옆으로 밀어 한/영 전환. 기본 켜짐.
    static var spaceSwipe: Bool { flag(spaceSwipeKey, default: true) }
    /// 글자 위를 미끄러져 단어 넣기. 실제 손가락으로 잰 정확도가 없어 기본 꺼짐.
    /// 예사소리 키를 빠르게 두 번 눌러 쌍자음, ㅐ·ㅔ로 ㅒ·ㅖ 치기. 기본 꺼짐.
    static var doubleTap: Bool { flag(doubleTapKey, default: false) }
    static var doubleTapInterval: DoubleTapInterval {
        (defaults.object(forKey: doubleTapIntervalKey) as? Int).flatMap(DoubleTapInterval.init) ?? .medium
    }
    /// 글자 키를 길게 눌러 숫자·기호 넣기. 기본 켜짐.
    static var longPress: Bool { flag(longPressKey, default: true) }
    /// 키 모서리에 그 숫자·기호를 작게 적기. 기본 켜짐. 길게 누르기를 끄면 이 값과 관계없이 보이지 않는다.
    static var longPressHints: Bool { flag(longPressHintsKey, default: true) }
    /// 가로 화면에서 자판을 좌우로 나눈다.
    static var landscapeSplit: Bool { flag(landscapeSplitKey, default: true) }
    static var slideTyping: Bool { flag(slideTypingKey, default: false) }
    /// 자주 쓰는 단어 기억하기. 기본 켜짐.
    static var learning: Bool { flag(learningKey, default: true) }
    /// 담아 둔 글. 복사한 글을 저장하므로 기본 꺼짐.
    static var clips: Bool { flag(clipsKey, default: false) }
    /// 키보드가 뜰 때 마지막으로 복사한 글을 저절로 담기. 기본 꺼짐.
    static var autoClips: Bool {
        get { clips && flag(autoClipsKey, default: false) }
        set { defaults.set(newValue, forKey: autoClipsKey) }
    }
    /// iOS가 읽기를 막아 키보드가 저절로 담기를 멈췄다. 다시 켜면 지운다.
    static var autoClipsStopped: Bool {
        get { flag(autoClipsStoppedKey, default: false) }
        set { defaults.set(newValue, forKey: autoClipsStoppedKey) }
    }
    /// 키보드가 전체 접근이 켜진 것을 마지막으로 본 때. 꺼져 있으면 키보드가 여기에 쓸 수 없다.
    static var fullAccessSeen: Date? {
        get { defaults.object(forKey: fullAccessSeenKey) as? Date }
        set { defaults.set(newValue, forKey: fullAccessSeenKey) }
    }
    static var aiEnabled: Bool { flag(aiEnabledKey, default: true) }

    static var aiEngineRefine: AIEngine { engine(aiEngineRefineKey) }
    static var aiEngineTone: AIEngine { engine(aiEngineToneKey) }
    static var aiEngineTranslate: AIEngine { engine(aiEngineTranslateKey) }
    /// Apple 모델은 받은 질문을 되풀이해 답장만 OpenRouter가 기본이다.
    static var aiEngineReply: AIEngine { engine(aiEngineReplyKey, default: .openRouter) }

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
        case .reply: aiEngineReply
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

    private static func engine(_ key: String, default value: AIEngine = .apple) -> AIEngine {
        guard let raw = defaults.string(forKey: key) else { return value }
        return AIEngine(rawValue: raw) ?? value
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

    /// 공유 폴더가 없으면 Documents로 대신하지 않고 읽지 못한 것으로 둔다.
    static var phraseStore: PhraseStore {
        PhraseStore(directory: FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group))
    }
}
