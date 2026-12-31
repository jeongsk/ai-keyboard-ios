import Testing
@testable import KeyboardCore

/// 키 고르기에 쓰는 문맥: 커서 앞 지금 낱말에 들어간 키.
@MainActor
private func session(_ field: SlowField, _ layout: InputLayout = .korean, doubleTap: Bool = false) -> InputSession {
    var now = 0.0
    let session = InputSession(client: field, now: { now += 0.02; return now })
    session.layout = layout
    session.doubleTapEnabled = doubleTap
    return session
}

@MainActor
private func type(_ keys: String, into session: InputSession) {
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

@MainActor
@Test func theWordIsReadAsTypedKeys() {
    let field = SlowField()
    let input = session(field)
    #expect(input.keysBeforeCaret == "")
    type("dkssud", into: input)
    #expect(field.text == "안녕")
    #expect(input.keysBeforeCaret == "dkssud")
    type(" ", into: input)
    #expect(input.keysBeforeCaret == "")
    type("gk", into: input)
    #expect(input.keysBeforeCaret == "gk")
}

@MainActor
@Test(arguments: [("ghk", "화", "ghk"), ("ekfr", "닭", "ekfr"), ("Rkc", "깣", "rkc"), ("dhO", "옞", nil), ("zzz", "ㅋㅋㅋ", "zzz")])
func compoundsAndShiftedKeys(keys: String, text: String, expected: String?) {
    let field = SlowField()
    let input = session(field)
    type(keys, into: input)
    if let expected {
        #expect(field.text == text)
        #expect(input.keysBeforeCaret == expected)
    } else {
        #expect(input.keysBeforeCaret == "dho")
    }
}

@MainActor
@Test func aDoubleTappedConsonantIsOneKey() {
    let field = SlowField()
    let input = session(field, doubleTap: true)
    type("rrk", into: input)
    #expect(field.text == "까")
    #expect(input.keysBeforeCaret == "rk")
}

@MainActor
@Test func deletingShortensTheWord() {
    let field = SlowField()
    let input = session(field)
    type("dkssud<", into: input)
    #expect(input.keysBeforeCaret == "dkssu")
    type("<<<<<", into: input)
    #expect(field.text == "")
    #expect(input.keysBeforeCaret == "")
}

@MainActor
@Test func movingTheCaretReadsTheNewWord() {
    let field = SlowField()
    var now = 0.0
    let input = InputSession(client: field, now: { now })
    input.layout = .english
    for key in "hello" { input.type(letter: key) }
    field.replace("hel")
    input.textDidChange()
    #expect(input.keysBeforeCaret == "hel")
    // 보내기 등으로 한참 뒤에 비워지면 낱말 첫머리다.
    now += 10
    field.replace("")
    input.textDidChange()
    #expect(input.keysBeforeCaret == "")
}

@MainActor
@Test func textChangedByTheAppIsRead() {
    let field = SlowField()
    let input = session(field, .english)
    type("teh", into: input)
    field.replace("The")
    #expect(input.keysBeforeCaret == "the")
}

@MainActor
@Test func punctuationStartsAWordAndOtherScriptsAreUnknown() {
    let field = SlowField("좋아.")
    #expect(session(field).keysBeforeCaret == "")
    #expect(session(SlowField("(안")).keysBeforeCaret == "dks")
    #expect(session(SlowField("iPhone")).keysBeforeCaret == nil)
    #expect(session(SlowField("3")).keysBeforeCaret == nil)
    #expect(session(SlowField("안녕"), .english).keysBeforeCaret == nil)
    #expect(session(SlowField("don't"), .english).keysBeforeCaret == nil)
}

@MainActor
@Test func aFieldThatHidesItsTextIsUnknown() {
    let field = SlowField(hidesContext: true)
    let input = session(field, .english)
    type("th", into: input)
    #expect(input.keysBeforeCaret == nil)
    // 줄을 바꾼 뒤 비워 주는 칸은 낱말 첫머리다.
    type("\n", into: input)
    #expect(input.keysBeforeCaret == "")
}
