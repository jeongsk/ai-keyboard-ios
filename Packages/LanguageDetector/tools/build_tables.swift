// Araso의 텍스트 데이터에서 mmap용 바이너리 표를 만든다.
//   swift tools/build_tables.swift <araso>/Sources/ArasoCore <FrequencyWords>/ko_full.txt Sources/LanguageDetector/Data
// 파일 형식은 Sources/LanguageDetector/Tables.swift 참고.
import Foundation

let source = URL(fileURLWithPath: CommandLine.arguments[1])
let subtitles = URL(fileURLWithPath: CommandLine.arguments[2])
let output = URL(fileURLWithPath: CommandLine.arguments[3])

func read(_ name: String) -> String { try! String(contentsOf: source.appendingPathComponent(name), encoding: .utf8) }
func lines(_ name: String) -> [Substring] { read(name).split(whereSeparator: \.isNewline) }

/// Swift 원본에서 `marker` 다음의 """ 블록을 읽는다.
func block(_ file: String, _ marker: String) -> [String] {
    let text = read(file)
    let start = text.range(of: marker)!.upperBound
    let open = text.range(of: "\"\"\"", range: start..<text.endIndex)!.upperBound
    let close = text.range(of: "\"\"\"", range: open..<text.endIndex)!.lowerBound
    return text[open..<close].split(whereSeparator: \.isWhitespace).map(String.init)
}

extension Data {
    mutating func put<T: FixedWidthInteger>(_ v: T) { Swift.withUnsafeBytes(of: v.littleEndian) { append(contentsOf: $0) } }
}

/// 키 길이별로 묶어 정렬한 고정 폭 표.
func writeTable(_ name: String, _ entries: [[UInt8]: [UInt8]], valueSize: Int) {
    let groups = Dictionary(grouping: entries, by: { $0.key.count }).sorted { $0.key < $1.key }
    var head = Data(), body = Data()
    head.put(UInt32(groups.count))
    let headSize = 4 + groups.count * 12
    for (length, rows) in groups {
        head.put(UInt32(length)); head.put(UInt32(rows.count)); head.put(UInt32(headSize + body.count))
        for row in rows.sorted(by: { $0.key.lexicographicallyPrecedes($1.key) }) {
            precondition(row.value.count == valueSize)
            body.append(contentsOf: row.key); body.append(contentsOf: row.value)
        }
    }
    try! (head + body).write(to: output.appendingPathComponent(name))
}

func utf16BE(_ s: String) -> [UInt8] { s.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] } }

// MARK: 영어 (EnglishModel.swift의 normalized()와 같은 규칙)

let shortWords = Set(block("EnglishModel.swift", "static let shortWords"))
let everyday = Set(block("EnglishModel.swift", "static let everydayTechWords"))
let commonWords = block("EnglishModel.swift", "public static let commonWords")
let contractions: Set<String> = ["it's", "let's", "that's", "what's", "who's", "where's", "there's", "here's", "how's", "he's", "she's", "one's"]
let (commonLevel, extraLevel, knownLevel) = (20, 35, 50)

var listed: [String: Int] = [:]
for line in lines("Data/english_words.txt") {
    let parts = line.split(separator: "\t")
    if parts.count == 2, let level = Int(parts[1]) { listed[String(parts[0])] = level }
}
var merged = listed
for word in commonWords {
    let w = word.lowercased()
    let target = everyday.contains(w) ? commonLevel : extraLevel
    merged[w] = min(merged[w] ?? target, target)
}

func normalized(_ raw: [String: Int]) -> [String: Int] {
    var levels: [String: Int] = [:]
    for (rawWord, level) in raw {
        let lower = rawWord.lowercased()
        if lower.contains("'") {
            let stripped = lower.filter { $0 != "'" }
            guard !stripped.isEmpty, stripped.allSatisfy({ $0.isASCII && $0.isLetter }) else { continue }
            let value = (!lower.hasSuffix("'s") || contractions.contains(lower)) ? level : max(level, knownLevel)
            if stripped.count > 2 || shortWords.contains(stripped) { levels[stripped] = min(levels[stripped] ?? value, value) }
        } else {
            guard !lower.isEmpty, lower.allSatisfy({ $0.isASCII && $0.isLetter }) else { continue }
            if lower.count > 2 || shortWords.contains(lower) { levels[lower] = min(levels[lower] ?? level, level) }
        }
    }
    return levels
}

let levels = normalized(merged), stemLevels = normalized(listed)
var english: [[UInt8]: [UInt8]] = [:]
for word in Set(levels.keys).union(stemLevels.keys) {
    english[Array(word.utf8)] = [UInt8(levels[word] ?? 0), UInt8(stemLevels[word] ?? 0)]
}
writeTable("english.bin", english, valueSize: 2)

var acronyms: [[UInt8]: [UInt8]] = [:]
for word in lines("Data/english_acronyms.txt") { acronyms[Array(word.utf8)] = [] }
writeTable("acronyms.bin", acronyms, valueSize: 0)

// 글자 3·4-gram 횟수. 순서: tri(27³), triContexts(27²), four(27⁴), fourContexts(27³). Float32 LE.
let n = 27
var tri = [Float](repeating: 0, count: n * n * n), triCtx = [Float](repeating: 0, count: n * n)
var four = [Float](repeating: 0, count: n * n * n * n), fourCtx = [Float](repeating: 0, count: n * n * n)
for word in lines("Data/english_spelling.txt").map({ $0.lowercased() }) + commonWords {
    let scalars = word.unicodeScalars
    guard !scalars.isEmpty, scalars.allSatisfy({ (65...90).contains($0.value) || (97...122).contains($0.value) }) else { continue }
    var a = 0, b = 0, c = 0
    for d in scalars.map({ Int($0.value) >= 97 ? Int($0.value) - 96 : Int($0.value) - 64 }) + [0] {
        let bc = b * n + c
        tri[bc * n + d] += 1; triCtx[bc] += 1
        let abc = a * n * n + bc
        four[abc * n + d] += 1; fourCtx[abc] += 1
        (a, b, c) = (b, c, d)
    }
}
var ngrams = Data()
for table in [tri, triCtx, four, fourCtx] { for v in table { ngrams.put(v.bitPattern) } }
try! ngrams.write(to: output.appendingPathComponent("ngrams.bin"))

// MARK: 한국어 (KoreanModel.swift와 같은 규칙)

var counts: [(word: String, count: Int)] = []
for line in lines("Data/korean_vocabulary.txt") {
    let parts = line.split(separator: "\t")
    if parts.count == 2, let c = Int(parts[1]) { counts.append((String(parts[0]), c)) }
}
let corpus = Set(lines("Data/korean_words.txt").compactMap { $0.split(separator: "\t").first.map(String.init) })
let vocabulary = Set(counts.filter { $0.count >= 10 }.map(\.word))
let rare = Set(counts.filter { $0.count < 10 }.map(\.word))
let frequent = Set(counts.filter { $0.count >= 50 }.map(\.word))
let loanwords = Set(block("KoreanModel.swift", "static let loanwords"))

let particles: [(String, Bool?)] = [
    ("을", true), ("은", true), ("이", true), ("과", true), ("으로", true),
    ("를", false), ("는", false), ("가", false), ("와", false),
    ("에", nil), ("의", nil), ("도", nil), ("에서", nil), ("만", nil),
]
let allWords = corpus.union(vocabulary).union(rare)
var stems = Set<String>()
for word in allWords {
    for (particle, final) in particles where word.hasSuffix(particle) {
        let stem = word.dropLast(particle.count)
        guard stem.count >= 2, let last = stem.last?.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(last) else { continue }
        let jong = (last - 0xAC00) % 28
        if particle == "으로", jong == 8 { continue }
        if final == nil || final == (jong != 0) { stems.insert(String(stem)) }
    }
}
var byParticles: [String: Set<String>] = [:]
let tense: Set<UInt32> = [1, 4, 8, 10, 13]
for word in allWords {
    for (particle, final) in particles + [("로", nil)] where word.hasSuffix(particle) && word.count == 1 + particle.count {
        let stem = String(word.dropLast(particle.count))
        guard let scalar = stem.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(scalar) else { continue }
        let offset = scalar - 0xAC00
        if tense.contains(offset / 588) { continue }
        let jong = offset % 28
        guard jong != 0 || stem == "애" else { continue }
        if particle == "으로", jong == 0 || jong == 8 { continue }
        if particle == "로", jong != 0, jong != 8 { continue }
        if let final, final != (jong != 0) { continue }
        byParticles[stem, default: []].insert(particle)
    }
}
var nouns = Set(byParticles.compactMap { $0.value.count >= 5 ? $0.key : nil })
nouns.formUnion(["행", "열", "칸", "탭", "앱", "웹", "값", "항", "절", "영"])

// 비트: 1 문장 단어, 2 자막 10회 이상, 4 자막 10회 미만, 8 자막 50회 이상, 16 외래어, 32 조사로만 나온 명사, 64 1음절 명사
var korean: [[UInt8]: [UInt8]] = [:]
for (bit, set) in [(1, corpus), (2, vocabulary), (4, rare), (8, frequent), (16, loanwords), (32, stems), (64, nouns)] {
    for word in set { korean[utf16BE(word), default: [0]][0] |= UInt8(bit) }
}
writeTable("korean.bin", korean, valueSize: 1)

// 음절: 로그확률 Float64 11,172개(없으면 NaN) 뒤에 플래그 11,172바이트(1: 목록에 있음, 2: 드문 단어에 있음), 단독 빈도.
var logP = [Double](repeating: .nan, count: 11172)
func index(_ c: Character) -> Int? {
    guard c.unicodeScalars.count == 1, let v = c.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(v) else { return nil }
    return Int(v - 0xAC00)
}
for (marker, value) in [("static let tier3", -8.0), ("static let tier2", -6.5), ("static let tier1", -5.0)] {
    for c in block("KoreanSyllables.swift", marker).joined() { if let i = index(c) { logP[i] = value } }
}
var syllables: [Character: Int] = [:]
var bigrams: [[UInt8]: [UInt8]] = [:]
for line in lines("Data/korean_syllables.txt") {
    let parts = line.split(separator: "\t")
    guard parts.count == 2, let c = Int(parts[1]) else { continue }
    if parts[0].count == 1 { syllables[parts[0].first!] = c }
    else if parts[0].count == 2 { bigrams[utf16BE(String(parts[0]))] = [c >= 10 ? 1 : 0] }
}
let total = Double(syllables.values.reduce(0, +))
for (s, c) in syllables {
    guard let i = index(s) else { continue }
    let p = log((Double(c) + 0.5) / (total + 0.5 * 11172.0))
    logP[i] = logP[i].isNaN ? p : max(logP[i], p)
}
writeTable("bigrams.bin", bigrams, valueSize: 1)
var flags = [UInt8](repeating: 0, count: 11172)
for (bit, set) in [(1, vocabulary.union(corpus)), (2, rare)] {
    for word in set { for c in word { if let i = index(c) { flags[i] |= UInt8(bit) } } }
}
var table = Data()
for v in logP { table.put(v.bitPattern) }
table.append(contentsOf: flags)
// 음절 하나가 띄어쓰기 단위로 홀로 쓰인 횟수, UInt16(65535에서 자름) 11,172개씩 두 벌: 자막, Tatoeba 문장.
// 자막에만 있는 음절은 100회 미만이면 잡음으로 보고 버린다.
func alone(_ text: String, _ separator: Character) -> [Int] {
    var counts = [Int](repeating: 0, count: 11172)
    for line in text.split(whereSeparator: \.isNewline) {
        let parts = line.split(separator: separator)
        if parts.count == 2, parts[0].count == 1, let i = index(parts[0].first!), let c = Int(parts[1]) { counts[i] = c }
    }
    return counts
}
let written = alone(read("Data/korean_words.txt"), "\t")
var spoken = alone(try! String(contentsOf: subtitles, encoding: .utf8), " ")
for i in spoken.indices where written[i] == 0 && spoken[i] < 100 { spoken[i] = 0 }
for v in spoken + written { table.put(UInt16(min(v, 65535))) }
try! table.write(to: output.appendingPathComponent("syllables.bin"))

print("english \(english.count), acronyms \(acronyms.count), korean \(korean.count), bigrams \(bigrams.count)")
