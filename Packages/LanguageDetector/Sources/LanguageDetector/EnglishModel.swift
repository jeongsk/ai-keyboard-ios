// Araso(MIT) EnglishModel.swift. 글자 n-gram과 단어 수준을 미리 만든 표에서 읽는다.
import Foundation

struct EnglishModel: Sendable {
    static let knownLevel = 50
    static let commonLevel = 20
    static let extraLevel = 35

    private let words: Table
    private let acronyms: Table
    private let ngrams: Data

    // ngrams.bin 안의 Float32 배열 시작 위치(개수 단위).
    private static let triAt = 0
    private static let triContextAt = triAt + 27 * 27 * 27
    private static let fourAt = triContextAt + 27 * 27
    private static let fourContextAt = fourAt + 27 * 27 * 27 * 27

    init() throws {
        words = try Table("english", valueSize: 2)
        acronyms = try Table("acronyms", valueSize: 0)
        ngrams = try mapped("ngrams")
    }

    /// 글자당 평균 로그확률(3-gram, 소문자 5자 이상은 4-gram 보정). 실제 영어 단어는 대략 -1.8 ~ -2.4.
    func averageLogProbability(_ token: some StringProtocol) -> Double {
        let n = 27
        var a = 0, b = 0, c = 0, letters = 0
        var hasUpper = false
        var total3 = 0.0, total4 = 0.0
        ngrams.withUnsafeBytes { raw in
            func count(_ i: Int) -> Float { raw.loadUnaligned(fromByteOffset: i * 4, as: Float.self) }
            func step(_ d: Int) {
                let bc = b * n + c
                let p3 = (count(Self.triAt + bc * n + d) + 0.5) / (count(Self.triContextAt + bc) + 0.5 * Float(n))
                total3 += log(Double(p3))
                let abc = a * n * n + bc
                let p4 = (count(Self.fourAt + abc * n + d) + 0.5) / (count(Self.fourContextAt + abc) + 0.5 * Float(n))
                total4 += log(Double(p4))
                (a, b, c) = (b, c, d)
            }
            for scalar in token.unicodeScalars {
                let v = Int(scalar.value)
                if v >= 97 && v <= 122 { letters += 1; step(v - 96) }
                else if v >= 65 && v <= 90 { hasUpper = true; letters += 1; step(v - 64) }
            }
            if letters > 1 { step(0) }
        }
        guard letters > 1 else { return -10 }
        let avg3 = total3 / Double(letters + 1)
        guard letters >= 5, !hasUpper else { return avg3 }
        return avg3 + max(-0.25, min(0.25, 0.35 * (total4 / Double(letters + 1) - avg3)))
    }

    /// SCOWL 수준(10이 가장 흔함). 목록 단어의 규칙 활용형도 센다. 단어가 아니면 nil.
    func level(_ token: some StringProtocol) -> Int? {
        let w = token.lowercased()
        if let level = words.value(Array(w.utf8))?.0, level > 0 { return Int(level) }
        var matched = false
        func consider(_ stem: String) {
            if let l = words.value(Array(stem.utf8))?.1, l > 0, l < Self.knownLevel { matched = true }
        }
        for suffix in ["es", "ed", "ing", "er", "ers", "est"] where w.count > suffix.count + 2 && w.hasSuffix(suffix) {
            let stem = String(w.dropLast(suffix.count))
            consider(stem)
            consider(stem + "e")
            if let last = stem.last, stem.dropLast().last == last { consider(String(stem.dropLast())) }
        }
        for suffix in ["s", "ly"] where w.count > suffix.count + 2 && w.hasSuffix(suffix) {
            consider(String(w.dropLast(suffix.count)))
        }
        for suffix in ["ies", "ied", "ier", "iest", "iers"] where w.count > suffix.count + 1 && w.hasSuffix(suffix) {
            consider(String(w.dropLast(suffix.count)) + "y")
        }
        return matched ? Self.knownLevel : nil
    }

    func isKnownWord(_ token: some StringProtocol) -> Bool { level(token).map { $0 <= Self.knownLevel } ?? false }
    func isCommonWord(_ token: some StringProtocol) -> Bool { level(token).map { $0 <= Self.commonLevel } ?? false }
    /// SCOWL 약어 목록(대문자 그대로).
    func isListedAcronym(_ token: String) -> Bool { acronyms.value(Array(token.utf8)) != nil }
}
