import Testing
@testable import KeyboardCore

private final class Field: TextClient {
    var text = ""
    var cursorFromEnd = 0
    private var cursor: String.Index { text.index(text.endIndex, offsetBy: -cursorFromEnd) }
    func insertText(_ s: String) { text.insert(contentsOf: s, at: cursor) }
    func deleteBackward() {
        guard cursor > text.startIndex else { return }
        text.remove(at: text.index(before: cursor))
    }
    var contextBefore: String? { String(text[..<cursor]) }
    var contextAfter: String? { String(text[cursor...]) }
}

@MainActor
private final class Time { var now = 0.0 }

@MainActor
private struct Rig {
    let field = Field()
    let session: InputSession
    let time = Time()
    var text: String { field.text }

    init(_ layout: InputLayout = .korean) {
        session = InputSession(client: field, now: { [time] in time.now })
        session.layout = layout
        session.converter = { keys, typedOn, _ in
            switch (keys, typedOn) {
            case ("dkssud", .english): "안녕"
            case ("hello", .korean): "hello"
            default: nil
            }
        }
    }

    func type(_ keys: String) {
        for key in keys {
            switch key {
            case " ": session.space()
            case "\n": session.newline()
            case "<": session.backspace()
            case _ where key.isLetter: session.type(letter: key)
            default: session.type(symbol: String(key))
            }
        }
    }
}

@MainActor
private func typed(_ keys: String, _ layout: InputLayout = .korean) -> String {
    let rig = Rig(layout)
    rig.type(keys)
    return rig.text
}

@MainActor @Test(arguments: [
    ("dkssudgktpdy", "안녕하세요"),
    ("ekfrdl dnfdjTek", "닭이 울었다"),
    ("rkrk", "가가"),            // 받침 이동
    ("ekfrk", "달가"),           // 겹받침 분리
    ("rhk", "과"), ("dnp", "웨"), ("dml", "의"), ("hk", "ㅘ"),
    ("rkqt", "값"), ("rkqtk", "갑사"),
    ("Rkr", "깍"), ("rkR", "갂"), ("rkE", "가ㄸ"),
    ("rt", "ㄱㅅ"), ("kk", "ㅏㅏ"), ("hello", "ㅗ디ㅣㅐ"),
    ("Kk", "ㅏㅏ"),             // 뜻 없는 shift
])
func composes(keys: String, expected: String) {
    let rig = Rig()
    rig.session.converter = nil
    rig.type(keys)
    #expect(rig.text == expected)
}

@MainActor @Test func deletesJamoThenWholeSyllables() {
    let rig = Rig()
    rig.type("ekfr")
    for expected in ["달", "다", "ㄷ", ""] {
        rig.type("<")
        #expect(rig.text == expected)
    }
    rig.type("dkssud")
    for expected in ["안녀", "안ㄴ", "안", ""] {
        rig.type("<")
        #expect(rig.text == expected)
    }
}

@MainActor @Test func deletingAfterMoveKeepsEarlierSyllableWhole() {
    #expect(typed("rkrk<") == "가ㄱ")
    #expect(typed("rkrk<<") == "가")
    #expect(typed("rkrk<<<") == "")
}

@MainActor @Test func convertsBothWaysAtBoundaries() {
    #expect(typed("dkssud ", .english) == "안녕 ")
    #expect(typed("dkssud?", .english) == "안녕?")
    #expect(typed("dkssud\n", .english) == "안녕\n")
    #expect(typed("hello ") == "hello ")
}

@MainActor @Test func autoCapitalizedFirstLetterIsSentAsLowercase() {
    let rig = Rig(.english)
    rig.session.type(letter: "D", autoCapitalized: true)
    rig.type("kssud ")
    #expect(rig.text == "안녕 ")
    rig.type("<")
    #expect(rig.text == "Dkssud ")
}

@MainActor @Test func undoRestoresAndRemembers() {
    let rig = Rig(.english)
    var saved: [String] = []
    rig.session.onException = { saved.append($0) }
    rig.type("dkssud <")
    #expect(rig.text == "dkssud ")
    #expect(saved == ["dkssud"])
    rig.type("dkssud ")
    #expect(rig.text == "dkssud dkssud ")
}

@MainActor @Test func otherKeyEndsUndoChance() {
    #expect(typed("dkssud a<<", .english) == "안녕")
}

@MainActor @Test func symbolsAndLayoutChangeDisableConversion() {
    #expect(typed("1dkssud ", .english) == "1dkssud ")
    #expect(typed("dkssud1 ", .english) == "dkssud1 ")
    let rig = Rig()
    rig.type("g")
    rig.session.layout = .english
    rig.type("dkssud ")
    #expect(rig.text == "ㅎdkssud ")
}

@MainActor @Test func disabledConversion() {
    let rig = Rig(.english)
    rig.session.conversionEnabled = false
    rig.type("dkssud ")
    #expect(rig.text == "dkssud ")
}

@MainActor @Test func doubleSpaceMakesPeriod() {
    #expect(typed("rk  ") == "가. ")
    #expect(typed("rk   ") == "가.  ")
    #expect(typed("dkssud  ", .english) == "안녕. ")
    #expect(typed("hi.  ", .english) == "hi.  ")
}

@MainActor @Test func cursorMoveForgetsWord() {
    let rig = Rig()
    rig.type("rk")
    rig.field.cursorFromEnd = 1
    rig.time.now += 1
    rig.session.textDidChange()
    rig.type("s")
    #expect(rig.text == "ㄴ가")

    let english = Rig(.english)
    english.type("dkssud ")
    english.field.cursorFromEnd = 1
    english.time.now += 1
    english.session.textDidChange()
    english.type("<")
    #expect(english.text == "안 ")
}

@MainActor @Test func ownEditsDoNotForget() {
    let rig = Rig()
    rig.type("r")
    rig.session.textDidChange()
    rig.type("k")
    #expect(rig.text == "가")
}

@MainActor @Test func externalChangeWithoutNoticeIsDetected() {
    let rig = Rig()
    rig.type("rk")
    rig.field.text = "abc"
    rig.type("s")
    #expect(rig.text == "abcㄴ")
}

@MainActor @Test func typingInsideExistingWordIsNotConverted() {
    let rig = Rig(.english)
    rig.field.text = "abc"
    rig.session.reset()
    rig.type("dkssud ")
    #expect(rig.text == "abcdkssud ")
}

@MainActor @Test func shiftAndCapitalization() {
    var shift = ShiftState()
    shift.tap(at: 0)
    #expect(shift.mode == .on)
    shift.didTypeLetter()
    #expect(shift.mode == .off)
    shift.tap(at: 1)
    shift.tap(at: 1.1)
    #expect(shift.mode == .locked)
    shift.didTypeLetter()
    #expect(shift.mode == .locked)
    shift.tap(at: 2)
    #expect(shift.mode == .off)

    #expect(Capitalization.sentences.shouldCapitalize(after: ""))
    #expect(Capitalization.sentences.shouldCapitalize(after: "Hi. "))
    #expect(!Capitalization.sentences.shouldCapitalize(after: "Hi."))
    #expect(!Capitalization.sentences.shouldCapitalize(after: "Hi "))
    #expect(Capitalization.words.shouldCapitalize(after: "Hi "))
}

/// 판별기에는 사용자가 직접 shift를 누른 글자만 대문자로 간다.
@MainActor @Test func converterGetsUppercaseOnlyForManualShift() {
    let rig = Rig(.english)
    var received: [String] = []
    rig.session.converter = { keys, _, _ in received.append(keys); return nil }
    // 화면에 자동 대문자 상태에서 친 글자
    rig.session.type(letter: "D", autoCapitalized: true)
    rig.type("kssud ")
    // 사용자가 shift를 눌러 친 글자(쌍자음 의도)
    rig.session.type(letter: "R", autoCapitalized: false)
    rig.type("k ")
    #expect(received == ["dkssud", "Rk"])
    #expect(rig.text == "Dkssud Rk ")
}

@Test func manualShiftIsNotAutomatic() {
    var shift = ShiftState()
    shift.applyAutomatic(true)
    #expect(shift.isAutomatic)
    shift.tap(at: 0)          // 자동 대문자를 끈다
    #expect(shift.mode == .off)
    shift.tap(at: 1)          // 직접 켠다
    #expect(shift.mode == .on && !shift.isAutomatic)
    shift.applyAutomatic(true)
    #expect(!shift.isAutomatic)
}

@MainActor @Test func exceptionIgnoresAutoCapitalization() {
    let rig = Rig(.english)
    rig.session.exceptions = ["Dkssud"]
    rig.type("dkssud ")
    #expect(rig.text == "dkssud ")
}

@Test func heldShiftStaysUppercaseUntilReleased() {
    var shift = ShiftState()
    shift.press(at: 0)
    shift.didTypeLetter()
    shift.didTypeLetter()
    #expect(shift.isUppercase)
    shift.release()
    #expect(shift.mode == .off)

    // 자동 대문자가 켜진 상태에서 눌러도 누르는 동안은 대문자다.
    shift.applyAutomatic(true)
    shift.press(at: 1)
    #expect(shift.isUppercase && !shift.isAutomatic)
    shift.didTypeLetter()
    shift.release()
    #expect(!shift.isUppercase)

    // 그냥 눌렀다 떼면 한 글자 shift.
    shift.press(at: 2)
    shift.release()
    #expect(shift.mode == .on)
}

@MainActor
private func doubleTapRig() -> Rig {
    let rig = Rig()
    rig.session.doubleTapEnabled = true
    // 오빠, 학교, 할까를 아는 사전.
    rig.session.koreanWeight = { prefix in ["dhQk", "gkrry", "gkfRk", "torRkf"].contains { $0.hasPrefix(prefix) } ? 1 : 0 }
    return rig
}

@MainActor
@Test func doubleTapMakesTenseConsonants() {
    for (keys, text) in [("qqkd", "빵"), ("wwk", "짜"), ("eekf", "딸"), ("rrnf", "꿀"), ("ttks", "싼"),
                         ("dlttek", "있다"), ("dlttdj", "있어"), ("dktttm", "았스"), ("djqttj", "없서"),
                         ("dhqqk", "오빠"), ("gkrry", "학교"), ("gkfrrk", "할까"), ("torrrkf", "색깔"), ("wkffk", "잘라"), ("dnfldhqqk", "우리오빠"),
                         ("zz", "ㅋㅋ"), ("dkssud", "안녕")] {
        let rig = doubleTapRig()
        rig.type(keys)
        #expect(rig.text == text, "\(keys)")
    }
}

@MainActor
@Test func doubleTapMakesYVowels() {
    for (keys, text) in [("doorl", "얘기"), ("dppQmek", "예쁘다"), ("tprpp", "세계"), ("rPghlr", "계획"), ("wjrltlrpp", "저기시계"),
                         ("oo", "ㅒ"), ("pp", "ㅖ"), ("eoo", "댸"), ("ehoo", "돼ㅐ"), ("dnpp", "웨ㅔ"), ("sppp", "녜ㅔ"),
                         ("rrpp", "꼐"), ("skk", "나ㅏ")] {
        let rig = doubleTapRig()
        rig.type(keys)
        #expect(rig.text == text, "\(keys)")
    }
    let slow = doubleTapRig()
    slow.type("sp")
    slow.time.now += 0.4
    slow.type("p")
    #expect(slow.text == "네ㅔ")
    let off = Rig()
    off.type("dpp")
    #expect(off.text == "에ㅔ")
}

@MainActor
@Test func slowOrDisabledTapsStaySeparate() {
    let slow = doubleTapRig()
    slow.type("q")
    slow.time.now += 0.4
    slow.type("q")
    #expect(slow.text == "ㅂㅂ")
    let off = Rig()
    off.type("qq")
    #expect(off.text == "ㅂㅂ")
}

@MainActor
@Test func doubleTapWindowFollowsInterval() {
    #expect(DoubleTapInterval.allCases.map(\.seconds) == [0.2, 0.3, 0.45])
    for level in DoubleTapInterval.allCases {
        for (gap, inside) in [(level.seconds - 0.01, true), (level.seconds + 0.01, false)] {
            // 쌍자음, ㅒ, 받침 자리의 쌍자음.
            for (head, key, merged, split) in [("", "q", "ㅃ", "ㅂㅂ"), ("d", "o", "얘", "애ㅐ"), ("dl", "t", "있", "잇ㅅ")] {
                let rig = doubleTapRig()
                rig.session.doubleTapWindow = level.seconds
                rig.type(head + key)
                rig.time.now += gap
                rig.type(key)
                #expect(rig.text == (inside ? merged : split), "\(level) \(gap) \(key)")
            }
        }
    }
}

@MainActor
@Test func doubleTapWindowDefaultsToMediumAndNeedsEnabling() {
    let rig = doubleTapRig()
    #expect(rig.session.doubleTapWindow == DoubleTapInterval.medium.seconds)
    let off = Rig()
    off.session.doubleTapWindow = DoubleTapInterval.long.seconds
    off.type("q")
    off.time.now += 0.1
    off.type("q")
    #expect(off.text == "ㅂㅂ")
}

@MainActor
@Test func backspaceUndoesOneTap() {
    let rig = doubleTapRig()
    rig.type("qq<")
    #expect(rig.text == "ㅂ")
    rig.type("k dltt<")
    #expect(rig.text == "바 잇")
    rig.type(" dpp<")
    #expect(rig.text == "바 잇 에")
    rig.type("<")
    #expect(rig.text == "바 잇 ㅇ")
}

@MainActor
@Test func conversionSeesTheKeysAsTyped() {
    let rig = doubleTapRig()
    rig.session.converter = { keys, _, _ in ["letter", "book", "happy"].contains(keys) ? keys : nil }
    rig.type("letter book happy ")
    #expect(rig.text == "letter book happy ")
}
