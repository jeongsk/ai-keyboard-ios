import Foundation

public enum InputLayout: Sendable { case korean, english }

public struct UserWords: Sendable, Equatable {
    /// 직접 넣은 단어
    public var words: [String]
    /// 줄임말 → 풀어 쓴 글
    public var shortcuts: [String: String]
    /// 자주 쓴 단어와 횟수(기능이 꺼지면 빈 값)
    public var learned: [String: Int]
    /// 치는 자리의 앞 낱말 다음에 이어 쓴 말과 횟수
    public var followers: [String: Int]

    public init(words: [String] = [], shortcuts: [String: String] = [:], learned: [String: Int] = [:],
                followers: [String: Int] = [:]) {
        self.words = words
        self.shortcuts = shortcuts
        self.learned = learned
        self.followers = followers
    }
}

public struct Suggestions: Sendable, Equatable {
    /// 스페이스를 치면 바뀔 글. 확신이 높을 때만
    public var autoReplacement: String?
    /// 최대 3개, 친 글 자체는 제외, autoReplacement가 있으면 첫 번째
    public var candidates: [String]
}

/// 자동 교정 문턱. 조정용 문장(tools/split.py의 tune)으로 골랐다.
/// 조정 문장에서(바른 낱말 오교정 / 만든 오타 중 바르게 / 틀리게):
/// 한국어 4키·차 3: 0.059% / 48.9% / 0.35% (3키·차 0.5: 0.13 / 57.1 / 2.6, 6키·차 3: 0.04 / 35.5 / 0.2)
/// 영어 4키·차 3: 0.002% / 35.9% / 1.3% (3키·차 0.5: 0.004 / 50.0 / 4.1, 5키·차 3: 0.002 / 25.3 / 0.9)
enum Threshold {
    /// 이보다 짧게 친 낱말은 오타로 고치지 않는다(키 수).
    static let koreanMinKeys = 4
    static let englishMinKeys = 4
    /// 바꿔 넣을 낱말의 최소 로그확률.
    static let koreanFloor = -12.0
    static let englishFloor = -12.0
    /// 둘째 후보보다 앞서야 하는 점수 차(자연로그).
    static let koreanMargin = 3.0
    static let englishMargin = 3.0
    /// 한국어는 낱자가 남아 깨진 글만 오타로 고친다.
    static let koreanNeedsStrayJamo = false
    /// 이보다 긴 입력은 교정 후보를 찾지 않는다.
    static let maxKeys = 30
}

public final class Suggester: Sendable {
    private let korean: Lexicon
    private let english: Lexicon

    public init() throws {
        korean = try Lexicon("ko", isKorean: true)
        english = try Lexicon("en", isKorean: false)
    }

    /// 두벌식 키 `prefix`로 시작하는 한국어 낱말의 확률 합.
    public func koreanWeight(prefix: String) -> Double {
        let key = Array(prefix.utf8)
        var i = korean.words.lowerBound(key), sum = 0.0
        while i < korean.words.count, korean.words.hasPrefix(i, key) {
            sum += exp(Lexicon.logP(korean.words.score(i)))
            i += 1
        }
        return sum
    }

    /// text: 화면에 보이는 현재 단어(조합 중 낱자 포함), keys: 두벌식 자리 QWERTY 글자,
    /// context: 현재 단어 앞의 글(이전 문장 포함). 다음 단어 예측에만 쓴다.
    public func suggestions(text: String, keys: String, layout: InputLayout, previousWord: String?,
                            context: String, user: UserWords) -> Suggestions {
        let lexicon = layout == .korean ? korean : english
        if text.isEmpty { return result(nil, lexicon.nextWords(NextContext(context), pairs: user.followers), typed: text) }
        if let expanded = user.shortcuts[text] { return result(expanded, [], typed: text) }
        return layout == .korean
            ? koreanSuggestions(text, keys: keys, previous: previousWord, user: user)
            : englishSuggestions(text, previous: previousWord, user: user)
    }

    private func result(_ replacement: String?, _ candidates: [String], typed: String) -> Suggestions {
        var list: [String] = []
        for word in (replacement.map { [$0] } ?? []) + candidates where word != typed && !list.contains(word) {
            list.append(word)
            if list.count == 3 { break }
        }
        return Suggestions(autoReplacement: replacement == typed ? nil : replacement, candidates: list)
    }

    // MARK: 한국어

    private func koreanSuggestions(_ text: String, keys rawKeys: String, previous: String?, user: UserWords) -> Suggestions {
        let keys = Hangul.normalized(rawKeys.isEmpty ? Hangul.keys(text) ?? "" : rawKeys)
        // 숫자·기호가 섞인 것은 건드리지 않는다.
        guard !keys.isEmpty, keys.allSatisfy({ $0.isASCII && $0.isLetter }),
              text.allSatisfy({ Hangul.isSyllable($0) || ("ㄱ"..."ㅣ").contains($0) }) else {
            return result(nil, [], typed: text)
        }
        let key = Array(keys.utf8)
        // 마지막 글자 앞까지는 조합이 바뀌지 않으므로, 먼저 글로 거르고 키로 확인한다.
        let stable = text.dropLast()
        func completes(_ word: String) -> Bool {
            word.hasPrefix(stable) && Hangul.keys(word).map { $0.hasPrefix(keys) && $0 != keys } == true
        }
        var scored: [String: Double] = [:]
        for entry in korean.completions(key, limit: 8) { scored[korean.display(entry.index)] = entry.logP }
        boost(&scored, user: user, lexicon: korean, matching: completes) { Hangul.keys($0).map { Array(Hangul.normalized($0).utf8) } }

        let isOwn = user.words.contains(text) || (user.learned[text] ?? 0) >= 2
        // ㅋㅋ ㅠㅠ 같은 낱자 말과 2키 이하는 고치지 않는다.
        let jamoOnly = !text.contains(where: Hangul.isSyllable)
        if !isOwn, !jamoOnly, let fixed = Spelling.korean(text) {
            return result(fixed, ranked(scored), typed: text)
        }
        let grammar = Grammar { [korean] word in Hangul.keys(word).map { korean.words.index(of: Array($0.utf8)) != nil } ?? false }
        if !isOwn, !jamoOnly, !user.words.contains(where: completes), let fixed = grammar.futurePromise(text) {
            return result(fixed, ranked(scored), typed: text)
        }
        if !isOwn, let polite = Grammar.politeForm(text), let politeKeys = Hangul.keys(polite),
           isKnownKorean(polite, keys: Array(politeKeys.utf8)) {
            return result(nil, [polite] + ranked(scored), typed: text)
        }
        var replacement: String?
        var corrections: [String] = []
        var found: [String: Double] = [:]
        if !isOwn, !jamoOnly, keys.count > 2, keys.count <= Threshold.maxKeys, !isKnownKorean(text, keys: key),
           !grammar.isInflected(text) {
            for (i, score) in Correction.find(key, in: korean) { found[korean.display(i)] = score }
            preferFollowing(&found, previous, korean)
            corrections = ranked(found)
            let broken = !text.allSatisfy(Hangul.isSyllable)
            if keys.count >= Threshold.koreanMinKeys, broken || !Threshold.koreanNeedsStrayJamo, !user.words.contains(where: completes) {
                replacement = confident(found, floor: Threshold.koreanFloor, margin: Threshold.koreanMargin)
                    .flatMap { $0.allSatisfy(Hangul.isSyllable) ? $0 : nil }
            }
        }
        return result(replacement, merged(ranked(scored), corrections, scored, found), typed: text)
    }

    /// 사전에 있거나, 조사·어미를 떼면 있는 말.
    private func isKnownKorean(_ text: String, keys: [UInt8], depth: Int = 0) -> Bool {
        if korean.known.contains(keys) { return true }
        guard depth < 2, text.count >= 2, text.allSatisfy(Hangul.isSyllable) else { return false }
        var stem = Substring(text)
        for length in 1...min(4, text.count - 1) {
            stem = text.dropLast(length)
            guard Particles.all.contains(String(text.suffix(length))), let stemKeys = Hangul.keys(stem) else { continue }
            if isKnownKorean(String(stem), keys: Array(stemKeys.utf8), depth: depth + 1) { return true }
        }
        return false
    }

    // MARK: 영어

    private func englishSuggestions(_ text: String, previous: String?, user: UserWords) -> Suggestions {
        let typed = text.replacing("’", with: "'")
        let lower = typed.lowercased()
        guard lower.contains(where: \.isLetter), lower.allSatisfy({ ($0.isASCII && $0.isLetter) || $0 == "'" }) else {
            return result(nil, [], typed: text)
        }
        let letters = typed.filter(\.isLetter)
        let allCaps = letters.count >= 2 && letters.allSatisfy(\.isUppercase)
        let capitalized = typed.first?.isUppercase == true
        func cased(_ word: String) -> String {
            if allCaps { return word.uppercased() }
            return capitalized ? word.prefix(1).uppercased() + word.dropFirst() : word
        }
        let key = Array(lower.utf8)
        var scored: [String: Double] = [:]
        for entry in english.completions(key, limit: 8) { scored[english.display(entry.index)] = entry.logP }
        boost(&scored, user: user, lexicon: english, matching: { $0.lowercased().hasPrefix(lower) && $0.lowercased() != lower }) {
            Array($0.lowercased().utf8)
        }
        let completions = ranked(scored).map(cased)

        let isOwn = user.words.contains { $0.lowercased() == lower }
            || user.learned.contains { $0.value >= 2 && $0.key.lowercased() == lower }
        if isOwn || allCaps { return result(nil, completions, typed: text) }
        if typed == "i" { return result("I", completions, typed: text) }
        if let full = Spelling.contractions[lower] ?? (lower.hasPrefix("i'") ? lower : nil), lower.count > 2 || lower == "im" {
            let shown = full.hasPrefix("i'") ? "I" + full.dropFirst() : cased(full)
            return result(shown == text ? nil : shown, completions, typed: text)
        }
        if let right = Spelling.swaps[lower], !user.words.contains(where: { $0.lowercased().hasPrefix(lower) }) { return result(cased(right), completions, typed: text) }
        var replacement: String?
        var corrections: [String] = []
        var found: [String: Double] = [:]
        if key.count > 2, key.count <= Threshold.maxKeys, !english.known.contains(key) {
            for (i, score) in Correction.find(key, in: english) { found[english.display(i)] = score }
            preferFollowing(&found, previous, english)
            corrections = ranked(found).map(cased)
            // 대문자로 시작하는 모르는 말은 이름일 수 있어 고치지 않는다.
            if !capitalized, key.count >= Threshold.englishMinKeys, !user.words.contains(where: { $0.lowercased().hasPrefix(lower) }) {
                replacement = confident(found, floor: Threshold.englishFloor, margin: Threshold.englishMargin)
            }
        }
        return result(replacement, merged(completions, corrections, scored, found), typed: text)
    }

    // MARK: 순위

    private func ranked(_ scored: [String: Double]) -> [String] {
        scored.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    /// 앞부분이 맞는 말 둘, 고친 말, 남은 자리. 고친 말이 어느 완성보다 훨씬 흔하면(e³, 약 20배) 맨 앞에 둔다.
    private func merged(_ completions: [String], _ corrections: [String],
                        _ completionScores: [String: Double], _ correctionScores: [String: Double]) -> [String] {
        guard let first = corrections.first else { return completions }
        if let score = correctionScores.values.max(), score >= (completionScores.values.max() ?? -.infinity) + 3 {
            return [first] + completions.prefix(2) + corrections.dropFirst() + completions.dropFirst(2)
        }
        return Array(completions.prefix(2)) + corrections + completions.dropFirst(2)
    }

    private func confident(_ found: [String: Double], floor: Double, margin: Double) -> String? {
        let order = ranked(found)
        guard let first = order.first, found[first]! >= floor,
              order.count == 1 || found[first]! - found[order[1]]! >= margin else { return nil }
        return first
    }

    /// 앞 낱말 다음에 자주 오는 말을 올린다.
    private func preferFollowing(_ found: inout [String: Double], _ previous: String?, _ lexicon: Lexicon) {
        guard let word = previous?.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)), !word.isEmpty else { return }
        for word in lexicon.following(word) where found[word] != nil { found[word]! += 2 }
    }

    /// 직접 넣은 단어는 맨 위, 자주 쓴 단어는 횟수만큼 올린다.
    private func boost(_ scored: inout [String: Double], user: UserWords, lexicon: Lexicon,
                       matching: (String) -> Bool, key: (String) -> [UInt8]?) {
        for (word, count) in user.learned where count > 0 && matching(word) {
            let base = scored[word] ?? key(word).flatMap(lexicon.words.index(of:)).map { Lexicon.logP(lexicon.words.score($0)) } ?? -14
            scored[word] = max(base, -14) + 2 * log(Double(1 + count))
        }
        for word in user.words where matching(word) { scored[word] = 100 }
    }
}
