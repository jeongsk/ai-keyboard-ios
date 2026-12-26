/// 이모지를 한국어나 영어 낱말로 찾는다. 표를 읽는 데 시간이 들어 배경에서 만든다.
public struct EmojiSearch: Sendable {
    private struct Entry: Sendable {
        let emoji: String
        let names: [String]
        let words: [String]
    }
    private let entries: [Entry]
    /// CLDR에 없지만 흔히 찾는 말.
    private static let extra: [String: [Substring]] = [
        "🇰🇷": ["한국", "태극기"], "😂": ["ㅋㅋ", "ㅋㅋㅋ"], "😭": ["ㅠㅠ", "ㅜㅜ"], "👌": ["ㅇㅋ", "오키"], "🙏": ["부탁", "ㄱㅅ"],
        "💪": ["화이팅", "파이팅"],
    ]

    public init() {
        var keys = KeyCache()
        entries = EmojiWords.table.split(separator: "\n").map { line in
            let parts = line.split(separator: "|", omittingEmptySubsequences: false)
            let names = parts[1...2].filter { !$0.isEmpty }
            // "깃발: 대한민국"이나 "엉엉 우는 얼굴"은 뒤의 낱말로도 찾는다.
            let inner = names.flatMap { $0.split(whereSeparator: { " :,-".contains($0) }) }
            return Entry(emoji: String(parts[0]), names: names.map { keys.normalize($0) },
                         words: (parts.dropFirst(3) + inner + (Self.extra[String(parts[0])] ?? [])).map { keys.normalize($0) })
        }
    }

    /// 잘 맞는 것부터. 조합 중인 한글(생이 → 생일)도 찾게 두벌식 키로 견준다.
    /// 손으로 고른 추천(EmojiHint)이 있으면 맨 앞에 둔다(하트 → 💘가 아니라 ❤️).
    public func find(_ query: String, limit: Int = 40) -> [String] {
        let best = EmojiHint.emoji(for: query.filter { !$0.isWhitespace }).map { [$0] } ?? []
        var keys = KeyCache()
        // "빨간 하트"처럼 낱말이 여럿이면 모두 맞는 것을 찾는다.
        let parts = query.split(whereSeparator: \.isWhitespace).map { keys.normalize($0) }
        let query = keys.normalize(query)
        guard !query.isEmpty else { return [] }
        var ranked: [[String]] = Array(repeating: [], count: 5)
        for entry in entries {
            let rank: Int
            let exact = entry.words.contains(query), starts = entry.names.contains { $0.hasPrefix(query) }
            if entry.names.contains(query) { rank = 0 }
            else if exact, starts { rank = 1 }
            else if exact { rank = 2 }
            else if starts { rank = 3 }
            else if entry.words.contains(where: { $0.hasPrefix(query) }) { rank = 4 }
            else if parts.count > 1, parts.allSatisfy({ part in entry.words.contains { $0.hasPrefix(part) } }) { rank = 4 }
            else { continue }
            ranked[rank].append(entry.emoji)
        }
        return Array((best + ranked.joined().filter { !best.contains($0) }).prefix(limit))
    }

    /// 한글은 두벌식 키로, 그 밖은 소문자로. 한글 키가 영어 낱말과 섞이지 않게 앞에 표시를 붙인다. 띄어쓰기는 무시한다.
    private struct KeyCache {
        private var known: [Character: String] = [:]

        mutating func normalize(_ text: some StringProtocol) -> String {
            var result = ""
            var korean = false
            for character in text where !character.isWhitespace && character != ":" {
                if let keys = known[character] {
                    result += keys
                    korean = korean || character > "\u{3000}"
                } else if character > "\u{3000}", let keys = Dubeolsik.keys(for: String(character)) {
                    known[character] = keys
                    result += keys
                    korean = true
                } else {
                    let lower = character.lowercased()
                    known[character] = lower
                    result += lower
                }
            }
            return korean ? "\u{1}" + result : result
        }
    }
}
