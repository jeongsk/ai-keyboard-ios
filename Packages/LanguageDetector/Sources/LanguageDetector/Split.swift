// Araso(MIT) ParticleSplitter.swift: 영어 낱말 + 한국어 조사(github에). 일본어와
// 영어 + 한국어 낱말 분리(hello월드)는 뺐다. 후자의 점수는 조사 분리의 경쟁 상대로만 쓴다.

extension Engine {
    private enum Weight {
        static let knownBase = -4.0, perLevel = 0.15
        static let acronym = -6.0, name = -7.0
        static let unknownWord = 3.0, unknownFront = 3.0
        static let coreParticle = -2.5, otherParticle = -4.5
        static let switchCost = 1.0, wordSwitchCost = 9.0
        static let agreement = 0.7
        static let koreanWordFloor = -1.4
        static let brokenKorean = 2.0
        static let margin = 0.3
    }
    /// Araso의 분리 확신도.
    private static let splitConfidence = 0.98

    func decide(_ keys: String, afterKorean: Bool, afterEnglish: Bool) -> Decision {
        if let mixed = particleSplit(keys, afterKorean: afterKorean) {
            return Decision(language: .mixed, confidence: Self.splitConfidence, output: mixed)
        }
        return decideWhole(keys, afterKorean: afterKorean, afterEnglish: afterEnglish)
    }

    private func particleSplit(_ keys: String, afterKorean: Bool) -> String? {
        let chars = Array(keys)
        let n = chars.count
        guard n >= 3, !english.isKnownWord(keys) else { return nil }
        var best: (text: String, score: Double)?
        var acronymFront = false
        let nameParticles = afterKorean ? Particle.afterNameInKorean : Particle.afterName
        for start in 2..<n {
            let tail = String(chars[start...])
            guard Dubeolsik.startsSyllable(chars[start]), let composed = Hangul(keys: tail), composed.strayJamo.isEmpty,
                  Particle.suffixes.contains(composed.text) else { continue }
            let particle = composed.text
            let front = String(chars[..<start])
            if isHeldShiftAcronym(front, tail: tail, particle: particle, keys: keys) { acronymFront = true }
            if particle == "야" {
                let vowelFront = Self.isAcronym(front)
                    ? Particle.finalSound(ofAcronym: front) == .vowel
                    : (english.isCommonWord(front) && front.last.map { "aeiouyw".contains($0.lowercased()) } == true)
                if !vowelFront { continue }
            }
            guard let w = frontReading(front, asName: nameParticles.contains(particle), forParticle: true)?.score else { continue }
            var p = Particle.core.contains(particle) ? Weight.coreParticle : Weight.otherParticle
            if w == Weight.acronym, Particle.agrees(particle, final: Particle.finalSound(ofAcronym: front)) == true {
                p += Weight.agreement
            }
            let score = (w + p - Weight.switchCost) / Double(n)
            if best.map({ score > $0.score }) ?? true { best = (front + particle, score) }
        }
        guard let best else { return nil }
        let whole = Hangul(keys: keys)
        let w = englishThenKoreanWordScore(chars)
        let k = acronymFront ? -.infinity : koreanScore(keys, composed: whole)
        let e = english.averageLogProbability(keys) - Weight.unknownWord / Double(n)
        guard best.score >= w, min(best.score - max(k, e), best.score - w + Weight.margin) >= Weight.margin else { return nil }
        return best.text
    }

    private func englishThenKoreanWordScore(_ chars: [Character]) -> Double {
        var best = -Double.infinity
        guard chars.count >= 4 else { return best }
        for start in 2..<(chars.count - 1) {
            let front = String(chars[..<start]), back = String(chars[start...])
            guard Dubeolsik.startsSyllable(chars[start]), let composed = Hangul(keys: back), composed.strayJamo.isEmpty,
                  composed.syllables.count >= 2, !Particle.suffixes.contains(composed.text),
                  isKoreanWordOrWordWithParticle(composed.text) || readsAsKorean(composed),
                  let (w, capitals) = frontReading(front) else { continue }
            let k = koreanScore(back, composed: composed) * Double(back.count)
            best = max(best, (w + k - (capitals ? Weight.switchCost : Weight.wordSwitchCost)) / Double(chars.count))
        }
        return best
    }

    private func isHeldShiftAcronym(_ front: String, tail: String, particle: String, keys: String) -> Bool {
        guard english.isListedAcronym(front), Dubeolsik.hasHeldOverCapital(keys),
              tail.allSatisfy({ !$0.isUppercase || Dubeolsik.isKoreanShiftKey($0) }) else { return false }
        return !(Hangul(keys: front).map(readsAsKorean) ?? false)
            || Particle.agrees(particle, final: Particle.finalSound(ofAcronym: front)) != false
    }

    /// 모든 음절이 사람들이 쓰는 음절인 온전한 한글.
    func readsAsKorean(_ composed: Hangul) -> Bool {
        composed.strayJamo.isEmpty
            && composed.syllables.allSatisfy { korean.syllableLogProbability($0) > KoreanModel.unknownSyllableLogP }
    }

    /// 앞부분을 영어로 읽은 점수와, 대문자로 쓴 약어·이름인지.
    private func frontReading(_ front: String, asName: Bool = false, forParticle: Bool = false) -> (score: Double, capitals: Bool)? {
        guard front.count >= 2 else { return nil }
        let composed = Hangul(keys: front)
        let held = Dubeolsik.capitalRunsStartOnShiftKeys(front) && (composed?.syllables.count ?? 0) >= 2
            && composed.map(readsAsKorean) == true
        let isKorean = (held || front.allSatisfy { !$0.isUppercase || Dubeolsik.isKoreanShiftKey($0) })
            && composed.map { $0.strayJamo.isEmpty } == true
        if !isKorean, Self.isAcronym(front) || english.isListedAcronym(front) { return (Weight.acronym, true) }
        if !isKorean, let level = nameLevel(front) { return (Weight.name - Weight.perLevel * Double(max(0, level - 10)), true) }
        if front.count == 2 {
            guard forParticle, !isKorean else { return nil }
            let spelling = english.averageLogProbability(front) * 2 - Weight.unknownWord
            let noVowel = !front.lowercased().contains { "aeiou".contains($0) }
            if front.allSatisfy(\.isLowercase), noVowel, english.isListedAcronym(front.uppercased()) { return (spelling, false) }
            if asName, noVowel, front.first!.isUppercase, front.dropFirst().allSatisfy(\.isLowercase) { return (spelling, false) }
            return nil
        }
        let spelling = english.averageLogProbability(front) * Double(front.count)
        if let level = english.level(front), level <= EnglishModel.knownLevel {
            return (max(spelling, Weight.knownBase - Weight.perLevel * Double(level)), false)
        }
        let name = asName && front.first!.isUppercase && front.dropFirst().allSatisfy(\.isLowercase)
        return (spelling - Weight.unknownWord - (name ? 0 : Weight.unknownFront), false)
    }

    /// GitHub, VSCode, macOS처럼 안에 대문자가 있는 이름의 마지막 부분 수준.
    private func nameLevel(_ front: String) -> Int? {
        let chars = Array(front)
        guard chars.dropFirst().contains(where: \.isUppercase), chars.contains(where: \.isLowercase),
              let last = chars.lastIndex(where: \.isUppercase) else { return nil }
        if last == chars.count - 1 {
            var start = last
            while start > 0, chars[start - 1].isUppercase { start -= 1 }
            return chars.count - start >= 2 ? 10 : nil
        }
        let part = String(chars[last...])
        guard part.count >= 3, english.isKnownWord(part) else { return nil }
        return english.level(part)
    }

    private static func isAcronym(_ s: String) -> Bool { (2...6).contains(s.count) && s.allSatisfy(\.isUppercase) }

    private func koreanScore(_ keys: String, composed: Hangul?) -> Double {
        guard !Dubeolsik.hasEnglishOnlyCapital(keys), let composed else { return -.infinity }
        let score = korean.logProbability(composed, useBigrams: false) / Double(keys.count)
        if composed.strayJamo.isEmpty, isKoreanWordOrWordWithParticle(composed.text, allowOneSyllableNoun: true) {
            return max(score, Weight.koreanWordFloor)
        }
        if !composed.strayJamo.isEmpty, !composed.syllables.isEmpty {
            return score - Weight.brokenKorean / Double(keys.count)
        }
        return score
    }

    /// 핸들, 소문은, 책과: 목록의 낱말이거나, 받침에 맞는 조사가 붙은 낱말.
    func isKoreanWordOrWordWithParticle(_ hangul: String, allowOneSyllableNoun: Bool = false) -> Bool {
        if korean.isVocabularyWord(hangul) || (allowOneSyllableNoun && korean.isOneSyllableNoun(hangul)) { return true }
        let chars = Array(hangul)
        return chars.count > 1 && (1..<chars.count).contains { cut in
            let stem = String(chars[..<cut]), particle = String(chars[cut...])
            let valid = (Particle.suffixes.contains(particle) && korean.isVocabularyWord(stem))
                || (allowOneSyllableNoun && stem.count == 1 && Particle.afterOneSyllableNoun.contains(particle)
                    && korean.isOneSyllableNoun(stem))
            return valid && Particle.finalSound(of: chars[cut - 1]).flatMap { Particle.agrees(particle, final: $0) } != false
        }
    }
}
