// 키 경계 보정의 채점. 앱이 쓰는 판정 함수(`KeyTouch`), 표(`KeyOdds`), 글자판 자리(`KeyLayout`)를 그대로 쓴다.
// 손끝은 키 가운데에서 가로 +0.5(표준편차 8.6), 세로 +3.6(표준편차 8.3)pt에 떨어진다고 본다. 난수 씨앗은 고정.
//
//     swift run -c release touch <평가 글 폴더>
//
// 폴더에는 next_eval_{chatbot,nsmc,wos,mrc,oasst,taskmaster}.txt가 있어야 한다(tools/README.md).
import CoreGraphics
import Foundation
import KeyboardCore
import KeyOdds

struct Random: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    /// 표준 정규분포(Box-Muller).
    mutating func normal() -> Double {
        let a = Double(next() >> 11 + 1) * 0x1p-53, b = Double(next() >> 11) * 0x1p-53
        return (-2 * log(max(a, 0x1p-53))).squareRoot() * cos(2 * .pi * b)
    }
}

guard CommandLine.arguments.count > 1 else {
    print("사용법: swift run -c release touch <평가 글 폴더>")
    exit(1)
}
let folder = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)

func words(_ names: [String], korean: Bool) -> [String] {
    names.flatMap { name -> [String] in
        guard let text = try? String(contentsOf: folder.appending(path: "next_eval_\(name).txt"), encoding: .utf8) else {
            print("next_eval_\(name).txt를 읽지 못했어요")
            exit(1)
        }
        return text.replacingOccurrences(of: "\\n", with: " ").split(whereSeparator: \.isWhitespace).compactMap { token in
            let word = String(token.drop { !($0.isLetter || $0.isNumber) }.reversed()
                .drop { !($0.isLetter || $0.isNumber) }.reversed())
            if korean { return Dubeolsik.keys(for: word)?.lowercased() }
            return !word.isEmpty && word.allSatisfy { $0.isASCII && $0.isLetter } ? word.lowercased() : nil
        }
    }
}

/// 낱자만 이어지는 글.
let bare = Array(repeating: ["zzz", "zzzz", "zz", "bb", "bbb", "gg", "ggg", "dd", "rr", "dz", "tt", "nn", "njn", "dw", "zgg"],
                 count: 120).flatMap { $0 }

struct Board {
    var letters: [Character: CGRect]
    var names: [Character]
    var frames: [CGRect]
    var split: Bool
    var midX: CGFloat

    init(width: CGFloat, split: Bool) {
        let layout = split ? KeyLayout.split(width: width, top: 44) : KeyLayout.full(width: width, top: 44)
        letters = layout.letters
        names = layout.letters.keys.sorted()
        frames = names.map { layout.letters[$0]! }
        // shift, 지우기, 맨 아래 줄은 어느 것이든 틀린 글자라 자리만 있으면 된다.
        let bottom = split
            ? [false, true].map { KeyLayout.splitFrame(width: width, top: 44, row: 3, right: $0, from: 0, count: 5) }
            : [CGRect(x: 6.67, y: 44 + 8 + 3 * 54, width: width - 13.34, height: 43)]
        for frame in [layout.shift, layout.delete] + bottom {
            names.append("_")
            frames.append(frame)
        }
        self.split = split
        midX = width / 2
    }

    func nearest(_ point: CGPoint) -> Character {
        KeyTouch.nearest(to: point, in: frames, split: split, midX: midX).map { names[$0] } ?? "_"
    }
}

func run(_ title: String, _ list: [String], korean: Bool, board: Board) {
    let odds = KeyOdds(korean: korean)!
    var random = Random(state: 7)
    var keys = 0, before = 0, lifted = 0, after = 0, harmed = 0, fixed = 0, judged = 0
    var spent = Duration.zero, slowest = Duration.zero
    let clock = ContinuousClock()
    for word in list {
        var typed = ""
        for wanted in word {
            let frame = board.letters[wanted]!
            let point = CGPoint(x: frame.midX + 0.5 + 8.6 * random.normal(), y: frame.midY + 3.6 + 8.3 * random.normal())
            let plain = board.nearest(point)
            var key = board.nearest(KeyTouch.lifted(point))
            keys += 1
            if plain != wanted { before += 1 }
            if key != wanted { lifted += 1 }
            if key != "_" {
                var chosen = key
                let time = clock.measure {
                    chosen = KeyTouch.correct(key, at: KeyTouch.lifted(point), letters: board.letters, word: typed,
                                              korean: korean, odds: odds)
                }
                spent += time
                slowest = max(slowest, time)
                judged += 1
                key = chosen
                typed.append(key)
            }
            if key != wanted { after += 1 }
            if plain == wanted, key != wanted { harmed += 1 }
            if plain != wanted, key == wanted { fixed += 1 }
        }
    }
    func percent(_ count: Int) -> String { String(format: "%.2f%%", Double(count) / Double(keys) * 100) }
    let micro = { (time: Duration) in Double(time.components.attoseconds) * 1e-12 + Double(time.components.seconds) * 1e6 }
    print("\(title): 키 \(keys)개 · 오타 \(percent(before)) → 올리기만 \(percent(lifted)) → 보정까지 \(percent(after))"
          + " (\(Int((1 - Double(after) / Double(max(before, 1))) * 100))% 줄어듦) · 고침 \(percent(fixed)) · 맞던 키가 틀림 \(percent(harmed))"
          + String(format: " · 판정 평균 %.1fµs, 최대 %.0fµs", micro(spent) / Double(max(judged, 1)), micro(slowest)))
}

let korean = words(["chatbot", "nsmc", "wos", "mrc"], korean: true)
let english = words(["oasst", "taskmaster"], korean: false)
for (name, width, split) in [("폭 402", 402.0, false), ("SE 375", 375.0, false), ("가로 분할 874", 874.0, true)] {
    let board = Board(width: width, split: split)
    print("[\(name)]")
    run("한국어", korean, korean: true, board: board)
    run("영어", english, korean: false, board: board)
    run("낱자(ㅋㅋㅋ, ㅠㅠ)", bare, korean: true, board: board)
}
