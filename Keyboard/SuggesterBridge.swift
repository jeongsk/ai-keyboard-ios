import Suggester

/// Suggester의 `InputLayout`이 KeyboardCore의 것과 이름이 같아 여기서만 import한다.
final class SuggestionEngine: Sendable {
    private let suggester: Suggester

    init() throws { suggester = try Suggester() }

    func koreanWeight(prefix: String) -> Double { suggester.koreanWeight(prefix: prefix) }

    func suggest(text: String, keys: String, korean: Bool, previousWord: String?, context: String,
                 words: [String], shortcuts: [String: String], learned: [String: Int], followers: [String: Int])
        -> (autoReplacement: String?, candidates: [String]) {
        let result = suggester.suggestions(text: text, keys: keys, layout: korean ? .korean : .english,
                                           previousWord: previousWord, context: context,
                                           user: UserWords(words: words, shortcuts: shortcuts, learned: learned, followers: followers))
        return (result.autoReplacement, result.candidates)
    }
}

extension SuggestionEngine {
    /// AI 다듬기가 모델 앞뒤에 거는 낱말 맞춤법. 사전 없이 도는 규칙이다.
    static let spelling: @Sendable (String) -> String? = { Spelling.korean($0) }
}
