import Foundation

/// 커서 앞의 글을 다음 단어 예측에 쓸 만큼만 나눈 것. 글은 저장하지 않는다.
struct NextContext {
    /// 앞 낱말과 그 앞 낱말. 숫자·기호만 있는 토큰이나 문장 경계를 넘지 않는다.
    private(set) var last: String?
    private(set) var before: String?
    /// 문장 첫 낱말을 칠 자리.
    private(set) var startsSentence = true
    /// 앞 낱말이 문장 첫 낱말이다.
    private(set) var lastStartsSentence = false
    /// 커서 앞 글(이전 문장 포함)에서 지금의 앞 낱말 다음에 왔던 말과 횟수.
    private(set) var followed: [String: Int] = [:]

    init(_ text: String) {
        var pairs: [(first: String, second: String)] = []  // 앞말은 비교용, 뒷말은 쓴 그대로
        for (n, line) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            if n > 0 { endSentence() }
            for token in line.split(whereSeparator: \.isWhitespace) {
                // InputSession.previousWord와 같게 글자만 남긴다.
                let shown = token.filter { $0.isLetter || $0 == "'" || $0 == "’" }
                let word = Self.key(shown)
                if word.isEmpty {
                    before = nil
                    last = nil
                    lastStartsSentence = false
                    startsSentence = false
                } else {
                    if let last { pairs.append((last, shown)) }
                    before = last
                    last = word
                    lastStartsSentence = startsSentence
                    startsSentence = false
                }
                if let end = token.last(where: { !"\"'”’)]".contains($0) }), ".?!…".contains(end) { endSentence() }
            }
        }
        guard let last else { return }
        for pair in pairs where pair.first == last { followed[pair.second, default: 0] += 1 }
    }

    private mutating func endSentence() {
        before = nil
        last = nil
        lastStartsSentence = false
        startsSentence = true
    }

    /// 대소문자와 아포스트로피 모양을 가리지 않는 비교용 글.
    static func key(_ word: String) -> String { word.lowercased().replacing("’", with: "'") }
}

extension Lexicon {
    /// 앞 문장까지 본 다음 낱말. `pairs`는 앞 낱말 다음에 사용자가 이어 쓴 말과 횟수.
    func nextWords(_ context: NextContext, pairs: [String: Int]) -> [String] {
        var scores: [Int: Double] = [:]
        func mix(_ key: NextTable.Key) {
            guard let (rest, words) = next.entries(key) else { return }
            for i in scores.keys { scores[i]! *= rest }
            for (i, p) in words { scores[i] = p }
        }
        guard let last = context.last else {
            // 한국어 문장 첫 낱말은 재어 보니 거의 맞지 않아(상위 3개 0.7~4.1%) 표에 없다.
            guard context.startsSentence else { return [] }
            mix(.opening)
            return top(scores, [:])
        }
        mix(.unigram)
        if isKorean, last.allSatisfy(Hangul.isSyllable) {
            mix(.suffix(last.suffix(1)))
            if last.count > 1 { mix(.suffix(last.suffix(2))) }
        }
        if let i = index(last) {
            mix(.word(i))
            if context.lastStartsSentence { mix(.pair(NextTable.start, i)) } else if let j = context.before.flatMap(index) { mix(.pair(j, i)) }
        }
        let (own, userShare) = isKorean ? Self.koreanShare(pairs) : Self.englishShare(pairs)
        // blend가 scores를 고친 뒤에 순위를 매겨야 한다.
        let others = blend([(context.followed.mapValues(Double.init), Self.contextShare), (own, userShare)], &scores)
        return top(scores, others)
    }

    /// 앞글에서 이어졌던 말의 몫. 아래 값들과 함께 tune 글로 골랐다.
    static let contextShare = 0.3

    /// 한 번 이어 쓴 말도 조금 본다. 횟수마다 0.8을 빼서 한 번짜리는 약하고, 한 번짜리가 많아도 자주 쓴 말의 몫은 줄지 않는다.
    private static func koreanShare(_ pairs: [String: Int]) -> (counts: [String: Double], share: Double) {
        let counts = pairs.mapValues { Double($0) - 0.8 }
        return (counts, counts.values.reduce(0, +) / (Double(pairs.values.reduce(0, +)) + 5))
    }

    /// 두 번 이상 이어 쓴 말만 본다. 영어에 한국어 방식을 쓰면 재어 본 세 글 중 두 글에서 덜 맞았다.
    private static func englishShare(_ pairs: [String: Int]) -> (counts: [String: Double], share: Double) {
        let counts = pairs.filter { $0.value >= 2 }.mapValues(Double.init)
        let used = counts.values.reduce(0, +)
        return (counts, used / max(used + 10 * Double(counts.count), 1))
    }

    private func index(_ word: String) -> Int? {
        if !isKorean { return words.index(of: Array(word.utf8)) }
        return Hangul.keys(word).flatMap { words.index(of: Array($0.utf8)) }
    }

    /// 표에 없는 말은 글 그대로 돌려준다.
    private func blend(_ sources: [(counts: [String: Double], share: Double)], _ scores: inout [Int: Double]) -> [String: Double] {
        var others: [String: (text: String, score: Double)] = [:]
        for (counts, share) in sources where !counts.isEmpty {
            let total = counts.values.reduce(0, +)
            for i in scores.keys { scores[i]! *= 1 - share }
            for word in others.keys { others[word]!.score *= 1 - share }
            for (word, count) in counts {
                let p = share * count / total
                let key = NextContext.key(word)
                if let i = index(key) { scores[i, default: 0] += p } else { others[key, default: (word, 0)].score += p }
            }
        }
        return Dictionary(others.values.map { ($0.text, $0.score) }, uniquingKeysWith: +)
    }

    private func top(_ scores: [Int: Double], _ others: [String: Double]) -> [String] {
        // 점수가 같을 때 순서가 흔들리지 않게 번호·글로 한 번 더 가린다.
        let known = scores.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(3)
            .map { (text: display($0.key), score: $0.value) }
        let unknown = others.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(3)
            .map { (text: $0.key, score: $0.value) }
        return (known + unknown).sorted { $0.score != $1.score ? $0.score > $1.score : $0.text < $1.text }.prefix(3).map(\.text)
    }

    /// 앞 낱말만 보고 자주 오는 말 셋(교정 순위에 쓴다).
    func following(_ previous: String) -> [String] {
        index(NextContext.key(previous)).flatMap { next.entries(.word($0)) }?.words.prefix(3).map { display($0.index) } ?? []
    }
}
