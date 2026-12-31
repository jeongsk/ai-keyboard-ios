import CoreGraphics
import Foundation
import Testing
@testable import KeyOdds

private let korean = KeyOdds(korean: true)!
private let english = KeyOdds(korean: false)!
private let full = KeyLayout.full(width: 402, top: 44)

/// `from` 키의 가운데에서 `to` 키 쪽 경계를 향해, 경계까지 `short`pt 남긴 점(올린 뒤의 점).
private func near(_ from: Character, _ to: Character, short: CGFloat = 1, in layout: KeyLayout = full) -> CGPoint {
    let a = layout.letters[from]!, b = layout.letters[to]!
    let dx = b.midX - a.midX, dy = b.midY - a.midY
    let length = hypot(dx, dy), along = length / 2 - short
    return CGPoint(x: a.midX + dx / length * along, y: a.midY + dy / length * along)
}

private func chosen(_ key: Character, _ point: CGPoint, _ word: String, korean isKorean: Bool) -> Character {
    KeyTouch.correct(key, at: point, letters: full.letters, word: word, korean: isKorean, odds: isKorean ? korean : english)
}

@Test(arguments: [("", "d", 0.2387), ("dk", "s", 0.5267), ("dkssud", "g", 0.538), ("gk", "t", 0.02988),
                  ("zzzz", "q", 4.786e-05), ("qwxz", "k", 0.1255), ("r", "k", 0.1751)])
func koreanTableMatchesTheModel(word: String, key: String, expected: Double) {
    let found = korean.probability(of: Character(key), after: word)
    #expect(abs(log(found) - log(expected)) < 0.1, "\(word) \(key): \(found)")
}

@Test(arguments: [("", "t", 0.1513), ("th", "e", 0.5713), ("hell", "o", 0.4978), ("qzxv", "a", 0.03428), ("q", "u", 0.9938)])
func englishTableMatchesTheModel(word: String, key: String, expected: Double) {
    let found = english.probability(of: Character(key), after: word)
    #expect(abs(log(found) - log(expected)) < 0.1, "\(word) \(key): \(found)")
}

@Test func onlyTheLastFourKeysAreTheContext() {
    #expect(english.probability(of: "o", after: "xxxxhell") == english.probability(of: "o", after: "hell"))
}

@Test func unseenContextFallsBackToShorterOnes() {
    // 표에 없는 문맥 뒤에도 짧은 문맥의 확률이 남는다.
    for letter in "abcdefghijklmnopqrstuvwxyz" {
        let p = english.probability(of: letter, after: "zzqj")
        #expect(p > 0 && p < 1)
    }
    #expect(english.probability(of: "a", after: "^") > 0)
    #expect(english.probability(of: "A", after: "") == 0)
}

@Test func brokenDataIsRejected() {
    #expect(KeyOdds(data: Data()) == nil)
    #expect(KeyOdds(data: Data("KODD\u{FF}\u{FF}\u{FF}\u{FF}0000".utf8)) == nil)
}

@Test func liftMovesThePointUpThreePoints() {
    #expect(KeyTouch.lifted(CGPoint(x: 10, y: 100)) == CGPoint(x: 10, y: 97))
}

@Test func nearTheBorderTheLikelierNeighborWins() {
    // "th" 뒤 w의 e 쪽 가장자리는 e로.
    #expect(chosen("w", near("w", "e"), "th", korean: false) == "e")
}

@Test func awayFromTheBorderNothingChanges() {
    // 경계까지 7pt(기준 6pt)면 그대로다.
    #expect(chosen("w", near("w", "e", short: 7), "th", korean: false) == "w")
    #expect(chosen("w", CGPoint(x: full.letters["w"]!.midX, y: full.letters["w"]!.midY), "th", korean: false) == "w")
}

@Test func aLikelyKeyStaysEvenOnTheBorder() {
    #expect(chosen("e", near("e", "w"), "th", korean: false) == "e")
}

@Test func repeatingTheSameKeyIsKept() {
    #expect(chosen("w", near("w", "e"), "thw", korean: false) == "w")
}

@Test func theFirstKeyOfAWordIsAlsoCorrected() {
    #expect(chosen("q", near("q", "w"), "", korean: false) == "w")
}

@Test func koreanIsCorrected() {
    // "dkssud"(안녕) 뒤에는 ㅎ(g)이 흔하다. ㄹ(f)의 ㅎ 쪽 가장자리는 ㅎ으로.
    #expect(chosen("f", near("f", "g"), "dkssud", korean: true) == "g")
}

@Test(arguments: ["b", "bb", "n", "zz", "zd", "dw"])
func bareJamoIsKept(word: String) {
    // 모음으로 시작하거나 첫 두 키가 모두 자음인 낱말(ㅠㅠ, ㅋㅋ, ㅇㅈ)은 한국어에서 바꾸지 않는다.
    for from in full.letters.keys {
        for to in full.letters.keys where to != from {
            #expect(chosen(from, near(from, to), word, korean: true) == from)
        }
    }
}

@Test func theBareRuleIsKoreanOnly() {
    // 영어에서는 "bl" 뒤에도 고친다.
    #expect(chosen("w", near("w", "e"), "bl", korean: false) == "e")
}

private let contexts = ["", "a", "th", "dk", "dkssud", "qqqq", "hell", "gkr", "rk", "zzzz"]

@Test(arguments: [(375.0, false), (402.0, false), (440.0, false), (667.0, true), (874.0, true), (667.0, false), (874.0, false)])
func pressingTheCenterAlwaysGivesThatKey(width: Double, split: Bool) {
    let layout = split ? KeyLayout.split(width: width, top: 44) : KeyLayout.full(width: width, top: 44)
    let names = layout.letters.keys.sorted()
    let frames = names.map { layout.letters[$0]! }
    for (index, key) in names.enumerated() {
        let point = KeyTouch.lifted(CGPoint(x: frames[index].midX, y: frames[index].midY))
        #expect(KeyTouch.nearest(to: point, in: frames, split: split, midX: width / 2) == index)
        for word in contexts {
            for isKorean in [true, false] {
                let result = KeyTouch.correct(key, at: point, letters: layout.letters, word: word, korean: isKorean,
                                              odds: isKorean ? korean : english)
                #expect(result == key, "\(width) \(split) \(word) \(key)")
            }
        }
    }
}

@Test func splitHalvesAreNotNeighbors() {
    // 나눈 자판에서 가운데를 사이에 둔 t와 y는 서로 바뀌지 않는다.
    let layout = KeyLayout.split(width: 874, top: 44)
    let t = layout.letters["t"]!
    let result = KeyTouch.correct("t", at: CGPoint(x: t.maxX + 7, y: t.midY), letters: layout.letters, word: "",
                                  korean: false, odds: english)
    #expect(result != "y")
}

@Test func judgingIsFast() {
    let point = near("w", "e")
    let clock = ContinuousClock()
    var result: Character = "w"
    let time = clock.measure {
        for _ in 0..<1000 { result = chosen("w", point, "th", korean: false) }
    }
    #expect(result == "e")
    // 디버그 빌드에서도 한 번에 1ms보다 훨씬 짧아야 한다.
    #expect(time < .milliseconds(200))
}
