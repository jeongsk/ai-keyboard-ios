import Foundation
import Testing
@testable import KeyboardCore

@MainActor
private final class Field: TextClient {
    var text: String
    var after = ""
    var hidesContext = false
    init(_ text: String = "") { self.text = text }
    func insertText(_ s: String) { text += s }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
    var contextBefore: String? { hidesContext ? nil : text }
    var contextAfter: String? { after }
}

@MainActor
private struct Rig {
    let field: Field
    let session: InputSession
    private(set) var words = Words()
    final class Words { var list: [String] = [] }

    init(_ layout: InputLayout = .english, text: String = "") {
        field = Field(text)
        session = InputSession(client: field)
        session.layout = layout
        session.converter = { keys, typedOn, _ in keys == "dkssud" && typedOn == .english ? "안녕" : nil }
        session.onWord = { [words] in words.list.append($0) }
        session.onRetractWord = { [words] word in words.list.removeAll { $0 == word } }
    }

    func type(_ keys: String) {
        for key in keys {
            switch key {
            case " ": session.space()
            case "<": session.backspace()
            case _ where key.isLetter: session.type(letter: key)
            default: session.type(symbol: String(key))
            }
        }
    }

    /// 배경 계산이 지금 단어에 대해 끝난 것처럼.
    func finish(_ replacement: String) { session.setCorrection(replacement, for: session.suggestionWord!) }
}

@MainActor @Test func correctionAppliesOnlyWithLatestResult() {
    let rig = Rig()
    rig.type("teh")
    rig.finish("the")
    #expect(rig.session.pendingReplacement == "the")
    rig.type(" ")
    #expect(rig.field.text == "the ")
    rig.type("<")
    #expect(rig.field.text == "teh ")
    #expect(rig.session.exceptions == ["teh"])

    // 늦게 온 옛 결과는 쓰지 않고, 결과 없이 친 스페이스는 그대로다. 뒤늦게 와도 소급하지 않는다.
    let late = Rig()
    late.type("te")
    let old = late.session.suggestionWord!
    late.type("h")
    late.session.setCorrection("the", for: old)
    #expect(late.session.pendingReplacement == nil)
    let current = late.session.suggestionWord!
    late.type(" ")
    late.session.setCorrection("the", for: current)
    #expect(late.field.text == "teh ")
}

@MainActor @Test func priorityIsShortcutThenConversionThenCorrection() {
    let rig = Rig()
    rig.session.shortcuts = ["dkssud": "줄임"]
    rig.type("dkssud")
    rig.finish("교정")
    #expect(rig.session.pendingReplacement == "줄임")
    rig.session.shortcuts = [:]
    #expect(rig.session.pendingReplacement == "안녕")
    rig.session.conversionEnabled = false
    #expect(rig.session.pendingReplacement == "교정")
    rig.session.correctionEnabled = false
    #expect(rig.session.pendingReplacement == nil)
}

@MainActor @Test func koreanShortcut() {
    let rig = Rig(.korean)
    rig.session.shortcuts = ["ㅈㅅ": "죄송합니다"]
    rig.type("wt ")
    #expect(rig.field.text == "죄송합니다 ")
    rig.type("<")
    #expect(rig.field.text == "ㅈㅅ ")
}

@MainActor @Test(arguments: ["안녕", "과일", "웨딩", "닭발", "값", "까치", "썼다", "의자", "ㅋㅋ", "ㅘ"])
func userWordKeysComposeBackToTheWord(word: String) {
    let rig = Rig(.korean)
    rig.session.converter = nil
    rig.type(Dubeolsik.keys(for: word)!)
    #expect(rig.field.text == word)
}

@MainActor @Test func userWordConvertsWithoutDetector() {
    let rig = Rig()
    rig.session.converter = nil
    rig.session.userWords = ["또박"]
    rig.type(Dubeolsik.keys(for: "또박")! + " ")
    #expect(rig.field.text == "또박 ")
}

@MainActor @Test func keepTypedSkipsReplacementOnce() {
    let rig = Rig()
    rig.type("dkssud")
    rig.session.keepTyped()
    #expect(rig.field.text == "dkssud ")
    #expect(rig.session.exceptions.isEmpty)
    rig.type("dkssud ")
    #expect(rig.field.text == "dkssud 안녕 ")
}

@MainActor @Test func candidateThenPunctuationAndSpace() {
    let rig = Rig()
    rig.type("hel")
    rig.session.accept("hello")
    #expect(rig.field.text == "hello ")
    rig.type(".")
    #expect(rig.field.text == "hello.")

    let spaced = Rig()
    spaced.session.accept("hello")
    spaced.type(" ")
    #expect(spaced.field.text == "hello ")
    spaced.type(" ")
    #expect(spaced.field.text == "hello. ")

    // 직접 친 띄어쓰기는 그대로 둔다.
    let typed = Rig()
    typed.type("a .")
    #expect(typed.field.text == "a .")
}

@MainActor @Test func candidateNeverDeletesWithoutContext() {
    let rig = Rig()
    rig.type("hel")
    rig.field.hidesContext = true
    rig.session.accept("hello")
    #expect(rig.field.text == "hel")
}

@MainActor @Test func noSuggestionsInsideAWord() {
    let rig = Rig(.english, text: "ab")
    #expect(rig.session.suggestionWord == nil)
    let after = Rig()
    after.field.after = "cd"
    after.type("teh")
    #expect(after.session.suggestionWord == nil)
}

@MainActor @Test func previousWordForNextSuggestion() {
    let rig = Rig()
    rig.type("good ")
    #expect(rig.session.suggestionWord?.previous == "good")
    rig.type("day. ")
    #expect(rig.session.suggestionWord?.previous == nil)
}

@MainActor @Test func deletesWholeWords() {
    let rig = Rig(.english, text: "one two three ")
    rig.session.deleteWord()
    #expect(rig.field.text == "one two ")
    rig.session.deleteWord()
    #expect(rig.field.text == "one ")
    rig.field.hidesContext = true
    rig.session.deleteWord()
    #expect(rig.field.text == "one")
}

@MainActor @Test func reportsFinishedWordsAndRetractsUndone() {
    let rig = Rig()
    rig.type("abc 12 x@y ")
    #expect(rig.words.list == ["abc"])
    rig.type("dkssud <")
    #expect(rig.words.list == ["abc", "dkssud"])
}

@MainActor @Test(arguments: [("안되요", "안 돼요"), ("할께요", "할게요")])
func replacementWithSpacesUndoesExactly(typed: String, fixed: String) {
    let rig = Rig(.korean, text: "네 ")
    rig.type(Dubeolsik.keys(for: typed)!)
    rig.finish(fixed)
    rig.type(" ")
    #expect(rig.field.text == "네 \(fixed) ")
    rig.type("<")
    #expect(rig.field.text == "네 \(typed) ")
}

@MainActor @Test func detectorWinsOverAutoReplacement() {
    let rig = Rig()
    rig.type("dkssud")
    rig.finish("다른 것")
    rig.type(" ")
    #expect(rig.field.text == "안녕 ")
}

@MainActor @Test func autoCapitalizedWordIsQueriedLowercaseAndRestored() {
    let rig = Rig()
    rig.session.type(letter: "T", autoCapitalized: true)
    rig.type("eh")
    let word = rig.session.suggestionWord!
    #expect(word.query == "teh" && word.keys == "teh")
    rig.session.setCorrection(word.restore("the"), for: word)
    rig.type(" ")
    #expect(rig.field.text == "The ")
    rig.type("<")
    #expect(rig.field.text == "Teh ")

    // 직접 shift를 누른 대문자는 그대로 넘긴다.
    let manual = Rig()
    manual.type("Teh")
    #expect(manual.session.suggestionWord!.query == "Teh")
}

// MARK: - 저장

private final class Switch: @unchecked Sendable { var on = false }

private func temporaryStore(_ learning: Switch) throws -> (UserStore, URL) {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return (UserStore(directory: directory, isLearningEnabled: { learning.on }), directory)
}

private func contents(_ directory: URL) throws -> [String: String] {
    var result: [String: String] = [:]
    for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
        result[name] = String(decoding: try Data(contentsOf: directory.appending(path: name)), as: UTF8.self)
    }
    return result
}

@Test func nothingIsWrittenWhileLearningIsOff() throws {
    let learning = Switch()
    let (store, directory) = try temporaryStore(learning)
    store.record("비밀단어")
    store.retract("비밀단어")
    #expect(try contents(directory).isEmpty)

    // 양성 대조: 켜면 같은 확인이 찾아낸다.
    learning.on = true
    store.record("비밀단어")
    #expect(try contents(directory)["learned-words.json"]?.contains("비밀단어") == true)

    // 다시 끄면(저장소를 새로 만들지 않아도) 더 쓰지 않는다.
    learning.on = false
    store.record("다른단어")
    #expect(try contents(directory).values.allSatisfy { !$0.contains("다른단어") })
}

@Test func learnsOnlyPlainWordsAndRespectsLimit() throws {
    let learning = Switch()
    learning.on = true
    let (store, _) = try temporaryStore(learning)
    for word in ["a", "ab1", "a@b", "don't", "두 단어", String(repeating: "가", count: 31)] { store.record(word) }
    #expect(store.learned.isEmpty)
    store.record("자주")
    store.record("자주")
    #expect(store.learned == ["자주": 2])

    var many = [String: Int]()
    for index in 0..<UserStore.learnedLimit { many["w\(index)"] = 2 }
    many["드묾"] = 1
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try JSONEncoder().encode(many).write(to: directory.appending(path: "learned-words.json"))
    let full = UserStore(directory: directory, isLearningEnabled: { true })
    full.record("새말")
    #expect(full.learned.count == UserStore.learnedLimit)
    #expect(full.learned["새말"] == 1 && full.learned["드묾"] == nil)
}

@Test func deletedWordsDoNotComeBack() throws {
    let learning = Switch()
    learning.on = true
    let (keyboard, directory) = try temporaryStore(learning)
    let app = UserStore(directory: directory, isLearningEnabled: { true })
    keyboard.record("하나")
    keyboard.record("둘째")
    app.removeLearned("하나")
    keyboard.record("셋째")
    #expect(keyboard.learned == ["둘째": 1, "셋째": 1])
    app.removeAllLearned()
    keyboard.record("넷째")
    #expect(keyboard.learned == ["넷째": 1])
}
