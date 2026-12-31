import CoreGraphics
import Foundation
import KeyboardCore

/// 한 문장에서 손가락이 누른 것들. 시각은 문장을 보여 준 때부터의 초다.
struct SentenceLog: Codable, Equatable, Sendable {
    var sentence: Int
    var touches: [TouchRecord]
}

/// 연습 한 번.
struct PracticeSession: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var date: Date
    /// 두 번 눌러 쌍자음을 켰을 때의 간격(초). 껐으면 nil.
    var doubleTapWindow: Double?
    /// 누른 점으로 키를 고른 방식의 번호(`TypingAnalysis.method`). 번호를 남기기 전 기록은 nil.
    var method: Int?
    var sentences: [SentenceLog] = []
}

enum TypingMistake: String, CaseIterable, Sendable {
    case neighbor, slip, omitted, swapped, extra, symbol, shift, other

    var title: String {
        switch self {
        case .neighbor: "옆 키를 누름"
        case .slip: "누른 뒤 밀림"
        case .omitted: "빠짐"
        case .swapped: "순서 바뀜"
        case .extra: "더 들어감"
        case .symbol: "숫자·기호(길게 누르기)"
        case .shift: "shift·쌍자음 틀림"
        case .other: "그 밖"
        }
    }
}

/// 한 축에서 누른 자리가 키 가운데에서 벗어난 평균과 흩어진 정도(표준편차), 단위 pt.
struct Spread: Equatable, Sendable {
    var mean: Double
    var deviation: Double

    init?(_ values: [Double]) {
        guard !values.isEmpty else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        self.mean = mean
        deviation = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
    }
}

/// 눌러야 했던 키 하나가 다른 키로 들어간 횟수.
struct MissedKey: Equatable, Sendable {
    var expected: String
    var count: Int
    /// 대신 들어간 것. 많은 순.
    var typed: [String]
}

struct TypingReport: Equatable, Sendable {
    var typed = 0
    var correct = 0
    var mistakes: [TypingMistake: Int] = [:]
    var horizontal: Spread?
    var vertical: Spread?
    var missed: [MissedKey] = []
    /// 글자 키를 0.3초 이상 누른 비율. 글자 키를 누른 적이 없으면 nil.
    var longHoldRatio: Double?

    /// 이보다 적게 맞았으면 판단하기 이르다.
    static let enough = 100
    var isEarly: Bool { correct < Self.enough }
    var accuracy: Double? { typed > 0 ? Double(correct) / Double(typed) : nil }
    /// 친 키 100개에 옆 키를 누른 횟수.
    var neighborPerHundred: Double? { typed > 0 ? Double(mistakes[.neighbor, default: 0]) * 100 / Double(typed) : nil }

    /// 많은 순. 같으면 정해 둔 순서.
    var ranked: [(kind: TypingMistake, count: Int)] {
        TypingMistake.allCases.enumerated()
            .compactMap { order, kind in mistakes[kind].map { (order, kind, $0) } }
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.0 < $1.0 }
            .map { ($0.1, $0.2) }
    }
}

/// 친 것과 쳐야 했던 것을 맞춰 보는 계산. 화면이나 저장에 기대지 않는다.
enum TypingAnalysis {
    static let longHold = 0.3
    /// 지금 판정 방식: 3pt 올려 고르고 낱말 확률로 경계를 보정한다.
    static let method = 2

    /// 지금 방식의 기록과 그보다 앞선 기록. 섞어 세면 방식을 바꾼 효과가 가려진다.
    static func split(_ sessions: [PracticeSession]) -> (current: [PracticeSession], old: [PracticeSession]) {
        (sessions.filter { $0.method == method }, sessions.filter { $0.method != method })
    }

    /// 실제로 들어간 글자 하나.
    struct Stroke: Equatable {
        var key: String
        var touch: TouchRecord
        /// 글자 키를 길게 눌러 숫자·기호가 들어갔다.
        var isAlternate: Bool { isLetterKey(touch.downKey) && key != " " && !isLetterKey(key.lowercased()) }
    }

    /// 눌러야 할 키와 친 키를 맞춘 한 칸.
    enum Step: Equatable {
        case match(String, Stroke)
        /// 빠르게 두 번 눌러 쌍자음을 쳤다.
        case doubled(String, Stroke, Stroke)
        case substitute(String, Stroke)
        case omit(String)
        case extra(Stroke)
        case swap(String, String, Stroke, Stroke)
    }

    private static let shiftable: Set<String> = ["Q", "W", "E", "R", "T", "O", "P"]

    private static func isLetterKey(_ key: String) -> Bool {
        key.count == 1 && key >= "a" && key <= "z"
    }

    /// 들어간 글자를 누른 순서로. 한글 문장에서는 shift가 뜻이 없는 대문자를 소문자로 본다.
    static func strokes(_ touches: [TouchRecord], korean: Bool) -> [Stroke] {
        touches.filter { $0.inserted != nil }
            .sorted { $0.downTime < $1.downTime }
            .map { touch in
                var key = touch.inserted!
                if korean, key.count == 1, let normal = Dubeolsik.normalize(Character(key)) { key = String(normal) }
                return Stroke(key: key, touch: touch)
            }
    }

    /// QWERTY 자리에서 이웃한 키인지. 아랫줄 가운데 다섯 글자는 스페이스와도 이웃이다.
    static func isNeighbor(_ a: String, _ b: String) -> Bool {
        let a = a.lowercased(), b = b.lowercased()
        if a == " " || b == " " { return ["c", "v", "b", "n", "m"].contains(a == " " ? b : a) }
        func place(_ key: String) -> (row: Int, x: Double)? {
            guard key.count == 1 else { return nil }
            for (row, (letters, offset)) in [("qwertyuiop", 0.0), ("asdfghjkl", 0.5), ("zxcvbnm", 1.5)].enumerated() {
                if let index = letters.firstIndex(of: Character(key)) {
                    return (row, offset + Double(letters.distance(from: letters.startIndex, to: index)))
                }
            }
            return nil
        }
        guard let p = place(a), let q = place(b), a != b else { return false }
        return abs(p.row - q.row) <= 1 && abs(p.x - q.x) <= 1
    }

    /// 편집 거리(바꿈·빠짐·더함·이웃한 둘의 순서 바뀜)가 가장 작게 맞춘다.
    static func align(_ expected: [String], _ actual: [Stroke], doubleTapWindow: Double?) -> [Step] {
        let n = expected.count, m = actual.count
        var cost = Array(repeating: Array(repeating: Int.max, count: m + 1), count: n + 1)
        var back = Array(repeating: Array(repeating: (step: Step.omit(""), i: 0, j: 0), count: m + 1), count: n + 1)
        cost[0][0] = 0
        for i in 0...n {
            for j in 0...m {
                // 값이 같으면 먼저 적은 것을 고른다.
                func offer(_ fromI: Int, _ fromJ: Int, _ price: Int, _ step: @autoclosure () -> Step) {
                    let total = cost[fromI][fromJ] + price
                    guard total < cost[i][j] else { return }
                    cost[i][j] = total
                    back[i][j] = (step(), fromI, fromJ)
                }
                if i > 0, j > 0 {
                    let want = expected[i - 1], got = actual[j - 1]
                    if want == got.key {
                        offer(i - 1, j - 1, 0, .match(want, got))
                    } else {
                        // 같은 키의 shift 틀림, 옆 키, 나머지 순으로 그럴듯하다.
                        let price = want.lowercased() == got.key.lowercased() ? 9 : isNeighbor(want, got.key) ? 10 : 11
                        offer(i - 1, j - 1, price, .substitute(want, got))
                    }
                }
                if i > 0, j > 1, let window = doubleTapWindow {
                    let want = expected[i - 1], first = actual[j - 2], second = actual[j - 1]
                    if shiftable.contains(want), first.key == want.lowercased(), second.key == first.key,
                       let firstAt = first.touch.insertedTime, let secondAt = second.touch.insertedTime,
                       // `InputSession`처럼 글자가 들어간 시각의 간격을 본다.
                       secondAt - firstAt <= window {
                        offer(i - 1, j - 2, 0, .doubled(want, first, second))
                    }
                }
                if i > 1, j > 1, expected[i - 1] != expected[i - 2],
                   actual[j - 1].key == expected[i - 2], actual[j - 2].key == expected[i - 1] {
                    offer(i - 2, j - 2, 10, .swap(expected[i - 2], expected[i - 1], actual[j - 2], actual[j - 1]))
                }
                if i > 0 { offer(i - 1, j, 10, .omit(expected[i - 1])) }
                if j > 0 { offer(i, j - 1, 10, .extra(actual[j - 1])) }
            }
        }
        var steps: [Step] = []
        var i = n, j = m
        while i > 0 || j > 0 {
            let entry = back[i][j]
            steps.append(entry.step)
            (i, j) = (entry.i, entry.j)
        }
        return steps.reversed()
    }

    /// `expected`를 쳐야 했는데 `stroke`가 들어간 까닭.
    static func classify(expected: String, _ stroke: Stroke) -> TypingMistake {
        if stroke.isAlternate { return .symbol }
        if expected.lowercased() == stroke.key.lowercased() { return .shift }
        // 맞는 키를 눌렀는데 손끝이 밀려 다른 글자가 들어갔다.
        if stroke.touch.downKey.replacingOccurrences(of: "space2", with: "space") == keyID(expected) { return .slip }
        return isNeighbor(expected, stroke.key) ? .neighbor : .other
    }

    /// 그 글자를 넣는 키의 id.
    private static func keyID(_ token: String) -> String { token == " " ? "space" : token.lowercased() }

    static func report(_ sessions: [PracticeSession], sentences: [TypingSentence] = TypingSentence.all) -> TypingReport {
        var report = TypingReport()
        var missed: [String: [String: Int]] = [:]
        var dx: [Double] = [], dy: [Double] = []
        var holds = 0, longHolds = 0
        // 누른 적 있는 글자 키의 자리. 눌러야 했던 키의 가운데를 여기서 찾는다.
        var frames: [String: CGRect] = [:]
        for touch in sessions.flatMap(\.sentences).flatMap(\.touches) where isLetterKey(touch.downKey) {
            frames[touch.downKey] = touch.keyFrame
            holds += 1
            if touch.upTime - touch.downTime >= longHold - 0.000_001 { longHolds += 1 }
        }
        func offset(_ expected: String, _ stroke: Stroke) {
            guard let frame = frames[expected.lowercased()] else { return }
            dx.append(stroke.touch.down.x - frame.midX)
            dy.append(stroke.touch.down.y - frame.midY)
        }
        func add(_ kind: TypingMistake) { report.mistakes[kind, default: 0] += 1 }

        for session in sessions {
            for log in session.sentences where sentences.indices.contains(log.sentence) {
                let sentence = sentences[log.sentence]
                let strokes = strokes(log.touches, korean: sentence.korean)
                report.typed += strokes.count
                for step in align(sentence.keys, strokes, doubleTapWindow: session.doubleTapWindow) {
                    switch step {
                    case .match(let want, let got):
                        report.correct += 1
                        offset(want, got)
                    case .doubled(let want, let first, let second):
                        report.correct += 2
                        offset(want, first)
                        offset(want, second)
                    case .substitute(let want, let got):
                        let kind = classify(expected: want, got)
                        add(kind)
                        missed[want, default: [:]][got.key, default: 0] += 1
                        if kind == .neighbor || kind == .slip || kind == .shift { offset(want, got) }
                    case .omit: add(.omitted)
                    case .extra(let got): add(got.isAlternate ? .symbol : .extra)
                    case .swap: add(.swapped)
                    }
                }
            }
        }
        report.horizontal = Spread(dx)
        report.vertical = Spread(dy)
        report.longHoldRatio = holds > 0 ? Double(longHolds) / Double(holds) : nil
        report.missed = missed.map { expected, typed in
            MissedKey(expected: expected, count: typed.values.reduce(0, +),
                      typed: typed.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key))
        }
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0.expected < $1.expected }
        .prefix(5).map { $0 }
        return report
    }
}
