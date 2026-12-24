import Foundation

/// 자판 위의 한 점. 단위는 무엇이든 되지만 경로와 키 가운데가 같아야 한다.
public struct SlidePoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    func distance(to other: SlidePoint) -> Double { hypot(x - other.x, y - other.y) }
}

/// 경로 비용의 무게. 거리는 키 간격을 1로 본다. 조정용 문장(tools의 tune)과 합성 경로로 골랐다.
public struct SlideWeights: Sendable {
    /// 키 가운데에서 벗어난 거리²
    public var key: Double
    /// 두 키를 잇는 선에서 벗어난 거리²(길이 1마다)
    public var line: Double
    /// 낱말 로그확률
    public var word = 1.0
    /// 키가 많은 낱말이 불리해지지 않게 키마다 더하는 값
    public var perKey: Double

    /// 한국어는 낱말마다 키가 많고 경로가 길어 선을 더 믿는다.
    public init(layout: InputLayout) {
        (key, line, perKey) = layout == .korean ? (2.5, 4, 2) : (3, 2.5, 1)
    }
}

/// 손가락이 지나간 경로에서 낱말을 찾는다(SwiftKey Flow 같은 입력). 화면 코드와 떨어진 순수 계산이다.
/// 낱말의 키를 차례로 지나도록 경로에 맞춰 보고(동적 계획법), 벗어난 만큼과 낱말 빈도로 점수를 매긴다.
/// 두벌식 쌍자음과 ㅒㅖ는 shift 없이 같은 자리를 지나는 것으로 본다.
public final class SlideDecoder: Sendable {
    private let lexicon: Lexicon
    private let weights: SlideWeights
    /// 같은 키를 합친 낱말 경로(0~25)를 이어 붙인 것. 첫 키별로 표 순서를 지킨다.
    private let codes: [UInt8]
    /// 첫 키마다 (표의 위치, codes의 시작). 길이는 다음 시작과의 차이다.
    private let buckets: [[Entry]]

    private struct Entry {
        let index: UInt32
        let start: UInt32
        let count: UInt8
    }

    /// 이보다 먼 키에서 시작하거나 끝나는 낱말은 보지 않는다(키 간격의 배수).
    private static let reach = 1.6
    /// 경로를 다시 찍는 간격.
    private static let step = 0.25
    /// 가장 좋은 것보다 이만큼 나쁘면 버린다.
    private static let margin = 12.0
    /// 표에서 가장 흔한 낱말의 로그확률보다 큰 값.
    private static let bestLogP = -3.0

    public init(layout: InputLayout, weights: SlideWeights? = nil) throws {
        lexicon = try Lexicon(layout == .korean ? "ko" : "en", isKorean: layout == .korean)
        self.weights = weights ?? SlideWeights(layout: layout)
        var codes: [UInt8] = []
        var buckets = [[Entry]](repeating: [], count: 26)
        for i in 0..<lexicon.words.count {
            let path = Self.path(lexicon.words.key(i))
            guard path.count >= 2, path.count < 256 else { continue }
            buckets[Int(path[0])].append(Entry(index: UInt32(i), start: UInt32(codes.count), count: UInt8(path.count)))
            codes += path
        }
        self.codes = codes
        self.buckets = buckets
    }

    /// 표에 있는 낱말인지(측정용). 한국어는 두벌식 QWERTY 키, 영어는 낱말.
    public func contains(keys: String) -> Bool {
        lexicon.words.index(of: Array((lexicon.isKorean ? keys : keys.lowercased()).utf8)) != nil
    }

    /// 낱말의 키를 자리 번호로. 이어진 같은 키는 하나로 합치고 아포스트로피는 건너뛴다.
    static func path(_ key: some Sequence<UInt8>) -> [UInt8] {
        var result: [UInt8] = []
        for byte in key {
            let lower = byte | 0x20
            guard (0x61...0x7A).contains(lower), result.last != lower - 0x61 else { continue }
            result.append(lower - 0x61)
        }
        return result
    }

    /// 그럴듯한 순서대로 최대 `limit`개. `centers`는 QWERTY 소문자 26개 키의 가운데, `pitch`는 옆 키와의 간격.
    public func candidates(path: [SlidePoint], centers: [Character: SlidePoint], pitch: Double,
                           previousWord: String? = nil, user: UserWords = UserWords(), limit: Int = 4) -> [String] {
        let keys = (UInt8(0)..<26).compactMap { centers[Character(Unicode.Scalar($0 + 0x61))] }
        guard keys.count == 26, pitch > 0, limit > 0,
              let trace = Trace(path, keys: keys, pitch: pitch, step: Self.step, weights: weights) else { return [] }

        var found: [(index: Int, score: Double)] = []
        var best = -Double.infinity
        let near = (0..<26).filter { trace.startDistance[$0] <= Self.reach }
        for first in near {
            var rows = Rows(trace: trace)
            var dead: Int?          // 앞부분이 이 길이까지 같으면 볼 필요가 없다.
            var last: ArraySlice<UInt8> = []
            for entry in buckets[first] {
                let start = Int(entry.start), count = Int(entry.count)
                let word = codes[start..<(start + count)]
                var shared = 0
                let most = min(count, last.count)
                while shared < most, codes[start + shared] == last[last.startIndex + shared] { shared += 1 }
                if let length = dead {
                    if shared >= length { continue }
                    dead = nil
                }
                guard trace.endDistance[Int(word.last!)] <= Self.reach else { continue }
                rows.keep(min(shared, rows.count))
                last = word
                let floor = best - Self.margin
                while rows.count < count {
                    rows.push(word[start + rows.count])
                    // 남은 키가 모두 정확해도 넘지 못하면 그만둔다.
                    if rows.lowest - Double(rows.count) * weights.perKey > -floor + weights.word * Self.bestLogP + Double(Self.slack) * weights.perKey {
                        dead = rows.count
                        break
                    }
                }
                guard dead == nil else { continue }
                let score = -rows.final + Double(count) * weights.perKey
                    + weights.word * Lexicon.logP(lexicon.words.score(Int(entry.index)))
                if score > best { best = score }
                if score >= best - Self.margin { found.append((Int(entry.index), score)) }
            }
        }

        var scores: [String: Double] = [:]
        for (index, score) in found where score >= best - Self.margin {
            let word = lexicon.display(index)
            scores[word] = max(scores[word] ?? -.infinity, score)
        }
        addUserWords(&scores, user: user, trace: trace, near: Set(near.map(UInt8.init)))
        for word in following(previousWord) { if let score = scores[word] { scores[word] = score + 2 * weights.word } }
        return scores.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit).map(\.key)
    }

    /// 앞부분에서 버릴 때, 뒤에 더 붙을 키가 되돌릴 수 있는 점수를 이 개수만큼 봐준다.
    private static let slack = 6

    private func following(_ previous: String?) -> [String] {
        guard var word = previous?.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)), !word.isEmpty else { return [] }
        if !lexicon.isKorean { word = word.lowercased().replacing("’", with: "'") }
        return lexicon.following(word)
    }

    /// 직접 넣은 단어와 자주 쓴 단어. 표에 없어도 찾는다.
    private func addUserWords(_ scores: inout [String: Double], user: UserWords, trace: Trace, near: Set<UInt8>) {
        func add(_ word: String, minimum: Double, bonus: Double) {
            guard let keys = lexicon.isKorean ? Hangul.keys(word) : word.lowercased(),
                  keys.utf8.allSatisfy({ ($0 | 0x20 >= 0x61 && $0 | 0x20 <= 0x7A) || $0 == 0x27 }) else { return }
            let path = Self.path(keys.utf8)
            guard path.count >= 2, near.contains(path[0]), trace.endDistance[Int(path.last!)] <= Self.reach else { return }
            let known = lexicon.words.index(of: Array(keys.utf8)).map { Lexicon.logP(lexicon.words.score($0)) }
            var rows = Rows(trace: trace)
            for code in path { rows.push(code) }
            let score = -rows.final + Double(path.count) * weights.perKey + weights.word * (max(known ?? -.infinity, minimum) + bonus)
            scores[word] = max(scores[word] ?? -.infinity, score)
        }
        for (word, count) in user.learned where count > 0 { add(word, minimum: -14, bonus: 2 * log(Double(1 + count))) }
        for word in user.words { add(word, minimum: -8, bonus: 0) }
    }
}

/// 일정한 간격으로 다시 찍은 경로와, 점마다 키까지의 비용.
private final class Trace {
    let points: [SlidePoint]
    let keys: [SlidePoint]
    let startDistance: [Double]
    let endDistance: [Double]
    /// [키][점]
    let keyCost: [[Double]]
    /// [앞 키 * 26 + 뒤 키][점]. 쓰는 것만 만든다.
    private var lineCosts = [[Double]?](repeating: nil, count: 26 * 26)
    private let lineWeight: Double

    init?(_ raw: [SlidePoint], keys rawKeys: [SlidePoint], pitch: Double, step: Double, weights: SlideWeights) {
        let path = raw.map { SlidePoint(x: $0.x / pitch, y: $0.y / pitch) }
        let keys = rawKeys.map { SlidePoint(x: $0.x / pitch, y: $0.y / pitch) }
        guard let first = path.first, let last = path.last else { return nil }
        var points = [first]
        var left = step
        var from = first
        for point in path.dropFirst() {
            var length = from.distance(to: point)
            while length >= left, length > 0 {
                let t = left / length
                from = SlidePoint(x: from.x + (point.x - from.x) * t, y: from.y + (point.y - from.y) * t)
                points.append(from)
                length = from.distance(to: point)
                left = step
            }
            left -= length
            from = point
        }
        points.append(last)
        // 화면을 하염없이 문지른 것은 낱말이 아니다.
        guard points.count <= 600 else { return nil }
        self.points = points
        self.keys = keys
        startDistance = keys.map { $0.distance(to: first) }
        endDistance = keys.map { $0.distance(to: last) }
        keyCost = keys.map { key in points.map { weights.key * pow($0.distance(to: key), 2) } }
        lineWeight = weights.line * step
    }

    func lineCost(_ a: UInt8, _ b: UInt8) -> [Double] {
        let slot = Int(a) * 26 + Int(b)
        if let done = lineCosts[slot] { return done }
        let from = keys[Int(a)], to = keys[Int(b)]
        let dx = to.x - from.x, dy = to.y - from.y
        let square = dx * dx + dy * dy
        let made = points.map { p -> Double in
            let t = min(1, max(0, ((p.x - from.x) * dx + (p.y - from.y) * dy) / square))
            let ex = p.x - from.x - t * dx, ey = p.y - from.y - t * dy
            return lineWeight * (ex * ex + ey * ey)
        }
        lineCosts[slot] = made
        return made
    }
}

/// 앞부분이 같은 낱말끼리 계산을 나눠 쓴다. 줄 i의 t번째 값은 i번째 키를 t번째 점에서 지날 때까지의 최소 비용.
private struct Rows {
    private let trace: Trace
    private var rows: [[Double]] = []
    private var lows: [Double] = []
    private var word: [UInt8] = []
    private(set) var count = 0

    init(trace: Trace) { self.trace = trace }

    var lowest: Double { count == 0 ? 0 : lows[count - 1] }
    var final: Double { count == 0 ? .infinity : rows[count - 1][trace.points.count - 1] }

    mutating func keep(_ length: Int) { count = length }

    mutating func push(_ code: UInt8) {
        let size = trace.points.count
        if rows.count == count {
            rows.append([Double](repeating: .infinity, count: size))
            lows.append(.infinity)
            word.append(code)
        }
        word[count] = code
        let cost = trace.keyCost[Int(code)]
        if count == 0 {
            for t in 0..<size { rows[0][t] = .infinity }
            rows[0][0] = cost[0]
            lows[0] = cost[0]
        } else {
            let line = trace.lineCost(word[count - 1], code)
            var running = Double.infinity, low = Double.infinity
            rows.withUnsafeMutableBufferPointer { rows in
                let (previous, current) = (count - 1, count)
                rows[previous].withUnsafeBufferPointer { before in
                    rows[current].withUnsafeMutableBufferPointer { now in
                        for t in 0..<size {
                            running = min(running + line[t], before[t])
                            let value = running + cost[t]
                            now[t] = value
                            if value < low { low = value }
                        }
                    }
                }
            }
            lows[count] = low
        }
        count += 1
    }
}
