// 측정: swift build -c release && .build/release/measure <명령> <인자>
//   clean|typo|complete <문장 파일> <ko|en>   문장 파일은 tools/split.py가 만든다
//   speed <문장 파일 ko> <문장 파일 en>
//   next <ko|en> <글 파일...>                 다음 단어 상위 1·3개. 글 파일은 tools/split_next.py가 만든다
//   learn <ko|en> <글 파일...>                사용자 학습 전후의 다음 단어 상위 1·3개(모의)
//   demo <tools/sentences.txt>
import Foundation
import Suggester

struct Random: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

let jamo: [Character: Character] = Dictionary(uniqueKeysWithValues: zip("qwertyuiopasdfghjklzxcvbnmQWERTOP", "ㅂㅈㄷㄱㅅㅛㅕㅑㅐㅔㅁㄴㅇㄹㅎㅗㅓㅏㅣㅋㅌㅊㅍㅠㅜㅡㅃㅉㄸㄲㅆㅒㅖ"))
let CHO = "r R s e E f a q Q t T d w W c z x v g".split(separator: " ").map(String.init)
let JUNG = "k o i O j p u P h hk ho hl y n nj np nl b m ml l".split(separator: " ").map(String.init)
let JONG = [""] + "r R rt s sw sg e f fr fa fq ft fx fv fg a q qt t T d w c z x v g".split(separator: " ").map(String.init)

func keys(_ word: String) -> String {
    word.unicodeScalars.map { s in
        let v = Int(s.value) - 0xAC00
        return CHO[v / 588] + JUNG[v / 28 % 21] + JONG[v % 28]
    }.joined()
}

/// 키를 화면 글자로(측정용 두벌식 조합).
func compose(_ keys: String) -> String {
    let cho = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"), jung = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ")
    let jong = Array(" ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ")
    let vowels: [String: Character] = ["ㅗㅏ": "ㅘ", "ㅗㅐ": "ㅙ", "ㅗㅣ": "ㅚ", "ㅜㅓ": "ㅝ", "ㅜㅔ": "ㅞ", "ㅜㅣ": "ㅟ", "ㅡㅣ": "ㅢ"]
    let finals: [String: Character] = ["ㄱㅅ": "ㄳ", "ㄴㅈ": "ㄵ", "ㄴㅎ": "ㄶ", "ㄹㄱ": "ㄺ", "ㄹㅁ": "ㄻ", "ㄹㅂ": "ㄼ", "ㄹㅅ": "ㄽ", "ㄹㅌ": "ㄾ", "ㄹㅍ": "ㄿ", "ㄹㅎ": "ㅀ", "ㅂㅅ": "ㅄ"]
    var text = "", c: Character?, v: Character?, f: Character?
    func flush() {
        if let c, let v {
            text.append(Character(Unicode.Scalar(0xAC00 + (cho.firstIndex(of: c)! * 21 + jung.firstIndex(of: v)!) * 28 + (f.map { jong.firstIndex(of: $0)! } ?? 0))!))
        } else {
            if let c { text.append(c) }
            if let v { text.append(v) }
        }
        c = nil; v = nil; f = nil
    }
    for key in keys {
        let j = jamo[key] ?? jamo[Character(key.lowercased())]!
        if jung.contains(j) {
            if let old = v {
                if let final = f {
                    if let pair = finals.first(where: { $0.value == final })?.key {
                        f = pair.first; flush(); c = pair.last
                    } else { f = nil; flush(); c = final }
                    v = j
                } else if let both = vowels[String([old, j])] { v = both }
                else { flush(); v = j }
            } else { v = j }
        } else if v == nil || c == nil {
            if c != nil || v != nil { flush() }
            c = j
        } else if let final = f {
            if let both = finals[String([final, j])] { f = both } else { flush(); c = j }
        } else if jong.contains(j) { f = j }
        else { flush(); c = j }
    }
    flush()
    return text
}

/// 낱말과 앞 낱말.
func words(_ path: String, _ language: String) throws -> (words: [(word: String, previous: String?)], others: Int) {
    var result: [(String, String?)] = [], others = 0
    for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") {
        var previous: String?
        for token in line.split(separator: " ").map(String.init) {
            let ok = language == "ko"
                ? token.unicodeScalars.allSatisfy { (0xAC00...0xD7A3).contains($0.value) }
                : token.wholeMatch(of: /[A-Za-z]+('[A-Za-z]+)*/) != nil
            if ok { result.append((token, previous)) } else { others += 1 }
            previous = token
        }
    }
    return (result, others)
}

// speed는 첫 초기화를 재야 하므로 처음 쓸 때 만든다.
nonisolated(unsafe) var shared: Suggester?
nonisolated var suggester: Suggester { if shared == nil { shared = try! Suggester() }; return shared! }
nonisolated(unsafe) var checked = 0
nonisolated(unsafe) var violations = 0

func ask(_ text: String, _ keys: String, _ language: String, _ previous: String?, _ user: UserWords = .init(), context: String? = nil) -> Suggestions {
    let s = suggester.suggestions(text: text, keys: keys, layout: language == "ko" ? .korean : .english, previousWord: previous,
                                  context: context ?? previous.map { $0 + " " } ?? "", user: user)
    checked += 1
    if s.candidates.count > 3 || Set(s.candidates).count != s.candidates.count || s.candidates.contains(text)
        || (s.autoReplacement != nil && s.candidates.first != s.autoReplacement) { violations += 1 }
    return s
}

func rate(_ a: Int, _ b: Int) -> String { String(format: "%d/%d = %.3f%%", a, b, b == 0 ? 0 : Double(a) * 100 / Double(b)) }

func typo(_ key: [Character], _ language: String, _ random: inout Random) -> (String, Int) {
    let rows: [(String, Double)] = [("qwertyuiop", 0), ("asdfghjkl", 0.5), ("zxcvbnm", 1.5)]
    var places: [Character: (Double, Int)] = [:]
    for (y, row) in rows.enumerated() { for (x, k) in row.0.enumerated() { places[k] = (Double(x) + row.1, y) } }
    while true {
        var k = key
        let kind = Int.random(in: 0..<5, using: &random)
        let i = Int.random(in: 0..<k.count, using: &random)
        let lower = Character(k[i].lowercased())
        switch kind {
        case 0:  // 이웃 키
            guard let p = places[lower] else { continue }
            let near = places.filter { $0.key != lower && abs($0.value.0 - p.0) <= 1 && abs($0.value.1 - p.1) <= 1 }.keys.sorted()
            k[i] = near.randomElement(using: &random)!
        case 1: k.remove(at: i)
        case 2: k.insert(k[i], at: i)
        case 3:
            guard i + 1 < k.count else { continue }
            k.swapAt(i, i + 1)
        default:  // shift 실수(한국어만)
            guard language == "ko", "qwertop".contains(lower) else { continue }
            k[i] = k[i].isUppercase ? lower : Character(lower.uppercased())
        }
        if !k.isEmpty, k != key { return (String(k), kind) }
    }
}

let arguments = CommandLine.arguments
switch arguments[1] {
case "clean":
    let language = arguments[3]
    let (list, others) = try words(arguments[2], language)
    var wrong: [String: Int] = [:], count = 0
    for (word, previous) in list {
        let s = ask(word, language == "ko" ? keys(word) : word, language, previous)
        if let r = s.autoReplacement { count += 1; wrong["\(word)→\(r)", default: 0] += 1 }
    }
    print("clean \(language): 자동 교정 \(rate(count, list.count)), 낱말이 아닌 토큰(숫자·기호 섞임) \(others)개는 제외")
    for (change, n) in wrong.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }) { print("   \(change) ×\(n)") }
case "typo":
    let language = arguments[3]
    let list = try words(arguments[2], language).words.prefix(8000)
    var random = Random(state: arguments[2].contains("eval") ? 20261223 : 7)
    var total = [0, 0], right = [0, 0], bad = [0, 0], inTop = [0, 0], real = [0, 0]
    for (word, previous) in list {
        let key = Array(language == "ko" ? keys(word) : word)
        let (typed, _) = typo(key, language, &random)
        let text = language == "ko" ? compose(typed) : typed
        if text == word { continue }
        let s = ask(text, typed, language, previous)
        let long = key.count > 2 ? 1 : 0
        total[long] += 1
        if s.autoReplacement == word { right[long] += 1 } else if s.autoReplacement != nil { bad[long] += 1 }
        if s.candidates.contains(word) { inTop[long] += 1 }
        // 오타가 다른 있는 낱말이 된 경우: 앞부분 추천 외에 고칠 근거가 없다.
        if language == "ko" ? (s.autoReplacement == nil && !s.candidates.contains(word) && text.count == word.count && !text.contains(where: { ("ㄱ"..."ㅣ").contains($0) })) : false { real[long] += 1 }
    }
    for (label, range) in [("전체", 0...1), ("3키 이상", 1...1)] {
        let n = range.reduce(0) { $0 + total[$1] }
        print("typo \(language) \(label): 바르게 \(rate(range.reduce(0) { $0 + right[$1] }, n)) | 틀리게 \(rate(range.reduce(0) { $0 + bad[$1] }, n)) | 후보 3개 안 \(rate(range.reduce(0) { $0 + inTop[$1] }, n))")
    }
case "complete":
    let language = arguments[3]
    let list = try words(arguments[2], language).words.prefix(4000)
    var half = 0, halfTotal = 0, saved = 0, total = 0, sentence = ""
    for (word, previous) in list {
        if previous == nil { sentence = "" }
        defer { sentence += word + " " }
        let key = language == "ko" ? keys(word) : word
        let n = key.count
        total += n + 1
        var found = false
        for i in 0..<n {
            // i == 0은 다음 낱말 추천
            let prefix = String(key.prefix(i))
            let text = language == "ko" ? compose(prefix) : prefix
            let hit = text == word || ask(text, prefix, language, previous, context: sentence).candidates.contains(word)
            if i == n / 2, n >= 2 { halfTotal += 1; if hit { half += 1 } }
            if hit, !found, text != word { saved += n - i; found = true }
            if found, i >= n / 2 { break }
        }
    }
    print("complete \(language): 절반에서 후보 3개 안 \(rate(half, halfTotal)) | 절약한 키 \(rate(saved, total))")
case "next":
    for path in arguments.dropFirst(3) { try measureNext(path, arguments[2]) }
case "learn":
    for path in arguments.dropFirst(3) { try measureLearning(path, arguments[2]) }
case "speed":
    func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Double(info.phys_footprint) / 1_048_576
    }
    let ko = try words(arguments[2], "ko").words, en = try words(arguments[3], "en").words
    var user = UserWords(words: (0..<500).map { "단어\($0)" } + (0..<500).map { "word\($0)" })
    for (word, _) in ko.prefix(3000) { user.learned[word] = 3 }
    for (word, _) in en.prefix(3000) { user.learned[word] = 3 }
    let clock = ContinuousClock()
    func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15 }
    var random = Random(state: 1)
    // 사용자 설정마다 새 프로세스에서 잰다: 셋째 인자가 user면 단어를 채운다.
    do {
        let (label, words) = arguments.count > 4 ? ("사용자 단어 1,000 · 학습 \(user.learned.count)", user) : ("빈 사용자", UserWords())
        let before = footprint()
        var start = clock.now
        let fresh = try Suggester()
        let initTime = ms(clock.now - start)
        var times: [Double] = []
        times.reserveCapacity(100_000)
        func time(_ text: String, _ key: String, _ layout: InputLayout, _ previous: String?) {
            start = clock.now
            _ = fresh.suggestions(text: text, keys: key, layout: layout, previousWord: previous,
                                  context: previous.map { $0 + " " } ?? "", user: words)
            times.append(ms(clock.now - start))
        }
        time("", "", .korean, "오늘")
        let first = times[0]
        for (word, previous) in ko.prefix(1500) {
            let key = keys(word)
            for i in 1...key.count { time(compose(String(key.prefix(i))), String(key.prefix(i)), .korean, previous) }
            let (typed, _) = typo(Array(key), "ko", &random)
            time(compose(typed), typed, .korean, previous)
        }
        for (word, previous) in en.prefix(3000) {
            for i in 1...word.count { time(String(word.prefix(i)), String(word.prefix(i)), .english, previous) }
            let (typed, _) = typo(Array(word), "en", &random)
            time(typed, typed, .english, previous)
        }
        // 다음 단어: 1,000자 앞글과 이어 쓴 말 20개까지 본다.
        var nextTimes: [Double] = []
        for (list, layout) in [(ko, InputLayout.korean), (en, .english)] {
            var text = ""
            let followers = UserWords(followers: Dictionary(list.suffix(20).map { ($0.word, 3) }, uniquingKeysWith: +))
            for (word, _) in list.prefix(3000) {
                text = String((text + word + " ").suffix(1000))
                start = clock.now
                _ = fresh.suggestions(text: "", keys: "", layout: layout, previousWord: word, context: text, user: followers)
                nextTimes.append(ms(clock.now - start))
            }
        }
        nextTimes.sort()
        print(String(format: "next speed(앞글 1,000자) %d회 평균 %.3f ms, p99 %.3f ms, 최대 %.3f ms", nextTimes.count,
                     nextTimes.reduce(0, +) / Double(nextTimes.count), nextTimes[nextTimes.count * 99 / 100], nextTimes.last!))
        let long = String(repeating: "dkssud", count: 6) + "dkss"
        time(compose(long), long, .korean, nil)
        time(long, long, .english, nil)
        let sorted = times.sorted()
        print(String(format: "speed %@: init %.2f ms, 첫 호출 %.2f ms, %d회 평균 %.3f ms, p99 %.3f ms, 최대 %.3f ms, 40키 %.3f/%.3f ms, 메모리 +%.2f MB",
                     label, initTime, first, times.count, times.reduce(0, +) / Double(times.count), sorted[sorted.count * 99 / 100], sorted.last!,
                     times[times.count - 2], times[times.count - 1], footprint() - before))
    }
case "demo":
    for line in try String(contentsOfFile: arguments[2], encoding: .utf8).split(separator: "\n") {
        let tokens = line.split(separator: " ").map(String.init)
        let language = tokens[0].first!.isASCII ? "en" : "ko"
        var previous: String?, before = "", cells: [String] = []
        for word in tokens {
            let key = language == "ko" ? keys(word) : word
            let start = ask("", "", language, previous, context: before).candidates
            let n = max(1, key.count / 2)
            let prefix = String(key.prefix(n))
            let text = language == "ko" ? compose(prefix) : prefix
            let middle = ask(text, prefix, language, previous).candidates
            let end = ask(word, key, language, previous)
            cells.append("\(word): 다음[\(start.joined(separator: ","))] \(text)→[\(middle.joined(separator: ","))]" + (end.autoReplacement.map { " 자동:\($0)" } ?? ""))
            previous = word
            before += word + " "
        }
        print("- " + cells.joined(separator: " | "))
    }
default:
    // 두 패키지가 같은 스페이스에 걸릴 때: 다른 자판으로 친 것을 고치는지.
    let ko = try String(contentsOfFile: arguments[2], encoding: .utf8).split(separator: "\n").map { String($0.split(separator: "\t")[1]) }
    let en = try String(contentsOfFile: arguments[3], encoding: .utf8).split(separator: "\n").map(String.init)
    let a = ko.filter { ask($0, $0, "en", nil).autoReplacement != nil }
    let b = en.filter { ask(compose($0), $0, "ko", nil).autoReplacement != nil }
    print("cross: 한국어 키를 영문 자판에서 자동 교정 \(rate(a.count, ko.count)) | 영어를 한글 자판에서 \(rate(b.count, en.count))")
}
print("   [불변식 위반 \(violations)/\(checked)]")
