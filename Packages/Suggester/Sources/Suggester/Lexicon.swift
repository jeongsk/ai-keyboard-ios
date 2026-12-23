import Foundation

/// 한 언어의 표. 낱말 키는 한국어면 두벌식 QWERTY, 영어면 소문자 낱말.
struct Lexicon: Sendable {
    let words: SortedTable
    let top: SortedTable
    let next: SortedTable
    let known: HashSet32
    let isKorean: Bool

    init(_ name: String, isKorean: Bool) throws {
        words = try SortedTable(name)
        top = try SortedTable(name + "_top")
        next = try SortedTable(name + "_next")
        known = try HashSet32(name + "_known")
        self.isKorean = isKorean
    }

    /// 표의 점수(u16)를 자연로그 확률로.
    static func logP(_ score: Int) -> Double { Double(score) / 2000 - 25 }

    func display(_ i: Int) -> String {
        let key = String(decoding: words.key(i), as: UTF8.self)
        if isKorean { return Hangul.compose(key) }
        let shown = words.value(i).dropFirst(2)
        return shown.isEmpty ? key : String(decoding: shown, as: UTF8.self)
    }

    /// `prefix`로 시작하는(같은 것은 빼고) 낱말 중 점수가 높은 것의 위치.
    func completions(_ prefix: [UInt8], limit: Int) -> [(index: Int, logP: Double)] {
        var best: [(index: Int, score: Int)] = []
        func offer(_ i: Int) {
            let score = words.score(i)
            if best.count == limit, score <= best[limit - 1].score { return }
            if words.key(i) == prefix { return }
            best.insert((i, score), at: best.firstIndex { $0.score < score } ?? best.count)
            if best.count > limit { best.removeLast() }
        }
        if prefix.count <= 2 {
            guard let t = top.index(of: prefix) else { return [] }
            let raw = top.value(t)
            for at in stride(from: 0, to: raw.count, by: 4) {
                offer(Int(raw[at]) | Int(raw[at + 1]) << 8 | Int(raw[at + 2]) << 16 | Int(raw[at + 3]) << 24)
            }
        } else {
            var i = words.lowerBound(prefix)
            while i < words.count, words.hasPrefix(i, prefix) {
                offer(i)
                i += 1
            }
        }
        return best.map { ($0.index, Self.logP($0.score)) }
    }

    func following(_ previous: String) -> [String] {
        guard previous.utf8.count < 64, let i = next.index(of: Array(previous.utf8)) else { return [] }
        return String(decoding: next.value(i), as: UTF8.self).split(separator: "\t").map(String.init)
    }
}
