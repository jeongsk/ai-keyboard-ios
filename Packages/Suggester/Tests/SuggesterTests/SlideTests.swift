import Foundation
import SlideSimulator
import Testing
@testable import Suggester

private let korean = try! SlideDecoder(layout: .korean)
private let english = try! SlideDecoder(layout: .english)

private func slide(_ word: String, _ layout: InputLayout, noise: Int = 0, seed: UInt64 = 1, previous: String? = nil,
                   user: UserWords = UserWords()) -> [String] {
    var simulator = SlideSimulator(seed: seed)
    let path = simulator.path(keys: layout == .korean ? Hangul.keys(word)! : word, noise: SlideSimulator.Noise.levels[noise])!
    return (layout == .korean ? korean : english)
        .candidates(path: path, centers: SlideSimulator.centers, pitch: SlideSimulator.pitch, previousWord: previous, user: user)
}

@Test func slideFindsCommonWords() {
    for word in ["hello", "keyboard", "think", "because", "was"] { #expect(slide(word, .english).first == word) }
    for word in ["안녕하세요", "오늘", "감사합니다", "나는", "그리고"] { #expect(slide(word, .korean).first == word) }
}

@Test func slideShowsWordsAsWritten() {
    #expect(slide("don't", .english).contains("don't"))
    // 쌍자음도 shift 없이 같은 자리를 지난다.
    #expect(slide("빨리", .korean).contains("빨리"))
}

@Test func slideFindsUserWords() {
    #expect(!slide("zorvex", .english).contains("zorvex"))
    #expect(slide("zorvex", .english, user: UserWords(words: ["zorvex"])).first == "zorvex")
    #expect(slide("슼핱", .korean, user: UserWords(learned: ["슼핱": 5])).contains("슼핱"))
    // 다른 자판의 단어와 띄어쓴 이름은 건너뛴다.
    #expect(!slide("hello", .english, user: UserWords(words: ["안녕", "홍 길동", ""])).isEmpty)
}

@Test func slideRejectsWhatIsNotAPath() {
    let spot = SlideSimulator.centers["a"]!
    #expect(english.candidates(path: [], centers: SlideSimulator.centers, pitch: SlideSimulator.pitch).isEmpty)
    #expect(english.candidates(path: [spot], centers: [:], pitch: SlideSimulator.pitch).isEmpty)
    // 한없이 문지른 경로
    let scrub = (0..<2000).map { SlidePoint(x: $0 % 2 == 0 ? 50 : 350, y: 100) }
    #expect(english.candidates(path: scrub, centers: SlideSimulator.centers, pitch: SlideSimulator.pitch).isEmpty)
    // 스페이스 줄에서 끝난 경로
    #expect(english.candidates(path: [spot, SlidePoint(x: 200, y: 300)], centers: SlideSimulator.centers,
                               pitch: SlideSimulator.pitch).isEmpty)
}

/// 표에서 흔한 낱말 150개씩. 정식 측정은 tools/measure의 slide가 표에 쓰지 않은 문장으로 한다.
@Test(arguments: [InputLayout.korean, .english]) func slideAccuracyDoesNotDrop(_ layout: InputLayout) throws {
    let lexicon = try Lexicon(layout == .korean ? "ko" : "en", isKorean: layout == .korean)
    let common = (0..<lexicon.words.count).filter { SlideDecoder.path(lexicon.words.key($0)).count >= 2 }
        .sorted { (lexicon.words.score($0), $1) > (lexicon.words.score($1), $0) }.prefix(1500)
    var first = 0, three = 0, total = 0
    for (n, i) in common.enumerated() where n % 10 == 0 {
        let word = lexicon.display(i)
        let found = slide(word, layout, noise: 1, seed: UInt64(n))
        total += 1
        if found.first == word { first += 1 }
        if found.prefix(3).contains(word) { three += 1 }
    }
    #expect(Double(first) / Double(total) >= 0.75, "1개 \(first)/\(total)")
    #expect(Double(three) / Double(total) >= 0.9, "3개 \(three)/\(total)")
}
