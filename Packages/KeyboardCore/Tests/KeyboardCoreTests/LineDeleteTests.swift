import Testing
@testable import KeyboardCore

@MainActor
private final class Field: TextClient {
    var text: String
    var history: [String]
    var lag = 0
    var hidesContext = false
    /// 문맥을 뒤에서 이만큼만 준다.
    var limit = Int.max
    init(_ text: String) { self.text = text; history = [text] }
    func insertText(_ s: String) { text += s; history.append(text) }
    func deleteBackward() { if !text.isEmpty { text.removeLast() }; history.append(text) }
    var contextBefore: String? { hidesContext ? nil : String(history[max(0, history.count - 1 - lag)].suffix(limit)) }
    var contextAfter: String? { nil }
}

@MainActor
private func session(_ field: Field) -> InputSession {
    let session = InputSession(client: field)
    session.layout = .korean
    return session
}

/// 지우기를 누른 채 밀어서 놓는 것과 같은 순서.
@MainActor
private func swipe(_ session: InputSession, commit: Bool = true) {
    session.pressDelete()
    #expect(session.canSwipeDelete)
    session.revertPressDelete()
    if commit { session.deleteLine() }
}

@MainActor @Test(arguments: [
    ("첫 줄\n둘째 줄", "첫 줄\n"),
    ("한 줄뿐", ""),
    ("첫 줄\n", "첫 줄"),          // 줄 맨 앞: 줄바꿈 하나만
    ("a\n\n", "a\n"),
    ("a\n👨‍👩‍👧 가족 🇰🇷", "a\n"),
])
func deletesToPreviousNewlineAndRestores(before: String, after: String) {
    let field = Field(before)
    let session = session(field)
    swipe(session)
    #expect(field.text == after)
    session.restoreDeletedLine()
    #expect(field.text == before)
    #expect(session.deletedLine == nil)
}

@MainActor @Test func cancelPutsTheFirstDeletionBack() {
    for text in ["첫 줄\n둘째", "a\n", "가족 👨‍👩‍👧"] {
        let field = Field(text)
        swipe(session(field), commit: false)
        #expect(field.text == text)
    }
    // 조합 중이던 글자도 그대로 이어진다.
    let field = Field("")
    let typing = session(field)
    for key in "dkssud" { typing.type(letter: key) }
    swipe(typing, commit: false)
    #expect(field.text == "안녕")
    typing.backspace()
    #expect(field.text == "안녀")
}

@MainActor @Test func cancelAfterUndoingAConversionKeepsIt() {
    let field = Field("")
    let session = session(field)
    var removed: [String] = []
    session.layout = .english
    session.converter = { keys, _, _ in keys == "dkssud" ? "안녕" : nil }
    session.onExceptionRemoved = { removed.append($0) }
    for key in "dkssud" { session.type(letter: key) }
    session.space()
    swipe(session, commit: false)
    #expect(field.text == "안녕 ")
    #expect(session.exceptions.isEmpty && removed == ["dkssud"])
    session.backspace()
    #expect(field.text == "dkssud ")
}

@MainActor @Test func nothingWithoutContextOrWithSelection() {
    let field = Field("첫 줄")
    field.hidesContext = true
    let blind = session(field)
    blind.pressDelete()
    #expect(!blind.canSwipeDelete)
    blind.deleteLine()
    #expect(field.text == "첫 ")
    #expect(blind.deletedLine == nil)

    let selected = session(Field("abc"))
    selected.pressDelete(hasSelection: true)
    #expect(!selected.canSwipeDelete)
}

@MainActor @Test(arguments: [1, 2, 4])
func worksWithLateContext(lag: Int) {
    let field = Field("첫 줄\n")
    field.lag = lag
    let session = session(field)
    for key in "dkssud" { session.type(letter: key) }
    swipe(session)
    #expect(field.text == "첫 줄\n")
    session.restoreDeletedLine()
    #expect(field.text == "첫 줄\n안녕")
}

@MainActor @Test func truncatedContextDeletesOnlyWhatWasRead() {
    let field = Field("앞부분 뒷부분")
    field.limit = 3
    let session = session(field)
    swipe(session)
    #expect(field.text == "앞부분 ")
}

@MainActor @Test func nextKeyDropsRestore() {
    for key in ["letter", "delete", "space"] {
        let field = Field("a\nbc")
        let session = session(field)
        swipe(session)
        switch key {
        case "letter": session.type(letter: "r")
        case "delete": session.pressDelete()
        default: session.space()
        }
        #expect(session.deletedLine == nil, "\(key)")
    }
}
