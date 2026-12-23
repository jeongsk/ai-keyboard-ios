// 두벌식 조합. Araso(MIT) Jamo.swift, HangulComposer.swift에서 옮겨 줄였다.

enum Hangul {
    private static let cho: [Character] = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    private static let jung: [Character] = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ")
    private static let jong: [Character] = Array(" ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ")
    private static let vowelPairs: [String: Character] = ["ㅗㅏ": "ㅘ", "ㅗㅐ": "ㅙ", "ㅗㅣ": "ㅚ", "ㅜㅓ": "ㅝ", "ㅜㅔ": "ㅞ", "ㅜㅣ": "ㅟ", "ㅡㅣ": "ㅢ"]
    private static let finalPairs: [String: Character] = [
        "ㄱㅅ": "ㄳ", "ㄴㅈ": "ㄵ", "ㄴㅎ": "ㄶ", "ㄹㄱ": "ㄺ", "ㄹㅁ": "ㄻ", "ㄹㅂ": "ㄼ", "ㄹㅅ": "ㄽ",
        "ㄹㅌ": "ㄾ", "ㄹㅍ": "ㄿ", "ㄹㅎ": "ㅀ", "ㅂㅅ": "ㅄ",
    ]
    private static let finalSplits = Dictionary(uniqueKeysWithValues: finalPairs.map { ($1, ($0.first!, $0.last!)) })
    private static let jamoForKey: [Character: Character] = [
        "q": "ㅂ", "w": "ㅈ", "e": "ㄷ", "r": "ㄱ", "t": "ㅅ", "y": "ㅛ", "u": "ㅕ", "i": "ㅑ", "o": "ㅐ", "p": "ㅔ",
        "a": "ㅁ", "s": "ㄴ", "d": "ㅇ", "f": "ㄹ", "g": "ㅎ", "h": "ㅗ", "j": "ㅓ", "k": "ㅏ", "l": "ㅣ",
        "z": "ㅋ", "x": "ㅌ", "c": "ㅊ", "v": "ㅍ", "b": "ㅠ", "n": "ㅜ", "m": "ㅡ",
        "Q": "ㅃ", "W": "ㅉ", "E": "ㄸ", "R": "ㄲ", "T": "ㅆ", "O": "ㅒ", "P": "ㅖ",
    ]
    private static let keyForJamo: [Character: String] = {
        var map: [Character: String] = [:]
        for (key, jamo) in jamoForKey { map[jamo] = String(key) }
        for (pair, combined) in vowelPairs.merging(finalPairs, uniquingKeysWith: { a, _ in a }) {
            map[combined] = pair.map { map[$0]! }.joined()
        }
        return map
    }()

    /// 쌍자음·ㅒㅖ 키만 대문자를 남긴다.
    static func normalized(_ keys: String) -> String {
        String(keys.map { "QWERTOP".contains($0) ? $0 : Character($0.lowercased()) })
    }

    /// 한글(낱자 포함)을 두벌식 키로. 한글이 아닌 글자가 있으면 nil.
    static func keys(_ text: some StringProtocol) -> String? {
        var result = ""
        for character in text {
            guard let scalar = character.unicodeScalars.first?.value else { return nil }
            if (0xAC00...0xD7A3).contains(scalar) {
                let v = Int(scalar) - 0xAC00
                result += keyForJamo[cho[v / 588]]! + keyForJamo[jung[v / 28 % 21]]!
                if v % 28 > 0 { result += keyForJamo[jong[v % 28]]! }
            } else {
                guard let keys = keyForJamo[character] else { return nil }
                result += keys
            }
        }
        return result
    }

    /// 두벌식 키를 조합한다. 모르는 키는 그대로 둔다.
    static func compose(_ keys: some StringProtocol) -> String {
        var text = ""
        var first: Character?, vowel: Character?, last: Character?
        func flush() {
            if let c = first, let v = vowel {
                let value = 0xAC00 + (cho.firstIndex(of: c)! * 21 + jung.firstIndex(of: v)!) * 28 + (last.map { jong.firstIndex(of: $0)! } ?? 0)
                text.append(Character(Unicode.Scalar(value)!))
            } else {
                if let c = first { text.append(c) }
                if let v = vowel { text.append(v) }
            }
            first = nil; vowel = nil; last = nil
        }
        for key in keys {
            guard let j = jamoForKey[key] else { flush(); text.append(key); continue }
            if jung.contains(j) {
                if let v = vowel {
                    if let final = last {
                        if let (stay, move) = finalSplits[final] { last = stay; flush(); first = move }
                        else { last = nil; flush(); first = final }
                        vowel = j
                    } else if let combined = vowelPairs[String([v, j])] {
                        vowel = combined
                    } else {
                        flush(); vowel = j
                    }
                } else {
                    vowel = j
                }
            } else if vowel == nil || first == nil {
                if first != nil || vowel != nil { flush() }
                first = j
            } else if let final = last {
                if let combined = finalPairs[String([final, j])] { last = combined } else { flush(); first = j }
            } else if jong.contains(j) {
                last = j
            } else {
                flush(); first = j
            }
        }
        flush()
        return text
    }

    static func isSyllable(_ c: Character) -> Bool { c.unicodeScalars.first.map { (0xAC00...0xD7A3).contains($0.value) } ?? false }
}
