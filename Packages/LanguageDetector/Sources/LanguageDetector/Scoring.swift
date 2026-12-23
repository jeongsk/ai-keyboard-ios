// Araso(MIT) DecisionEngine.swift의 HeuristicEngine에서 영어·한국어 부분만 옮겼다.
import Foundation

struct Decision {
    enum Kind: String { case english, korean, mixed }
    let language: Kind
    /// 0.5는 반반, 1은 확실.
    let confidence: Double
    let output: String
}

struct Engine: Sendable {
    let english: EnglishModel
    let korean: KoreanModel

    private static let contextBias = 0.8
    private static let rareWordFloorPenalty = 0.3
    private static let switchBiasFactor = 0.25
    private static let koreanFloor = (long: -1.4, short: -2.0)

    /// `keys`는 ASCII 글자만. 낱말 전체를 영어 또는 한국어로 읽는다.
    func decideWhole(_ keys: String, afterKorean: Bool, afterEnglish: Bool) -> Decision {
        let asTyped = Decision(language: .english, confidence: 0.99, output: keys)
        if Dubeolsik.hasEnglishOnlyCapital(keys) { return asTyped }
        guard let composed = Hangul(keys: keys) else { return asTyped }
        if Dubeolsik.hasHeldOverCapital(keys), composed.endsWithPendingConsonant { return asTyped }

        var e = english.averageLogProbability(keys)
        let level = english.level(keys)
        let known = level.map { $0 <= EnglishModel.knownLevel } == true
            && !keys.dropFirst().contains { $0.isUppercase && Dubeolsik.isKoreanShiftKey($0) }
        let rareEnglish = known && level! > EnglishModel.extraLevel
        if known {
            var floor: Double = keys.count >= 4 ? -1.4 : (keys.count == 3 ? -2.0 : -2.6)
            if keys.count == 2, level! <= 10 { floor = Self.koreanFloor.short + 0.1 }
            if rareEnglish { floor -= Self.rareWordFloorPenalty }
            e = max(e, floor)
        }

        var k = korean.logProbability(composed, useBigrams: true) / Double(keys.count)
        let text = composed.text
        let clean = composed.strayJamo.isEmpty
        let syllables = composed.syllables
        let shiftedSingleSyllable = !known && keys.count >= 3 && e < -2.8
            && keys.first.map { $0.isUppercase && Dubeolsik.isKoreanShiftKey($0) } == true
            && keys.dropFirst().allSatisfy(\.isLowercase)
            && clean && syllables.count == 1 && korean.knowsSyllable(syllables[0])
        var knownKorean = false
        if clean {
            if korean.isKnownWord(text) || shiftedSingleSyllable {
                knownKorean = true
            } else if syllables.count == 1, korean.isOneSyllableNoun(text), afterKorean || (!known && keys.count >= 3) {
                knownKorean = true
            } else {
                knownKorean = !known && (korean.isVocabularyWord(text) || korean.isKnownStem(text))
            }
        }
        let onlyRareKorean = !knownKorean && !known && clean && korean.isRareVocabularyWord(text)
        var vocabAgainstRareEnglish = false
        if !knownKorean, clean {
            if korean.isVocabularyWord(text) {
                vocabAgainstRareEnglish = rareEnglish
                    || (afterKorean && known && level! >= EnglishModel.extraLevel && korean.isFrequentWord(text))
            } else {
                vocabAgainstRareEnglish = afterKorean && rareEnglish && syllables.count >= 2 && korean.hasAttestedBigram(text)
            }
        }
        if knownKorean {
            let shortFloor = (!known && keys.count >= 3) ? -1.65 : Self.koreanFloor.short
            k = max(k, syllables.count >= 2 ? Self.koreanFloor.long : shortFloor)
        } else if onlyRareKorean {
            k = max(k, -2.2)
        } else if vocabAgainstRareEnglish {
            let base = syllables.count >= 2 ? Self.koreanFloor.long : Self.koreanFloor.short
            k = max(k, base - (rareEnglish ? Self.rareWordFloorPenalty + 0.1 : 0.1))
        }

        // 바로 앞 낱말의 언어 쪽으로 조금 기운다.
        if afterKorean || afterEnglish {
            var bias = Self.contextBias
            let knownEnglish = known && ((!knownKorean && !vocabAgainstRareEnglish) || !rareEnglish)
            let previousKnown = afterKorean ? knownKorean : knownEnglish
            let otherKnown = afterKorean ? knownEnglish : knownKorean
            if !previousKnown, otherKnown { bias *= Self.switchBiasFactor }
            if afterKorean { k += bias } else { e += bias }
        }

        let margin = abs(e - k)
        let confidence = 1 / (1 + exp(-margin * 2))
        return k > e
            ? Decision(language: .korean, confidence: confidence, output: text)
            : Decision(language: .english, confidence: confidence, output: keys)
    }
}
