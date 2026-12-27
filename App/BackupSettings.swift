import AIText
import Foundation
import KeyboardCore

/// 백업에 넣는 설정 하나. 여기에 없는 이름은 파일에 있어도 무시한다.
/// ‘저절로 담기’는 기기마다 iOS 허용이 필요해 넣지 않는다. API 키는 키체인에만 둔다.
struct BackupSetting: Sendable {
    let key: String
    let title: String
    let current: @Sendable () -> Backup.Value
    /// 화면에 보일 이름. 받을 수 없는 값이면 nil.
    let name: @Sendable (Backup.Value) -> String?

    /// 파일에 있고 지금과 다른 설정.
    struct Change: Identifiable {
        let key: String
        let title: String
        let from: String
        let to: String
        let value: Backup.Value
        var id: String { key }
    }

    static var values: [String: Backup.Value] {
        Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0.current()) })
    }

    static func changes(to values: [String: Backup.Value]) -> [Change] {
        all.compactMap { setting in
            let now = setting.current()
            guard let value = values[setting.key], value != now, let to = setting.name(value) else { return nil }
            return Change(key: setting.key, title: setting.title, from: setting.name(now) ?? "", to: to, value: value)
        }
    }

    static func apply(_ changes: [Change]) {
        for change in changes {
            switch change.value {
            case .bool(let value): SharedSettings.defaults.set(value, forKey: change.key)
            case .int(let value): SharedSettings.defaults.set(value, forKey: change.key)
            case .string(let value): SharedSettings.defaults.set(value, forKey: change.key)
            }
        }
    }

    static let all: [BackupSetting] = [
        flag(SharedSettings.autoConvertKey, "한/영 자동 변환") { SharedSettings.autoConvert },
        flag(SharedSettings.autoCorrectKey, "오타 자동 교정") { SharedSettings.autoCorrect },
        flag(SharedSettings.suggestionsKey, "추천 단어") { SharedSettings.suggestions },
        flag(SharedSettings.emojiHintsKey, "추천 줄에 이모지") { SharedSettings.emojiHints },
        flag(SharedSettings.spaceSwipeKey, "스페이스 밀어 한/영 전환") { SharedSettings.spaceSwipe },
        flag(SharedSettings.longPressKey, "길게 눌러 숫자·기호") { SharedSettings.longPress },
        flag(SharedSettings.longPressHintsKey, "키에 작게 표시") { SharedSettings.longPressHints },
        flag(SharedSettings.landscapeSplitKey, "가로 화면에서 자판 나누기") { SharedSettings.landscapeSplit },
        flag(SharedSettings.doubleTapKey, "두 번 눌러 쌍자음·ㅒ·ㅖ") { SharedSettings.doubleTap },
        BackupSetting(key: SharedSettings.doubleTapIntervalKey, title: "두 번 누르기 간격", current: { .int(SharedSettings.doubleTapInterval.rawValue) }) {
            if case .int(let raw) = $0 { DoubleTapInterval(rawValue: raw)?.title } else { nil }
        },
        flag(SharedSettings.slideTypingKey, "슬라이드 입력") { SharedSettings.slideTyping },
        flag(SharedSettings.hapticsKey, "키 진동") { SharedSettings.haptics },
        BackupSetting(key: SharedSettings.hapticStrengthKey, title: "진동 세기", current: { .int(SharedSettings.hapticStrength.rawValue) }) {
            if case .int(let raw) = $0 { HapticStrength(rawValue: raw)?.title } else { nil }
        },
        BackupSetting(key: SharedSettings.themeKey, title: "키보드 테마", current: { .string(SharedSettings.theme.rawValue) }) {
            if case .string(let raw) = $0 { KeyboardTheme(rawValue: raw)?.title } else { nil }
        },
        flag(SharedSettings.learningKey, "자주 쓰는 단어 기억하기") { SharedSettings.learning },
        flag(SharedSettings.clipsKey, "담아 둔 글") { SharedSettings.clips },
        flag(SharedSettings.aiEnabledKey, "AI 사용") { SharedSettings.aiEnabled },
        engine(SharedSettings.aiEngineRefineKey, "AI 다듬기") { SharedSettings.aiEngineRefine },
        engine(SharedSettings.aiEngineToneKey, "AI 말투") { SharedSettings.aiEngineTone },
        engine(SharedSettings.aiEngineTranslateKey, "AI 번역") { SharedSettings.aiEngineTranslate },
        engine(SharedSettings.aiEngineReplyKey, "AI 답장") { SharedSettings.aiEngineReply },
        BackupSetting(key: SharedSettings.aiModelKey, title: "OpenRouter 모델", current: { .string(SharedSettings.aiModel) }) {
            guard case .string(let model) = $0, (1...200).contains(model.count),
                  !model.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }
            return model
        },
    ]

    private static func flag(_ key: String, _ title: String, _ current: @escaping @Sendable () -> Bool) -> BackupSetting {
        BackupSetting(key: key, title: title, current: { .bool(current()) }) {
            if case .bool(let on) = $0 { on ? "켜짐" : "꺼짐" } else { nil }
        }
    }

    private static func engine(_ key: String, _ title: String, _ current: @escaping @Sendable () -> AIEngine) -> BackupSetting {
        BackupSetting(key: key, title: title, current: { .string(current().rawValue) }) {
            if case .string(let raw) = $0 { AIEngine(rawValue: raw)?.title } else { nil }
        }
    }
}
