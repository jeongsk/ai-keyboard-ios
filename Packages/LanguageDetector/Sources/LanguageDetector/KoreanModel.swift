// Araso(MIT) KoreanModel.swift. 단어 목록과 음절 통계를 미리 만든 표에서 읽는다.
import Foundation

struct KoreanModel: Sendable {
    static let unknownSyllableLogP = -11.0
    static let unattestedSyllableLogP = -14.5
    static let strayJamoLogP = -13.0
    static let chatJamoLogP = -4.0

    private struct Flags: OptionSet {
        let rawValue: UInt8
        static let sentence = Flags(rawValue: 1)   // Tatoeba 문장에 나온 단어
        static let common = Flags(rawValue: 2)     // 자막 10회 이상
        static let rare = Flags(rawValue: 4)       // 자막 10회 미만
        static let frequent = Flags(rawValue: 8)   // 자막 50회 이상
        static let loanword = Flags(rawValue: 16)
        static let stem = Flags(rawValue: 32)      // 조사와 함께만 나온 명사
        static let oneSyllableNoun = Flags(rawValue: 64)
    }

    private let words: Table
    private let bigrams: Table
    private let syllables: Data

    init() throws {
        words = try Table("korean", valueSize: 1)
        bigrams = try Table("bigrams", valueSize: 1)
        syllables = try mapped("syllables")
    }

    private func flags(_ word: String) -> Flags { Flags(rawValue: words.value(utf16BE(word))?.0 ?? 0) }

    func isKnownWord(_ w: String) -> Bool { flags(w).contains(.sentence) }
    func isVocabularyWord(_ w: String) -> Bool { !flags(w).isDisjoint(with: [.sentence, .common, .loanword]) }
    func isRareVocabularyWord(_ w: String) -> Bool { flags(w).contains(.rare) }
    func isFrequentWord(_ w: String) -> Bool { flags(w).contains(.frequent) }
    func isKnownStem(_ w: String) -> Bool { flags(w).contains(.stem) }
    func isOneSyllableNoun(_ w: String) -> Bool { flags(w).contains(.oneSyllableNoun) }

    private func index(_ syllable: Character) -> Int? {
        guard let v = syllable.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(v) else { return nil }
        return Int(v - 0xAC00)
    }

    /// 음절 목록(tier)과 문장 통계 중 큰 로그확률. 둘 다 없으면 nil.
    private func tier(_ syllable: Character) -> Double? {
        guard let i = index(syllable) else { return nil }
        let p = syllables.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i * 8, as: Double.self) }
        return p.isNaN ? nil : p
    }

    private func syllableFlags(_ syllable: Character) -> UInt8 {
        guard let i = index(syllable) else { return 0 }
        return syllables[syllables.startIndex + 11172 * 8 + i]
    }

    /// 띄어쓰기 단위로 홀로 쓰인 횟수: 자막(FrequencyWords, 65535에서 자름).
    func spokenCount(_ syllable: Character) -> Int { alone(syllable, table: 0) }
    /// 같은 것, Tatoeba 문장. 표본이 작지만 자막의 감탄사(오 음)가 덜하다.
    func writtenCount(_ syllable: Character) -> Int { alone(syllable, table: 1) }

    private func alone(_ syllable: Character, table: Int) -> Int {
        guard let i = index(syllable) else { return 0 }
        let at = 11172 * 9 + table * 11172 * 2 + i * 2
        return Int(syllables.withUnsafeBytes { UInt16(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: UInt16.self)) })
    }

    func syllableLogProbability(_ s: Character) -> Double { tier(s) ?? Self.unknownSyllableLogP }
    func knowsSyllable(_ s: Character) -> Bool { tier(s) != nil || syllableFlags(s) & 1 != 0 }
    private func isRareSyllable(_ s: Character) -> Bool { syllableFlags(s) & 2 != 0 }

    private func bigram(_ a: Character, _ b: Character) -> UInt8? { bigrams.value(utf16BE(String([a, b])))?.0 }

    func hasAttestedBigram(_ hangul: String) -> Bool {
        let chars = Array(hangul)
        return chars.count > 1 && (1..<chars.count).contains { bigram(chars[$0 - 1], chars[$0]) != nil }
    }

    /// 용언 어미가 만드는 받침(ㄴ ㄹ ㄻ ㅁ ㅂ ㅆ) → 어간의 받침.
    private static let grammaticalFinals: [UInt32: UInt32] = [4: 0, 8: 0, 10: 8, 16: 0, 17: 0, 20: 0]
    private static let iotizedVowels: Set<UInt32> = [2, 6, 12, 17]

    private func hasAttestedOpenStem(_ syllable: Character) -> Bool {
        guard let value = syllable.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(value) else { return false }
        let offset = value - 0xAC00
        let final = offset % 28, jung = (offset / 28) % 21
        if final == 16, Self.iotizedVowels.contains(jung) { return false }
        guard let stem = Self.grammaticalFinals[final], let open = Unicode.Scalar(value - final + stem) else { return false }
        return knowsSyllable(Character(open)) || isRareSyllable(Character(open))
    }

    private func scoring(_ s: Character) -> Double {
        if let p = tier(s) { return p }
        if knowsSyllable(s) || hasAttestedOpenStem(s) { return Self.unknownSyllableLogP }
        return Self.unattestedSyllableLogP
    }

    /// 낱말 전체의 로그확률(키당으로 나누기 전).
    func logProbability(_ composed: Hangul, useBigrams: Bool) -> Double {
        let chat = composed.isChat
        let syllables = composed.syllables
        var total = 0.0
        for unit in composed.units {
            switch unit {
            case .syllable(let s):
                total += syllables.count >= 2 && tier(s) == nil && isRareSyllable(s) ? Self.unknownSyllableLogP : scoring(s)
            case .jamo:
                total += chat ? Self.chatJamoLogP : Self.strayJamoLogP
            }
        }
        // 문장에서 이어 나온 음절쌍이 있으면 가점, 모르는 낱말인데 하나도 없으면 감점.
        if useBigrams, composed.strayJamo.isEmpty, syllables.count >= 2 {
            let attested = (1..<syllables.count).count { bigram(syllables[$0 - 1], syllables[$0]) != nil }
            if attested > 0 {
                total += Double(attested) * 0.45
                if bigram("^", syllables[0]) == 1 { total += 0.2 }
                if bigram(syllables[syllables.count - 1], "$") == 1 { total += 0.2 }
            } else if !isVocabularyWord(composed.text), !isRareVocabularyWord(composed.text), !isKnownStem(composed.text) {
                total -= 1.5
            }
        }
        return total
    }
}
