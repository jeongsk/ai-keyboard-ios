// Araso(MIT) Jamo.swift, HangulComposer.swift, MixedWord.swift에서 두벌식 부분만 옮겼다.

enum Jamo {
    static let choseong: [Character] = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    static let jungseong: [Character] = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ")
    static let jongseong: [Character?] = [nil] + Array("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ").map { $0 }
    static let choIndex = Dictionary(uniqueKeysWithValues: choseong.enumerated().map { ($1, $0) })
    static let jungIndex = Dictionary(uniqueKeysWithValues: jungseong.enumerated().map { ($1, $0) })
    static let jongIndex = Dictionary(uniqueKeysWithValues: jongseong.enumerated().compactMap { i, j in j.map { ($0, i) } })
    static let vowelCombos: [String: Character] = ["ㅗㅏ": "ㅘ", "ㅗㅐ": "ㅙ", "ㅗㅣ": "ㅚ", "ㅜㅓ": "ㅝ", "ㅜㅔ": "ㅞ", "ㅜㅣ": "ㅟ", "ㅡㅣ": "ㅢ"]
    static let finalCombos: [String: Character] = [
        "ㄱㅅ": "ㄳ", "ㄴㅈ": "ㄵ", "ㄴㅎ": "ㄶ",
        "ㄹㄱ": "ㄺ", "ㄹㅁ": "ㄻ", "ㄹㅂ": "ㄼ", "ㄹㅅ": "ㄽ", "ㄹㅌ": "ㄾ", "ㄹㅍ": "ㄿ", "ㄹㅎ": "ㅀ",
        "ㅂㅅ": "ㅄ",
    ]
    static let finalSplits = Dictionary(uniqueKeysWithValues: finalCombos.map { pair, combined in
        (combined, (pair.first!, pair.last!))
    })

    static func isConsonant(_ j: Character) -> Bool { choIndex[j] != nil || jongIndex[j] != nil }
    static func isVowel(_ j: Character) -> Bool { jungIndex[j] != nil }
}

enum Dubeolsik {
    private static let lower: [Character: Character] = [
        "q": "ㅂ", "w": "ㅈ", "e": "ㄷ", "r": "ㄱ", "t": "ㅅ", "y": "ㅛ", "u": "ㅕ", "i": "ㅑ", "o": "ㅐ", "p": "ㅔ",
        "a": "ㅁ", "s": "ㄴ", "d": "ㅇ", "f": "ㄹ", "g": "ㅎ", "h": "ㅗ", "j": "ㅓ", "k": "ㅏ", "l": "ㅣ",
        "z": "ㅋ", "x": "ㅌ", "c": "ㅊ", "v": "ㅍ", "b": "ㅠ", "n": "ㅜ", "m": "ㅡ",
    ]
    private static let shifted: [Character: Character] = ["Q": "ㅃ", "W": "ㅉ", "E": "ㄸ", "R": "ㄲ", "T": "ㅆ", "O": "ㅒ", "P": "ㅖ"]

    static func isKoreanShiftKey(_ key: Character) -> Bool { shifted[key] != nil }

    static func jamo(for key: Character) -> Character? {
        if let j = shifted[key] { return j }
        guard key.isASCII, let lowered = key.lowercased().first else { return nil }
        return lower[lowered]
    }

    static func startsSyllable(_ key: Character) -> Bool { jamo(for: key).map(Jamo.isConsonant) ?? false }

    /// 쌍자음·ㅒㅖ가 없는 키의 대문자가 영어로만 설명되는가(늦게 뗀 Shift, 누른 채 친 Shift는 제외).
    static func hasEnglishOnlyCapital(_ keys: String) -> Bool { unshiftedCapitals(keys).contains(.english) }

    /// 누른 채 친 Shift로만 설명되는 대문자가 있는가(RNARkwl 꿈까지).
    static func hasHeldOverCapital(_ keys: String) -> Bool {
        let kinds = unshiftedCapitals(keys)
        return kinds.contains(.held) && !kinds.contains(.english)
    }

    static func capitalRunsStartOnShiftKeys(_ keys: String) -> Bool {
        let chars = Array(keys)
        return capitalRuns(chars).allSatisfy { isKoreanShiftKey(chars[$0.lowerBound]) }
    }

    private enum UnshiftedCapital { case lingering, held, english }

    private static func unshiftedCapitals(_ keys: String) -> [UnshiftedCapital] {
        let chars = Array(keys)
        let hasLowercase = chars.contains(where: \.isLowercase)
        return chars.indices.filter { chars[$0].isUppercase && shifted[chars[$0]] == nil }.map { i in
            if hasLowercase, i >= 1, lingers(after: chars[i - 1], twoBack: i >= 2 ? chars[i - 2] : nil, on: chars[i]) {
                return .lingering
            }
            return heldOver(i, in: chars, keys: keys) ? .held : .english
        }
    }

    private static func heldOver(_ i: Int, in chars: [Character], keys: String) -> Bool {
        guard let run = capitalRuns(chars).first(where: { $0.contains(i) }), isKoreanShiftKey(chars[run.lowerBound]),
              run.upperBound < chars.count, chars[run.upperBound].isLowercase else { return false }
        return Hangul(keys: keys).map { !$0.isBroken } == true
    }

    private static func capitalRuns(_ chars: [Character]) -> [Range<Int>] {
        var runs: [Range<Int>] = []
        var i = 0
        while i < chars.count {
            guard chars[i].isUppercase else { i += 1; continue }
            let start = i
            while i < chars.count, chars[i].isUppercase { i += 1 }
            runs.append(start..<i)
        }
        return runs
    }

    private static func lingers(after shiftKey: Character, twoBack: Character?, on key: Character) -> Bool {
        let before = twoBack.flatMap { $0.isLowercase ? jamo(for: $0) : nil }
        let isVowel = jamo(for: key).map(Jamo.isVowel) ?? false
        let isConsonant = jamo(for: key).map(Jamo.isConsonant) ?? false
        switch shifted[shiftKey] {
        case "ㅃ", "ㅉ", "ㄸ", "ㄲ", "ㅆ":
            return isVowel || (before.map(Jamo.isVowel) == true && isConsonant)
        case "ㅒ", "ㅖ":
            return before.map(Jamo.isConsonant) == true && isConsonant
        default:
            return false
        }
    }
}

/// 두벌식 키를 조합한 결과.
struct Hangul {
    enum Unit: Equatable {
        case syllable(Character)
        case jamo(Character)
    }

    let units: [Unit]
    var text: String { String(units.map { switch $0 { case .syllable(let c), .jamo(let c): c } }) }
    var syllables: [Character] { units.compactMap { if case .syllable(let c) = $0 { c } else { nil } } }
    var strayJamo: [Character] { units.compactMap { if case .jamo(let c) = $0 { c } else { nil } } }
    var endsWithPendingConsonant: Bool {
        if case .jamo(let c) = units.last { return Jamo.isConsonant(c) }
        return false
    }
    var isBroken: Bool { strayJamo.count > (endsWithPendingConsonant ? 1 : 0) }

    /// ㅋㅋ, ㅎㅎ, ㅠㅠ, ㅇㅇ, ㄱㅅ처럼 낱자만으로 쓰는 채팅 말.
    var isChat: Bool {
        guard units.count >= 2 else { return false }
        if units == [.jamo("ㄱ"), .jamo("ㅅ")] || units == [.jamo("ㅈ"), .jamo("ㅅ")] { return true }
        var jamos: Set<Character> = []
        for unit in units {
            guard case .jamo(let j) = unit, "ㅋㅎㅠㅜㄷㅇㄱㅅㅂㄴ".contains(j) else { return false }
            jamos.insert(j)
        }
        return jamos.count == 1 || jamos.isSubset(of: ["ㅋ", "ㅎ"]) || jamos.isSubset(of: ["ㅠ", "ㅜ"])
    }

    init?(keys: some StringProtocol) {
        var jamos: [Character] = []
        for key in keys {
            guard let j = Dubeolsik.jamo(for: key) else { return nil }
            jamos.append(j)
        }
        var units: [Unit] = []
        var cho: Character?, jung: Character?, jong: Character?
        func flush() {
            if let c = cho, let v = jung {
                let f = jong.flatMap { Jamo.jongIndex[$0] } ?? 0
                let value = 0xAC00 + (Jamo.choIndex[c]! * 21 + Jamo.jungIndex[v]!) * 28 + f
                units.append(.syllable(Character(Unicode.Scalar(value)!)))
            } else {
                if let c = cho { units.append(.jamo(c)) }
                if let v = jung { units.append(.jamo(v)) }
            }
            cho = nil; jung = nil; jong = nil
        }
        for j in jamos {
            if Jamo.isVowel(j) {
                if let v = jung {
                    if let final = jong {
                        if let (stay, move) = Jamo.finalSplits[final] {
                            jong = stay; flush(); cho = move
                        } else {
                            jong = nil; flush(); cho = final
                        }
                        jung = j
                    } else if let combined = Jamo.vowelCombos[String([v, j])] {
                        jung = combined
                    } else {
                        flush(); jung = j
                    }
                } else {
                    jung = j
                }
            } else if jung == nil || cho == nil {
                if cho != nil || jung != nil { flush() }
                cho = j
            } else if let final = jong {
                if let combined = Jamo.finalCombos[String([final, j])] { jong = combined } else { flush(); cho = j }
            } else if Jamo.jongIndex[j] != nil {
                jong = j
            } else {
                flush(); cho = j
            }
        }
        flush()
        self.units = units
    }
}

/// 낱말 뒤에 바로 붙는 조사·어미와 받침에 맞는 형태.
enum Particle {
    static let suffixes: Set<String> = Set("""
    에 에서 에게 에는 에서는 에도 에서도 의 을 를 은 는 이 가 도 로 으로 와 과 랑 이랑 하고 한테 까지 부터 만 보다
    처럼 이나 나 이야 야 이에요 예요 이다 입니다 인데 이라 이라고 라고 으로는 로는 으로도 로도 이고 이지 이랑은 면 이면
    했어 했다 했어요 했는데 했고 했지 했음 해서 해야 하는 하면 하고 하기 하게 하다 해 해요 합니다 할 한 함 하자 해줘 해봐
    됐어 됐다 된 되는 되면 돼 돼요 됩니다 같은 같아 적 적인 적으로 스럽게 같이 들 들이 들을 들은 에요 이요 를요 을요
    같은건 같은거 같은게 같은걸 같은데 같다 같네 같아서 같은지 같고 같아요 인가 인지 인데요 인건 인게 인거
    이라는 라는 이란 에선 으론 로서 으로서
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// 흔한 조사. 나머지 어미보다 점수가 높다.
    static let core: Set<String> = Set("에 에서 에게 을 를 은 는 이 가 도 로 으로 와 과 의 만 까지 부터 랑 이랑 한테 처럼 보다".split(separator: " ").map(String.init))
    /// 모르는 이름(Araso, Esc) 뒤에 올 때 감점하지 않는 조사.
    static let afterName = core.subtracting(["도", "나", "이"])
    static let afterNameInKorean = core.union(["나", "이나"])
    static let afterOneSyllableNoun = core.subtracting(["처럼", "보다", "까지", "부터", "한테"])

    private static let pairs: [(consonant: String, vowel: String)] = [
        ("을", "를"), ("은", "는"), ("이", "가"), ("과", "와"), ("이랑", "랑"), ("이랑은", "랑은"),
        ("으로", "로"), ("으로는", "로는"), ("으로도", "로도"), ("으론", "론"), ("으로서", "로서"),
        ("이나", "나"), ("이야", "야"), ("이라", "라"), ("이라고", "라고"), ("이라는", "라는"), ("이란", "란"),
        ("이에요", "예요"), ("이면", "면"),
    ]

    enum FinalSound { case vowel, consonant, rieul }

    /// 형태가 하나인 조사(에, 도)는 nil.
    static func agrees(_ particle: String, final: FinalSound) -> Bool? {
        for pair in pairs {
            if particle == pair.consonant { return final == .consonant || (final == .rieul && !pair.consonant.hasPrefix("으")) }
            if particle == pair.vowel { return final == .vowel || (final == .rieul && pair.consonant.hasPrefix("으")) }
        }
        return nil
    }

    static func finalSound(of syllable: Character) -> FinalSound? {
        guard syllable.unicodeScalars.count == 1, let v = syllable.unicodeScalars.first?.value,
              (0xAC00...0xD7A3).contains(v) else { return nil }
        switch (v - 0xAC00) % 28 {
        case 0: return .vowel
        case 8: return .rieul
        default: return .consonant
        }
    }

    static func finalSound(ofAcronym acronym: String) -> FinalSound {
        switch acronym.last?.uppercased() {
        case "L", "R": .rieul
        case "M", "N": .consonant
        default: .vowel
        }
    }
}
