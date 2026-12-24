// 슬라이드 입력 측정: swift build -c release && .build/release/slide <문장 파일> <ko|en> [낱말 수] [key line word perKey]
// 문장 파일은 tools/split.py가 만든다. 표에 없는 낱말도 빼지 않고 실패로 센다.
import Foundation
import SlideSimulator
import Suggester

let arguments = CommandLine.arguments
let korean = arguments[2] == "ko"
let wanted = arguments.count > 3 ? Int(arguments[3])! : 4000
var weights = SlideWeights(layout: korean ? .korean : .english)
if arguments.count > 7 {
    weights.key = Double(arguments[4])!
    weights.line = Double(arguments[5])!
    weights.word = Double(arguments[6])!
    weights.perKey = Double(arguments[7])!
}

let CHO = "r R s e E f a q Q t T d w W c z x v g".split(separator: " ").map(String.init)
let JUNG = "k o i O j p u P h hk ho hl y n nj np nl b m ml l".split(separator: " ").map(String.init)
let JONG = [""] + "r R rt s sw sg e f fr fa fq ft fx fv fg a q qt t T d w c z x v g".split(separator: " ").map(String.init)
func keys(_ word: String) -> String {
    guard korean else { return word }
    return word.unicodeScalars.map { s in
        let v = Int(s.value) - 0xAC00
        return CHO[v / 588] + JUNG[v / 28 % 21] + JONG[v % 28]
    }.joined()
}

struct Item: Sendable { let word: String, keys: String, previous: String? }
var items: [Item] = [], single = 0
for line in try String(contentsOfFile: arguments[1], encoding: .utf8).split(separator: "\n") {
    var previous: String?
    for token in line.split(separator: " ").map(String.init) {
        let ok = korean ? token.unicodeScalars.allSatisfy { (0xAC00...0xD7A3).contains($0.value) }
            : token.wholeMatch(of: /[A-Za-z]+('[A-Za-z]+)*/) != nil
        if ok {
            let key = keys(token)
            if Set(key.lowercased()).count < 2 { single += 1 } else { items.append(Item(word: token, keys: key, previous: previous)) }
        }
        previous = token
    }
}
let all = items.count
if all > wanted { items = stride(from: 0, to: all, by: 1).filter { $0 * wanted / all != ($0 - 1) * wanted / all || $0 == 0 }.map { items[$0] } }

let clock = ContinuousClock()
func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15 }
let began = clock.now
let decoder = try SlideDecoder(layout: korean ? .korean : .english, weights: weights)
print(String(format: "%@ 낱말 %d개(전체 %d, 한 키라 뺀 것 %d) 준비 %.0f ms", korean ? "ko" : "en", items.count, all, single, ms(clock.now - began)))

for (level, noise) in SlideSimulator.Noise.levels.enumerated() {
    let list = items
    let ranks = UnsafeMutableBufferPointer<Int>.allocate(capacity: list.count)
    nonisolated(unsafe) let r = ranks
    DispatchQueue.concurrentPerform(iterations: list.count) { i in
        var simulator = SlideSimulator(seed: UInt64(i * 31 + level * 1_000_003 + 7))
        let path = simulator.path(keys: list[i].keys, noise: noise)!
        let found = decoder.candidates(path: path, centers: SlideSimulator.centers, pitch: SlideSimulator.pitch,
                                       previousWord: list[i].previous, limit: 3)
        r[i] = found.firstIndex { korean ? $0 == list[i].word : $0.lowercased() == list[i].word.lowercased() } ?? 9
    }
    func rate(_ pick: (Int) -> Bool, _ hit: (Int) -> Bool) -> String {
        let chosen = list.indices.filter(pick)
        return chosen.isEmpty ? "-" : String(format: "%.1f%%", Double(chosen.count(where: hit)) * 100 / Double(chosen.count))
    }
    func both(_ pick: (Int) -> Bool) -> String { rate(pick) { ranks[$0] == 0 } + " / " + rate(pick) { ranks[$0] < 3 } }
    let known = list.map { decoder.contains(keys: $0.keys) }
    print("  \(noise.name): 1개/3개 \(both { _ in true }) | 표에 있는 낱말(\(rate({ _ in true }) { known[$0] })) \(both { known[$0] })"
        + " | 2~3키 \(both { list[$0].keys.count <= 3 }) 4~7키 \(both { (4...7).contains(list[$0].keys.count) }) 8키~ \(both { list[$0].keys.count >= 8 })")
}

// 시간은 한 번에 하나씩 따로 잰다(위 값은 여러 코어를 함께 쓴 때의 것).
var alone: [Double] = []
for (i, item) in items.prefix(300).enumerated() {
    var simulator = SlideSimulator(seed: UInt64(i))
    let path = simulator.path(keys: item.keys, noise: SlideSimulator.Noise.levels[1])!
    let start = clock.now
    _ = decoder.candidates(path: path, centers: SlideSimulator.centers, pitch: SlideSimulator.pitch, previousWord: item.previous)
    alone.append(ms(clock.now - start))
}
alone.sort()
print(String(format: "  하나씩: 중앙값 %.1f ms, p99 %.1f ms, 최대 %.1f ms", alone[alone.count / 2], alone[alone.count * 99 / 100], alone.last!))
