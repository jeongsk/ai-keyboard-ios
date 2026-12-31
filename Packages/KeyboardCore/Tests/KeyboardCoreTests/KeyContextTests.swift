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
private func send(_ keys: String, to session: InputSession) {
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
    send("dkssud", to: input)
    #expect(field.text == "안녕")
    #expect(input.keysBeforeCaret == "dkssud")
    send(" ", to: input)
    #expect(input.keysBeforeCaret == "")
    send("gk", to: input)
    #expect(input.keysBeforeCaret == "gk")
}

@MainActor
@Test(arguments: [("ghk", "화", "ghk"), ("ekfr", "닭", "ekfr"), ("Rkc", "깣", "rkc"), ("dhO", "옞", nil), ("zzz", "ㅋㅋㅋ", "zzz")])
func compoundsAndShiftedKeys(keys: String, text: String, expected: String?) {
    let field = SlowField()
    let input = session(field)
    send(keys, to: input)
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
    send("rrk", to: input)
    #expect(field.text == "까")
    #expect(input.keysBeforeCaret == "rk")
}

@MainActor
@Test func deletingShortensTheWord() {
    let field = SlowField()
    let input = session(field)
    send("dkssud<", to: input)
    #expect(input.keysBeforeCaret == "dkssu")
    send("<<<<<", to: input)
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
    // 0.3초 안의 앞 상태는 늦은 값으로 본다. 커서는 그 뒤에 옮긴다.
    now += 1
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
    send("teh", to: input)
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
    send("th", to: input)
    #expect(input.keysBeforeCaret == nil)
    // 줄을 바꾼 뒤 비워 주는 칸은 낱말 첫머리다.
    send("\n", to: input)
    #expect(input.keysBeforeCaret == "")
}

// MARK: - 늦게 오는 글 칸

/// 시각을 손으로 움직인다. 키 사이는 0.02초.
@MainActor
private final class Late {
    private final class Clock { var now = 0.0 }
    private let clock = Clock()
    let field: SlowField
    let input: InputSession

    init(_ text: String = "", lag: Int, _ layout: InputLayout = .korean, doubleTap: Bool = false) {
        field = SlowField(text, lag: lag)
        input = InputSession(client: field, now: { [clock] in clock.now })
        input.layout = layout
        input.doubleTapEnabled = doubleTap
    }

    func wait(_ seconds: Double) { clock.now += seconds }
    func type(_ keys: String) {
        for key in keys {
            wait(0.02)
            send(String(key), to: input)
        }
    }
}

@MainActor
@Test(arguments: [1, 2, 3])
func aLateFieldStillGivesTheTypedKeys(lag: Int) {
    let korean = Late("아 ", lag: lag)
    korean.type("dkssud")
    #expect(korean.input.keysBeforeCaret == "dkssud")

    let english = Late("so ", lag: lag, .english)
    english.type("the")
    #expect(english.input.keysBeforeCaret == "the")
}

@MainActor
@Test func theSecondTapOfADoubleSeesTheFirstOne() {
    let late = Late("아 ", lag: 1, doubleTap: true)
    late.type("r")
    #expect(late.input.keysBeforeCaret == "r")
    late.type("r")
    #expect(late.field.text == "아 ㄲ")
    #expect(late.input.keysBeforeCaret == "r")
    late.type("zz")
    #expect(late.input.keysBeforeCaret == "rzz")
}

/// 지운 직후의 늦은 값은 지금 글보다 길다.
@MainActor
@Test func aLateLongerValueAfterDeletingIsNotRead() {
    let late = Late("so ", lag: 1, .english)
    late.type("thee<")
    #expect(late.input.keysBeforeCaret == "the")
}

@MainActor
@Test func aLateEmptyValueUsesTheTypedKeys() {
    let late = Late("안녕", lag: 0)
    late.input.textDidChange()
    // 보내기로 비워진 칸.
    late.wait(1)
    late.field.replace("")
    late.input.textDidChange()
    #expect(late.input.keysBeforeCaret == "")
    late.field.lag = 1
    late.type("r")
    #expect(late.input.keysBeforeCaret == "r")
}

@MainActor
@Test func afterTheStaleWindowTheFieldIsBelieved() {
    let late = Late("so ", lag: 1, .english)
    late.type("the")
    late.wait(0.4)
    #expect(late.input.keysBeforeCaret == "th")
    late.field.replace("")
    #expect(late.input.keysBeforeCaret == "")
}

@MainActor
@Test func readingTheKeysChangesNothing() {
    let late = Late("so ", lag: 0, .english)
    late.type("the")
    late.wait(1)
    for outside in ["other text", ""] {
        late.field.replace(outside)
        _ = late.input.keysBeforeCaret
        #expect(late.input.context == "so the")
        #expect(late.input.currentWord == "the")
    }
    late.field.replace("so the")
    late.type("n")
    #expect(late.input.currentWord == "then")
}
