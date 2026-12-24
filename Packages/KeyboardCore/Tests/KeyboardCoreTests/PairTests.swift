import Foundation
import Testing
@testable import KeyboardCore

@MainActor
private final class Field: TextClient {
    var text: String
    init(_ text: String) { self.text = text }
    func insertText(_ s: String) { text += s }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
    var contextBefore: String? { text }
    var contextAfter: String? { nil }
}

/// 영문 자판에서 친 글이 남긴 조합("앞 뒤").
@MainActor
private final class Rig {
    let field: Field
    let session: InputSession
    var pairs: [String] = []

    init(_ text: String = "") {
        field = Field(text)
        session = InputSession(client: field)
        session.layout = .english
        session.converter = { keys, _, _ in keys == "dkssud" ? "안녕" : nil }
        session.onPair = { [unowned self] in pairs.append("\($0) \($1)") }
        session.onRetractPair = { [unowned self] a, b in
            if let i = pairs.lastIndex(of: "\(a) \(b)") { pairs.remove(at: i) }
        }
    }

    func type(_ keys: String) {
        for key in keys {
            switch key {
            case " ": session.space()
            case "<": session.backspace()
            case "\n": session.newline()
            case _ where key.isLetter: session.type(letter: key)
            default: session.type(symbol: String(key))
            }
        }
    }
}

@MainActor @Test(arguments: [
    ("we eat rice ", ["we eat", "eat rice"]),
    ("yes, we ", ["yes we"]),
    ("we eat. now go ", ["we eat", "now go"]),
    ("we eat? now ", ["we eat"]),
    ("we eat  now ", ["we eat"]),  // 스페이스 두 번은 마침표
    ("we\neat ", []),
    ("we a1 eat ", []),
    ("we (x) eat ", []),
    ("we <<<<<go ", []),
])
func pairsWithinSentence(keys: String, expected: [String]) {
    let rig = Rig()
    rig.type(keys)
    #expect(rig.pairs == expected)
}

@MainActor @Test func textAlreadyInFieldIsNotPaired() {
    let rig = Rig("secret ")
    rig.type("word ")
    #expect(rig.pairs.isEmpty)
    rig.session.reset()
    rig.type("next ")
    #expect(rig.pairs.isEmpty)
    // 밖에서 글이 바뀌어도 끊긴다.
    rig.type("one ")
    rig.field.text = "other "
    rig.type("two ")
    #expect(rig.pairs == ["next one"])
}

@MainActor @Test func acceptedCandidatesPairAndUndoReplaces() {
    let rig = Rig()
    rig.session.accept("good")
    rig.session.accept("morning")
    rig.type("to")
    rig.session.accept("today")
    #expect(rig.pairs == ["good morning", "morning today"])

    let undo = Rig()
    undo.type("we dkssud ")
    #expect(undo.pairs == ["we 안녕"])
    undo.type("<")
    #expect(undo.pairs == ["we dkssud"])
    undo.type("go ")
    #expect(undo.pairs == ["we dkssud", "dkssud go"])

    // 지우기를 밀기로 바꾸면 되돌리기도 무른다.
    let swipe = Rig()
    swipe.type("we dkssud ")
    swipe.session.pressDelete()
    swipe.session.revertPressDelete()
    #expect(swipe.pairs == ["we 안녕"])
}

/// 슬라이드 단어가 낀 자리는 조합으로 배우지 않는다. 앞 단어가 슬라이드 단어의 끝과 같아도 마찬가지다.
@MainActor @Test func slidWordsAreNotPaired() {
    let slid = Rig()
    slid.session.layout = .korean
    slid.type("gkek ")  // 하다
    slid.session.insertSlide("말하다")
    slid.type("rmfo ")  // 그래
    #expect(slid.field.text == "하다 말하다 그래 ")
    #expect(slid.pairs.isEmpty)

    let replaced = Rig()
    replaced.type("do ")
    replaced.session.insertSlide("undo")
    #expect(replaced.session.replaceSlide(with: "redo"))
    replaced.type("it ")
    #expect(replaced.pairs.isEmpty)

    let undone = Rig()
    undone.type("we ")
    undone.session.insertSlide("eat")
    undone.type("<go ")
    #expect(undone.field.text == "we go ")
    #expect(undone.pairs.isEmpty)

    // 누르며 되돌린 슬라이드를 밀기로 무른다.
    let restored = Rig()
    restored.type("do ")
    restored.session.insertSlide("undo")
    restored.session.pressDelete()
    restored.session.revertPressDelete()
    #expect(restored.session.slideWord == "undo")
    restored.type("it ")
    #expect(restored.pairs.isEmpty)

    // 치던 단어까지는 배우고, 슬라이드 뒤에 이어 친 두 단어도 배운다.
    let around = Rig()
    around.type("we eat")
    around.session.insertSlide("rice")
    around.type("very good ")
    #expect(around.pairs == ["we eat", "very good"])
}

@MainActor @Test func contextIsOnlyGivenBetweenWords() {
    let rig = Rig("We eat. ")
    #expect(rig.session.suggestionWord?.context == "We eat. ")
    rig.type("a")
    #expect(rig.session.suggestionWord?.context == "")
}

@Test func pairsNeedRepeatsAndForget() {
    var pairs = LearnedPairs()
    pairs.record("점심은", "회사에서")
    #expect(pairs.followers(of: "점심은").isEmpty)
    pairs.record("점심은", "회사에서")
    #expect(pairs.followers(of: "점심은") == ["회사에서": 2])
    pairs.retract("점심은", "회사에서")
    #expect(pairs.followers(of: "점심은").isEmpty)
    pairs.retract("점심은", "회사에서")
    #expect(pairs.count == 0)

    // 숫자·기호가 섞인 말과 한 글자는 배우지 않는다.
    for word in ["a1", "a@b", "나", "010"] { pairs.record("점심은", word); pairs.record(word, "점심은") }
    #expect(pairs.count == 0)

    pairs.record("Good", "Morning")
    pairs.record("morning", "coffee")
    pairs.record("some", "tea")
    pairs.remove(containing: "morning")
    #expect(pairs.count == 1)
}

@Test func pairsDropRareAndOldFirst() {
    var pairs = LearnedPairs()
    let names = (0..<80).map { "가" + String(Unicode.Scalar(0xAC01 + $0)!) }
    func add(_ i: Int) { pairs.record(names[i / 80], names[i % 80]) }
    for _ in 0..<3 { add(0) }
    for i in 1...LearnedPairs.limit { add(i) }
    #expect(pairs.count <= LearnedPairs.limit)
    #expect(pairs.followers(of: names[0])[names[0]] == 3)
    // 마지막에 배운 것은 남아 한 번 더 치면 쓰이고, 가장 오래된 한 번짜리는 버려졌다.
    add(LearnedPairs.limit)
    #expect(pairs.followers(of: names[LearnedPairs.limit / 80])[names[LearnedPairs.limit % 80]] == 2)
    add(1)
    #expect(pairs.followers(of: names[0])[names[1]] == nil)
}

@Test func storeFollowsSwitchAndDeletesPairs() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "learned-pairs.json")

    let off = UserStore(directory: directory) { false }
    off.recordPair("점심은", "회사에서")
    #expect(!FileManager.default.fileExists(atPath: file.path))

    let store = UserStore(directory: directory) { true }
    for _ in 0..<2 { store.recordPair("점심은", "회사에서") }
    store.recordPair("회사에서", "먹자")
    store.recordPair("내일", "보자")
    #expect(store.pairs.followers(of: "점심은") == ["회사에서": 2])
    store.removeLearned("회사에서")
    #expect(store.pairs.count == 1)
    store.removeAllLearned()
    #expect(!FileManager.default.fileExists(atPath: file.path))
}
