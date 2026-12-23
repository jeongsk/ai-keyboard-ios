import Foundation
import Testing
@testable import LanguageDetector

private let detector = try! LanguageDetector()

private func lines(_ name: String) -> [[String]] {
    let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")!
    return try! String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline)
        .map { $0.split(separator: "\t").map(String.init) }
}

private let korean = lines("ko5000.tsv").map { (word: $0[0], keys: $0[1]) }
private let english = lines("en5000.txt").map { $0[0] }

private func percent(_ a: Int, _ b: Int) -> String { String(format: "%d/%d = %.3f%%", a, b, Double(a) / Double(b) * 100) }

@Test(arguments: [
    ("dkssud", "안녕"), ("rkatkgkqslek", "감사합니다"), ("gksrmf", "한글"), ("githubdp", "github에"), ("wOrk", "쟤가"),
    ("sk", "나"), ("sj", "너"), ("dl", "이"), ("rm", "그"), ("wj", "저"), ("ej", "더"),
])
func koreanTypedOnEnglishLayout(keys: String, expected: String) {
    #expect(detector.conversion(keys: keys, typedOn: .english, previous: nil) == expected)
}

@Test(arguments: ["an", "so", "go", "to", "do", "dh", "API", "TV", "hello", "test", "meeting", "ok",
                  "did", "god", "barbarianisms", "k8s", "utf-8", "src_dir", "don't", "dkssud1", "", "zzz"])
func keptOnEnglishLayout(keys: String) {
    for previous in [nil, LanguageDetector.Language.korean, .english] {
        #expect(detector.conversion(keys: keys, typedOn: .english, previous: previous) == nil, "\(keys) \(String(describing: previous))")
    }
}

@Test(arguments: ["hello", "test", "Hello", "meeting", "is", "of"])
func englishTypedOnKoreanLayout(keys: String) {
    #expect(detector.conversion(keys: keys, typedOn: .korean, previous: nil) == keys)
}

// 새(to) 해(go) ㅋㅋ ㅇㅇ ㅠㅠ ㄱㅅ ㅇㅋ ㄴㄴ 안녕
@Test(arguments: ["to", "go", "zz", "dd", "bb", "rt", "dz", "ss", "zzzz", "dkssud", "gksrmf"])
func keptOnKoreanLayout(keys: String) {
    for previous in [nil, LanguageDetector.Language.korean, .english] {
        #expect(detector.conversion(keys: keys, typedOn: .korean, previous: previous) == nil, "\(keys) \(String(describing: previous))")
    }
}

@Test func criterion1_koreanOnEnglishLayout() {
    for previous in [nil, LanguageDetector.Language.korean, .english] {
        var changed = 0, wrong: [String] = [], kept: [String] = []
        for (word, keys) in korean {
            if let out = detector.conversion(keys: keys, typedOn: .english, previous: previous) {
                changed += 1
                if out != word { wrong.append("\(word)→\(out)") }
            } else { kept.append("\(word)(\(keys))") }
        }
        print("C1 previous=\(String(describing: previous)) changed \(percent(changed, korean.count)) wrongText \(wrong.count) \(wrong.prefix(10)) kept \(kept.prefix(40))")
        if previous == nil {
            #expect(Double(changed) / Double(korean.count) >= 0.98)
            #expect(wrong.isEmpty)
        }
    }
}

@Test func criterion2_englishOnEnglishLayout() {
    for previous in [nil, LanguageDetector.Language.korean, .english] {
        let changed = english.compactMap { w in detector.conversion(keys: w, typedOn: .english, previous: previous).map { "\(w)→\($0)" } }
        print("C2 previous=\(String(describing: previous)) \(percent(changed.count, english.count)) \(changed.prefix(20))")
        #expect(Double(changed.count) / Double(english.count) <= 0.003)
    }
}

@Test func criterion3_koreanOnKoreanLayout() {
    for previous in [nil, LanguageDetector.Language.korean, .english] {
        let changed = korean.filter { detector.conversion(keys: $0.keys, typedOn: .korean, previous: previous) != nil }
        print("C3 previous=\(String(describing: previous)) \(percent(changed.count, korean.count)) \(changed.prefix(20).map(\.word))")
        #expect(Double(changed.count) / Double(korean.count) <= 0.001)
    }
}

@Test func criterion4_englishOnKoreanLayout() {
    let long = english.filter { $0.count >= 4 }
    let clean = long.filter { Hangul(keys: $0)!.strayJamo.isEmpty }
    let broken = long.filter { !Hangul(keys: $0)!.strayJamo.isEmpty }
    let restored = { (w: String) in detector.conversion(keys: w, typedOn: .korean, previous: nil) == w }
    let missed = broken.filter { !restored($0) }
    print("C4 words \(long.count), whole-Hangul excluded \(clean.count) (of which restored \(clean.filter(restored).count))")
    print("C4 excluding whole-Hangul \(percent(broken.count - missed.count, broken.count)) missed \(missed.prefix(20))")
    print("C4 all \(percent(long.filter(restored).count, long.count))")
    print("C4 kept whole-Hangul \(clean.filter { !restored($0) }.prefix(20).map { "\($0)=\(Hangul(keys: $0)!.text)" })")
    #expect(Double(broken.count - missed.count) / Double(broken.count) >= 0.9)
}

/// 원본 SplittingEngine(일본어 끔)의 판정과 출력을 Fixtures/original_*.tsv 에 받아 두었다.
@Test(arguments: [false, true])
func criterion5_agreementWithOriginal(afterKorean: Bool) {
    let suffix = afterKorean ? "_after_korean.tsv" : ".tsv"
    for (label, keys) in [("ko", korean.map(\.keys)), ("en", english)] {
        let original = lines("original_\(label)\(suffix)")
        precondition(original.map { $0[0] } == keys)
        var raw: [String] = [], policy: [String] = []
        for row in original {
            let (word, theirs, output) = (row[0], row[1], row[2])
            let port = detector.engine.decide(word, afterKorean: afterKorean, afterEnglish: false)
            if port.language.rawValue != theirs || port.output != output { raw.append("\(word): 원본 \(output), 이식 \(port.output)") }
            let mine = detector.conversion(keys: word, typedOn: .english, previous: afterKorean ? .korean : nil)
            let expected = theirs == "english" ? nil : output
            if mine != expected { policy.append("\(word): 원본 \(output), 최종 \(mine ?? "그대로")") }
        }
        print("C5 \(label) afterKorean=\(afterKorean) engine \(percent(keys.count - raw.count, keys.count)) diffs \(raw.prefix(20))")
        print("C5 \(label) afterKorean=\(afterKorean) conversion \(percent(keys.count - policy.count, keys.count)) diffs \(policy.prefix(20))")
        #expect(raw.isEmpty)
    }
}

/// SCOWL 약어 목록에 있으면 앞 낱말이 한국어여도 그대로(dos는 원본이 앤으로 바꾼다).
@Test func listedAcronymKeptOnEnglishLayout() {
    #expect(detector.conversion(keys: "dos", typedOn: .english, previous: .korean) == nil)
}

// ㅎㄷㄷ ㅁㅊㄷ ㅈㅁㅌ ㅇㅁㅇ ㄴㅁㅇ
@Test(arguments: ["gee", "ace", "wax", "dad", "sad"])
func consonantsOnlyOnKoreanLayout(keys: String) {
    for previous in [nil, LanguageDetector.Language.korean] {
        #expect(detector.conversion(keys: keys, typedOn: .korean, previous: previous) == nil, "\(keys)")
    }
    #expect(detector.conversion(keys: keys, typedOn: .korean, previous: .english) == keys)
}

/// 홀로 쓰인 한 음절(자막 빈도순, 흔한 영어·약어 제외). 1~200위는 문턱을 고를 때 썼고 201~400위는 확인용.
@Test(arguments: ["ko_single_1_200.tsv", "ko_single_201_400.tsv"])
func singleSyllablesOnEnglishLayout(file: String) {
    for previous in [nil, LanguageDetector.Language.korean] {
        let rows = lines(file)
        let kept = rows.filter { detector.conversion(keys: $0[1], typedOn: .english, previous: previous) != $0[0] }
        print("S \(file) previous=\(String(describing: previous)) changed \(percent(rows.count - kept.count, rows.count)) kept \(kept.map { "\($0[0])(\($0[1]))" }.joined(separator: " "))")
        if file == "ko_single_1_200.tsv", previous == nil {
            #expect(Double(rows.count - kept.count) / Double(rows.count) >= 0.95)
        }
    }
}

// 밥 집 약 산 술 문 열 불 딱 꼭
@Test(arguments: [("qkq", "밥"), ("wlq", "집"), ("dir", "약"), ("tks", "산"), ("tnf", "술"),
                  ("ans", "문"), ("duf", "열"), ("qnf", "불"), ("Ekr", "딱"), ("Rhr", "꼭")])
func everydaySyllables(keys: String, expected: String) {
    #expect(detector.conversion(keys: keys, typedOn: .english, previous: nil) == expected)
}

/// 영문 자판의 약어·코드 낱말. 오변환을 보고만 한다.
@Test(arguments: ["code48.txt", "code60.txt"])
func codeWordsOnEnglishLayout(file: String) {
    for previous in [nil, LanguageDetector.Language.korean, .english] {
        let words = lines(file).map { $0[0] }
        let changed = words.compactMap { w in detector.conversion(keys: w, typedOn: .english, previous: previous).map { "\(w)→\($0)" } }
        print("W \(file) previous=\(String(describing: previous)) \(changed.count)/\(words.count) \(changed.joined(separator: " "))")
    }
}
