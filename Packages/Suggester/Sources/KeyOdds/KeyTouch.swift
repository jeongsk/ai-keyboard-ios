import CoreGraphics

/// 누른 점으로 키를 고르는 순수 함수. 키보드 확장, 앱의 타자 연습, 시험, 채점이 같은 코드를 쓴다.
public enum KeyTouch {
    /// 손끝은 보려는 곳보다 아래에 닿아, 키를 고를 때 누른 점을 이만큼 올린다.
    public static let lift: CGFloat = 3
    /// 두 키를 가르는 선에서 이 안에 닿았을 때만 옆 키를 살핀다.
    static let border: CGFloat = 6
    /// 손끝이 흩어지는 정도(표준편차, pt).
    static let spreadX = 8.6, spreadY = 8.3
    /// 낱말 확률의 무게.
    static let weight = 0.5
    /// 옆 키의 점수가 이보다 크게 앞서야 바꾼다.
    static let margin = 1.0
    /// 두 키의 자리가 이보다 가까우면 이웃이다. 가로 간격 6pt, 줄 사이 11pt까지 든다.
    static let adjacent: CGFloat = 12
    private static let vowels: Set<Character> = ["y", "u", "i", "o", "p", "h", "j", "k", "l", "b", "n", "m"]

    public static func lifted(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: point.y - lift) }

    /// 점에서 사각형까지의 거리. 안이면 0이다.
    public static func distance(_ point: CGPoint, _ r: CGRect) -> CGFloat {
        hypot(max(r.minX - point.x, 0, point.x - r.maxX), max(r.minY - point.y, 0, point.y - r.maxY))
    }

    /// `point`(올린 점)를 받을 키의 순번. 빈틈은 가장 가까운 키가 받는다.
    public static func nearest(to point: CGPoint, in frames: [CGRect], split: Bool, midX: CGFloat) -> Int? {
        func closest(_ indices: some Sequence<Int>) -> Int? {
            indices.min { distance(point, frames[$0]) < distance(point, frames[$1]) }
        }
        guard split else { return closest(frames.indices) }
        // 나눈 자판은 줄을 먼저 고른다. 안쪽으로 튀어나온 아래윗줄 키가 가운데 빈 곳을 받지 않게 한다.
        func rowDistance(_ r: CGRect) -> CGFloat { max(r.minY - point.y, 0, point.y - r.maxY) }
        let near = frames.map(rowDistance).min() ?? 0
        guard let index = closest(frames.indices.filter { rowDistance(frames[$0]) == near }) else { return nil }
        let frame = frames[index]
        let inward = frame.midX < midX ? point.x - frame.maxX : frame.minX - point.x
        return inward > 8 ? nil : index
    }

    /// 새로 누른 글자 키 `key`를 낱말 확률로 다시 고른다.
    /// - Parameters:
    ///   - point: `lifted`로 올린 점.
    ///   - letters: 글자 키(a...z)의 자리.
    ///   - word: 커서 앞 지금 낱말에 들어간 키(소문자, 쌍자음·ㅒ·ㅖ도 키 하나). 낱말 첫머리면 "".
    public static func correct(_ key: Character, at point: CGPoint, letters: [Character: CGRect], word: String,
                               korean: Bool, odds: KeyOdds) -> Character {
        // 같은 키를 이어 치는 것(ㅋㅋㅋ, 두 번 눌러 쌍자음)은 그대로 둔다.
        guard word.last != key, !(korean && isBare(word)), let frame = letters[key] else { return key }
        func score(_ letter: Character, _ frame: CGRect) -> Double {
            let dx = Double(point.x - frame.midX), dy = Double(point.y - frame.midY)
            return -(dx * dx / (2 * spreadX * spreadX) + dy * dy / (2 * spreadY * spreadY))
                + weight * log(odds.probability(of: letter, after: word))
        }
        var best = key, bestScore = -Double.infinity
        for (letter, other) in letters where letter != key && isAdjacent(frame, other) {
            // 두 키 가운데를 잇는 선분의 수직이등분선까지 거리.
            let dx = other.midX - frame.midX, dy = other.midY - frame.midY
            let length = hypot(dx, dy)
            guard length / 2 - ((point.x - frame.midX) * dx + (point.y - frame.midY) * dy) / length <= border else { continue }
            let found = score(letter, other)
            if found > bestScore || (found == bestScore && letter < best) { (best, bestScore) = (letter, found) }
        }
        return best != key && bestScore - score(key, frame) > margin ? best : key
    }

    /// 낱자를 이어 치는 낱말(ㅋㅋ, ㅠㅠ, ㅇㅈ): 모음으로 시작하거나 첫 두 키가 모두 자음이다.
    private static func isBare(_ word: String) -> Bool {
        guard let first = word.first else { return false }
        if vowels.contains(first) { return true }
        guard let second = word.dropFirst().first else { return false }
        return !vowels.contains(second)
    }

    private static func isAdjacent(_ a: CGRect, _ b: CGRect) -> Bool {
        max(a.minX - b.maxX, b.minX - a.maxX) <= adjacent && max(a.minY - b.maxY, b.minY - a.maxY) <= adjacent
    }
}
