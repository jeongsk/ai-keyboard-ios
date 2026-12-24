import Foundation
import Suggester

/// 글을 처음부터 치면서 낱말마다 다음 단어 추천에 있었는지 센다. 영어는 대소문자를 가리지 않는다.
struct NextSpot {
    /// 앱이 보는 커서 앞 글(최대 1,000자, InputSession.predictionContext).
    let context: String
    let answer: String
    let startsSentence: Bool
}

/// 파일의 한 줄이 이어지는 글 하나. 낱말이 아닌 토큰(숫자·기호 섞임)은 맞힐 대상에서 뺀다.
func nextSpots(_ path: String, _ language: String) throws -> [[NextSpot]] {
    try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").map { line in
        let text = line.replacing("\\n", with: "\n").replacing("’", with: "'")
        var spots: [NextSpot] = [], at = text.startIndex, starts = true
        while at < text.endIndex {
            if text[at].isWhitespace {
                if text[at].isNewline { starts = true }
                at = text.index(after: at)
                continue
            }
            let end = text[at...].firstIndex(where: \.isWhitespace) ?? text.endIndex
            let raw = text[at..<end]
            let word = String(raw).trimmingCharacters(in: .alphanumerics.inverted)
            let ok = language == "ko"
                ? word.unicodeScalars.allSatisfy { (0xAC00...0xD7A3).contains($0.value) }
                : word.wholeMatch(of: /[A-Za-z]+('[A-Za-z]+)*/) != nil
            if ok, !word.isEmpty {
                spots.append(NextSpot(context: String(text[..<at].suffix(Int(ProcessInfo.processInfo.environment["WINDOW"] ?? "300")!)), answer: word, startsSentence: starts))
            }
            starts = raw.last.map { ".?!…".contains($0) } ?? false
            at = end
        }
        return spots
    }
}

/// InputSession.previousWord와 같은 규칙.
func previousWord(_ context: String) -> String? {
    guard context.last?.isWhitespace == true else { return nil }
    let trimmed = context.reversed().drop { $0 == " " }
    guard let last = trimmed.first, !".?!\n".contains(last) else { return nil }
    let word = trimmed.prefix { !$0.isWhitespace }.reversed().filter { $0.isLetter || $0 == "'" }
    return word.isEmpty ? nil : String(word)
}

func currentSentence(_ context: String) -> String {
    let end = context.indices.last { i in
        context[i].isNewline || (context[i].isWhitespace && i > context.startIndex && ".?!…".contains(context[context.index(before: i)]))
    }
    return end.map { String(context[context.index(after: $0)...]) } ?? context
}

struct NextTally {
    var n = 0, first = 0, three = 0
    mutating func add(_ candidates: [String], _ answer: String) {
        n += 1
        if candidates.first?.lowercased() == answer.lowercased() { first += 1 }
        if candidates.contains(where: { $0.lowercased() == answer.lowercased() }) { three += 1 }
    }
    var text: String { String(format: "%5.1f%% /%5.1f%%", Double(first) * 100 / Double(max(n, 1)), Double(three) * 100 / Double(max(n, 1))) }
}

func measureNext(_ path: String, _ language: String) throws {
    // NOPREV=1이면 이전 문장을 빼고 지금 문장만 넘긴다.
    let sentenceOnly = ProcessInfo.processInfo.environment["NOPREV"] != nil
    var all = NextTally(), start = NextTally(), middle = NextTally()
    for spot in try nextSpots(path, language).joined() {
        let found = ask("", "", language, previousWord(spot.context), context: sentenceOnly ? currentSentence(spot.context) : spot.context).candidates
        all.add(found, spot.answer)
        if spot.startsSentence { start.add(found, spot.answer) } else { middle.add(found, spot.answer) }
    }
    let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    print("\(name) \(all.n)곳: 전체 \(all.text) | 문장 가운데 \(middle.text) | 첫 단어 \(start.text)")
}

/// 사용자 학습 모의: 앞 절반의 글을 한 사람이 친 것으로 보고 단어 조합을 배운 뒤, 뒤 절반에서 전후를 잰다.
/// 저장 규칙은 앱과 같다: 두 글자 이상 낱말끼리, 두 번 이상 나온 조합만 쓴다(UserStore, LearnedPairs).
func measureLearning(_ path: String, _ language: String) throws {
    let documents = try nextSpots(path, language)
    var pairs: [String: [String: Int]] = [:]
    for spot in documents.prefix(documents.count / 2).joined() {
        guard let previous = previousWord(spot.context), previous.count >= 2, spot.answer.count >= 2,
              previous.allSatisfy(\.isLetter), spot.answer.allSatisfy(\.isLetter) else { continue }
        pairs[previous.lowercased(), default: [:]][spot.answer, default: 0] += 1
    }
    let used = pairs.mapValues { $0.filter { $0.value >= 2 } }
    var before = NextTally(), after = NextTally()
    for spot in documents.dropFirst(documents.count / 2).joined() {
        let previous = previousWord(spot.context)
        before.add(ask("", "", language, previous, context: spot.context).candidates, spot.answer)
        let user = UserWords(followers: previous.flatMap { used[$0.lowercased()] } ?? [:])
        after.add(ask("", "", language, previous, user, context: spot.context).candidates, spot.answer)
    }
    let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    print("\(name) \(after.n)곳, 배운 조합 \(pairs.values.map(\.count).reduce(0, +)) 중 \(used.values.map(\.count).reduce(0, +))개 사용: 학습 전 \(before.text) → 후 \(after.text)")
}
