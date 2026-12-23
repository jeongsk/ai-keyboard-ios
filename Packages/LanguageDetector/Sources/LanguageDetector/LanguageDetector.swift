/// 친 낱말이 다른 자판으로 쳐야 했던 것인지 판별한다. 사용자가 고른 자판을 강한 근거로 보고,
/// 애매하면 바꾸지 않는다.
public final class LanguageDetector: Sendable {
    public enum Layout: Sendable { case korean, english }
    public enum Language: Sendable { case korean, english }

    /// 문턱값.
    enum Threshold {
        /// 영문 자판에서 바꾸는 최소 키 수.
        static let englishLayoutMinKeys = 2
        /// 영문 자판에서 결과가 한 음절일 때, 그 음절이 자막에서 홀로 쓰인 최소 횟수(FrequencyWords ko_full).
        /// 상위 200개 음절(흔한 영어·약어 제외)은 1~100에서 194개, 200에서 171개, 500에서 109개가 바뀐다.
        /// 1·20·50·100은 같은 194개라, 201위 아래 흔한 말까지 바꾸려고 낮은 20을 쓴다. 100보다 en_all35·en_rare
        /// 오변환이 하나씩, 코드 낱말(48개 중)이 하나 늘지만 감수한다(지우기 한 번으로 되돌림).
        static let aloneCount = 20
        /// 앞 단어가 한국어일 때. 1·10·50·100 모두 상위 200개 전부가 바뀌어, 드문 말까지 닿게 10.
        static let aloneCountAfterKorean = 10
        /// 두 키가 SCOWL 약어이기도 할 때 Tatoeba 문장에서 홀로 쓰인 최소 횟수.
        /// sk 나(105) rm 그(592)는 바꾸고 dh 오(3, 자막에는 많은 감탄사)는 그대로 둔다.
        static let acronymOverrideCount = 14
        /// 영문 자판에서 한국어·혼합 결정의 최소 확신도(점수 차 약 0.3/키).
        static let koreanConfidence = 0.65
        /// 한글 자판에서 온전한 한글을 영어로 바꿀 때의 최소 확신도.
        static let englishConfidence = 0.65
        /// 한글 자판에서 깨진 한글을 영어로 바꾸는 최소 키 수(ㄱㅅ ㅇㅋ ㄴㄴ 보호).
        static let koreanLayoutMinKeys = 3
        /// 영문 자판에서 이 수준 이하의 흔한 영어 낱말(did god)은 앞 낱말이 한국어여도 그대로 둔다.
        static let keptEnglishLevel = EnglishModel.commonLevel
        /// 한글 자판에서 자음만 이 키 수 이하(ㅎㄷㄷ ㅇㅁㅇ)면 앞 단어가 영어일 때만 바꾼다.
        static let consonantOnlyKeys = 3
        /// 이보다 긴 입력은 낱말로 보지 않는다(분리 탐색이 길이의 제곱).
        static let maxKeys = 40
    }

    let engine: Engine

    /// 데이터는 Bundle.module 에서 mmap
    public init() throws {
        engine = Engine(english: try EnglishModel(), korean: try KoreanModel())
    }

    /// keys: 두벌식 자리의 QWERTY 글자(대문자는 shift). 예: "dkssud"
    /// typedOn: 사용자가 보고 친 자판. previous: 바로 앞 단어의 언어.
    /// 바꿔야 할 때만 바뀐 글을 돌려주고, 그대로 두려면 nil.
    public func conversion(keys: String, typedOn: Layout, previous: Language?) -> String? {
        // 숫자·기호가 섞인 낱말은 그대로 둔다.
        guard !keys.isEmpty, keys.utf8.count <= Threshold.maxKeys,
              keys.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }) else { return nil }
        switch typedOn {
        case .english: return toKorean(keys, previous: previous)
        case .korean: return toEnglish(keys, previous: previous)
        }
    }

    private func toKorean(_ keys: String, previous: Language?) -> String? {
        guard keys.count >= Threshold.englishLayoutMinKeys, !keys.allSatisfy(\.isUppercase) else { return nil }
        // 둘째 글자부터의 쌍자음·ㅒㅖ 대문자(wOrk 쟤가)는 일부러 친 두벌식이라 영어 낱말로 치지 않는다.
        let shiftedJamo = keys.dropFirst().contains { $0.isUppercase && Dubeolsik.isKoreanShiftKey($0) }
        let level = shiftedJamo ? nil : engine.english.level(keys)
        if let level, level <= Threshold.keptEnglishLevel { return nil }
        let listedAcronym = !shiftedJamo && engine.english.isListedAcronym(keys.uppercased())
        let composed = Hangul(keys: keys)
        if let composed, composed.strayJamo.isEmpty, composed.syllables.count == 1 {
            return toSingleSyllable(keys, composed, previous: previous, listedAcronym: listedAcronym)
        }
        // SCOWL 약어 목록에 있는 글자는 소문자로 쳐도 그대로 둔다.
        if listedAcronym { return nil }
        let decision = engine.decide(keys, afterKorean: previous == .korean, afterEnglish: previous == .english)
        guard decision.language != .english, decision.confidence >= Threshold.koreanConfidence else { return nil }
        // 낱자가 남는 한글(zzz → ㅋㅋㅋ)은 영문 자판에서 일부러 친 것과 가릴 수 없다.
        if decision.language == .korean, composed?.strayJamo.isEmpty != true { return nil }
        // 드문 사전 낱말(barbarianisms)을 영어 + 조사(barbariani는)로 쪼개지 않는다.
        if decision.language == .mixed, level != nil { return nil }
        return decision.output
    }

    /// 한 음절은 홀로 쓰인 빈도를 본다. 두 키(sk 나, rm 그)는 글자 점수로 가릴 수 없어 빈도만 보고,
    /// 세 키부터는 판별 결과도 한국어여야 한다.
    private func toSingleSyllable(_ keys: String, _ composed: Hangul, previous: Language?, listedAcronym: Bool) -> String? {
        let syllable = composed.syllables[0]
        let threshold = previous == .korean ? Threshold.aloneCountAfterKorean : Threshold.aloneCount
        guard engine.korean.spokenCount(syllable) >= threshold, !Dubeolsik.hasEnglishOnlyCapital(keys) else { return nil }
        // 약어 목록에는 SK RM처럼 두 글자가 많아, 문장에서도 아주 흔한 음절은 약어보다 앞선다.
        if listedAcronym, keys.count > 2 || engine.korean.writtenCount(syllable) < Threshold.acronymOverrideCount { return nil }
        if keys.count == 2 { return composed.text }
        let decision = engine.decide(keys, afterKorean: previous == .korean, afterEnglish: previous == .english)
        return decision.language == .korean && decision.confidence >= Threshold.koreanConfidence ? decision.output : nil
    }

    /// 두벌식으로 읽은 결과가 한국어로 볼 수 없고, 친 키가 아는 영어 낱말일 때만 키를 돌려준다.
    private func toEnglish(_ keys: String, previous: Language?) -> String? {
        guard keys.count >= 2, let composed = Hangul(keys: keys), !composed.isChat,
              let level = engine.english.level(keys), level <= EnglishModel.knownLevel else { return nil }
        let stray = composed.strayJamo
        if composed.syllables.isEmpty, stray.allSatisfy(Jamo.isConsonant),
           keys.count <= Threshold.consonantOnlyKeys, previous != .english { return nil }
        if !stray.isEmpty {
            if keys.count >= Threshold.koreanLayoutMinKeys { return keys }
            // 두 키는 흔한 낱말이고 ㅜㅠㅡ가 아닌 낱모음이 남을 때만(ㅑㄴ is, ㅐㄹ of).
            let brokenVowel = stray.contains { Jamo.isVowel($0) && !"ㅜㅠㅡ".contains($0) }
            return brokenVowel && level <= EnglishModel.commonLevel ? keys : nil
        }
        guard keys.count >= Threshold.koreanLayoutMinKeys,
              !engine.isKoreanWordOrWordWithParticle(composed.text, allowOneSyllableNoun: true),
              !engine.readsAsKorean(composed) else { return nil }
        let decision = engine.decide(keys, afterKorean: previous == .korean, afterEnglish: previous == .english)
        return decision.language == .english && decision.confidence >= Threshold.englishConfidence ? keys : nil
    }
}
