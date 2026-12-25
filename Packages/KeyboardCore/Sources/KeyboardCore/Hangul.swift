/// 두벌식 조합. 낱자는 친 QWERTY 글자로 들고 있어서, 조합 결과와 친 키가 항상 함께 움직인다.
/// 대문자(shift)는 R E Q T W O P 만 의미가 있고 나머지는 소문자와 같다.
public enum Dubeolsik {
    static let consonants: [Character: Character] = [
        "r": "ㄱ", "R": "ㄲ", "s": "ㄴ", "e": "ㄷ", "E": "ㄸ", "f": "ㄹ", "a": "ㅁ",
        "q": "ㅂ", "Q": "ㅃ", "t": "ㅅ", "T": "ㅆ", "d": "ㅇ", "w": "ㅈ", "W": "ㅉ",
        "c": "ㅊ", "z": "ㅋ", "x": "ㅌ", "v": "ㅍ", "g": "ㅎ",
    ]
    static let vowels: [Character: Character] = [
        "k": "ㅏ", "o": "ㅐ", "i": "ㅑ", "O": "ㅒ", "j": "ㅓ", "p": "ㅔ", "u": "ㅕ",
        "P": "ㅖ", "h": "ㅗ", "y": "ㅛ", "n": "ㅜ", "b": "ㅠ", "m": "ㅡ", "l": "ㅣ",
    ]

    /// shift가 뜻이 없는 대문자는 소문자로 바꾼다. 두벌식 글자가 아니면 nil.
    public static func normalize(_ key: Character) -> Character? {
        if consonants[key] != nil || vowels[key] != nil { return key }
        guard let lower = key.lowercased().first,
              consonants[lower] != nil || vowels[lower] != nil else { return nil }
        return lower
    }

    /// 키 자리에 보이는 낱자.
    public static func jamo(for key: Character) -> Character? {
        normalize(key).flatMap { consonants[$0] ?? vowels[$0] }
    }
}

extension Dubeolsik {
    /// 한글 글을 두벌식으로 치는 QWERTY 글자. 한글이 아닌 글자가 있으면 nil.
    public static func keys(for text: String) -> String? {
        func key(_ jamo: Character) -> String? {
            if let found = consonants.first(where: { $0.value == jamo }) ?? vowels.first(where: { $0.value == jamo }) {
                return String(found.key)
            }
            guard let parts = Syllable.parts(of: jamo) else { return nil }
            return parts.compactMap(key).joined()
        }
        var result = ""
        for character in text {
            let scalar = character.unicodeScalars.first!.value
            var jamo = [character]
            if (0xAC00...0xD7A3).contains(scalar) {
                let index = Int(scalar - 0xAC00)
                jamo = [Syllable.choList[index / 588], Syllable.jungList[index % 588 / 28]]
                if index % 28 > 0 { jamo.append(Syllable.jongList[index % 28 - 1]) }
            }
            for one in jamo {
                guard let typed = key(one) else { return nil }
                result += typed
            }
        }
        return result.isEmpty ? nil : result
    }
}

/// 조합 중인 글자 하나.
struct Syllable {
    static let choList = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    static let jungList = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ")
    static let jongList = Array("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ")
    private static let compoundVowels: [String: Character] = [
        "ㅗㅏ": "ㅘ", "ㅗㅐ": "ㅙ", "ㅗㅣ": "ㅚ", "ㅜㅓ": "ㅝ", "ㅜㅔ": "ㅞ", "ㅜㅣ": "ㅟ", "ㅡㅣ": "ㅢ",
    ]
    private static let compoundFinals: [String: Character] = [
        "ㄱㅅ": "ㄳ", "ㄴㅈ": "ㄵ", "ㄴㅎ": "ㄶ", "ㄹㄱ": "ㄺ", "ㄹㅁ": "ㄻ", "ㄹㅂ": "ㄼ",
        "ㄹㅅ": "ㄽ", "ㄹㅌ": "ㄾ", "ㄹㅍ": "ㄿ", "ㄹㅎ": "ㅀ", "ㅂㅅ": "ㅄ",
    ]

    /// 겹모음·겹받침을 이루는 낱자 둘.
    static func parts(of jamo: Character) -> [Character]? {
        (compoundVowels.first { $0.value == jamo } ?? compoundFinals.first { $0.value == jamo })
            .map { Array($0.key) }
    }

    var cho: Character?
    var jung: [Character] = []
    var jong: [Character] = []

    /// 같은 키를 두 번 눌러 만든 쌍자음이나 ㅒ·ㅖ인지.
    private(set) var doubledInitial = false
    private(set) var doubledVowel = false
    private(set) var doubledFinal = false

    init(cho: Character? = nil, jung: [Character] = [], jong: [Character] = []) {
        (self.cho, self.jung, self.jong) = (cho, jung, jong)
    }

    var isEmpty: Bool { cho == nil && jung.isEmpty }
    /// 두 번 누른 쌍자음과 ㅒ·ㅖ를 누른 그대로 적은 키.
    var raw: String {
        func typed(_ key: Character, _ doubled: Bool) -> String {
            doubled ? String(repeating: key.lowercased(), count: 2) : String(key)
        }
        return (cho.map { typed($0, doubledInitial) } ?? "") + jung.map { typed($0, doubledVowel) }.joined() + jong.map { typed($0, doubledFinal) }.joined()
    }

    static func canDouble(_ key: Character) -> Bool { "qwert".contains(key) }

    /// 방금 친 `key`를 예사소리면 쌍자음으로, ㅐ·ㅔ면 ㅒ·ㅖ로 바꾼다. 바꿀 자리가 아니면 false.
    mutating func double(_ key: Character) -> Bool {
        let upper = Character(key.uppercased())
        if "op".contains(key) {
            guard jung == [key], jong.isEmpty else { return false }
            jung = [upper]
            doubledVowel = true
            return true
        }
        guard Self.canDouble(key), let tense = Dubeolsik.consonants[upper] else { return false }
        if jung.isEmpty, cho == key {
            cho = upper
            doubledInitial = true
            return true
        }
        guard jong == [key], Self.jongList.contains(tense) else { return false }
        jong = [upper]
        doubledFinal = true
        return true
    }

    /// 두 번 누른 받침을 한 번 누른 것으로 돌린 글자.
    var undoubled: Syllable {
        var result = self
        if doubledFinal {
            result.jong = jong.map { Character($0.lowercased()) }
            result.doubledFinal = false
        }
        return result
    }
    var keys: String { String((cho.map { [$0] } ?? []) + jung + jong) }

    var text: String {
        let lead = cho.flatMap { Dubeolsik.consonants[$0] }
        let vowel = Self.vowel(jung)
        guard let lead, let vowel else { return (lead ?? vowel).map { String($0) } ?? "" }
        let final = Self.final(jong).flatMap { Self.jongList.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        let index = (Self.choList.firstIndex(of: lead)! * 21 + Self.jungList.firstIndex(of: vowel)!) * 28 + final
        return String(Unicode.Scalar(UInt32(0xAC00 + index))!)
    }

    private static func vowel(_ keys: [Character]) -> Character? {
        let jamo = keys.compactMap { Dubeolsik.vowels[$0] }
        return jamo.count == 2 ? compoundVowels[String(jamo)] : jamo.first
    }

    private static func final(_ keys: [Character]) -> Character? {
        let jamo = keys.compactMap { Dubeolsik.consonants[$0] }
        return jamo.count == 2 ? compoundFinals[String(jamo)] : jamo.first
    }

    /// 정규화된 키 하나를 더한다. 글자가 넘어가면 완성된 앞 글자를 돌려준다.
    mutating func input(_ key: Character) -> Syllable? {
        if Dubeolsik.vowels[key] != nil {
            if let last = jong.last {
                // 받침 이동: 각 + ㅏ → 가가
                var finished = self
                finished.jong.removeLast()
                self = Syllable(cho: last, jung: [key])
                return finished
            }
            if jung.isEmpty || (jung.count == 1 && Self.vowel(jung + [key]) != nil) {
                jung.append(key)
                return nil
            }
            return advance(to: Syllable(jung: [key]))
        }
        if isEmpty {
            cho = key
            return nil
        }
        if cho != nil, !jung.isEmpty {
            let canBeFinal = jong.isEmpty
                ? Self.final([key]).map { Self.jongList.contains($0) } ?? false
                : jong.count == 1 && Self.final(jong + [key]) != nil
            if canBeFinal {
                jong.append(key)
                return nil
            }
        }
        return advance(to: Syllable(cho: key))
    }

    private mutating func advance(to next: Syllable) -> Syllable {
        let finished = self
        self = next
        return finished
    }

    /// 낱자 하나를 지운다.
    mutating func deleteLast() {
        if doubledFinal { self = undoubled }
        else if !jong.isEmpty { jong.removeLast() }
        else if doubledVowel {
            jung = jung.map { Character($0.lowercased()) }
            doubledVowel = false
        } else if !jung.isEmpty { jung.removeLast() }
        else if doubledInitial {
            cho = cho.map { Character($0.lowercased()) }
            doubledInitial = false
        } else { cho = nil }
    }
}
