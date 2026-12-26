import Testing
@testable import KeyboardCore

/// 문맥이 늦게 오거나(lag번 전 상태), 아예 없는(nil) 글 칸.
@MainActor
final class SlowField: TextClient {
    private(set) var text: String
    private var history: [String]
    private(set) var inserts: [String] = []
    var lag: Int
    var hidesContext = false

    init(_ text: String = "", lag: Int = 0, hidesContext: Bool = false) {
        self.text = text
        history = [text]
        self.lag = lag
        self.hidesContext = hidesContext
    }

    func insertText(_ s: String) { inserts.append(s); text += s; history.append(text) }
    func deleteBackward() { if !text.isEmpty { text.removeLast() }; history.append(text) }
    /// 앱이 우리 몰래 바꾼 것.
    func replace(_ new: String) { text = new; history = [new] }
    var contextBefore: String? { hidesContext ? nil : history[max(0, history.count - 1 - lag)] }
    var contextAfter: String? { hidesContext ? nil : "" }
}

@MainActor
private final class Time { var now = 0.0 }

@MainActor
private struct Rig {
    let field: SlowField
    let session: InputSession
    let time = Time()

    init(_ field: SlowField, _ layout: InputLayout = .korean) {
        self.field = field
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

    /// 키 사이 `interval`초. 빠른 연타가 기본.
    func type(_ keys: String, interval: Double = 0.02) {
        for key in keys {
            time.now += interval
            switch key {
            case " ": session.space()
            case "\n": session.newline()
            case "<": session.backspace()
            case _ where key.isLetter: session.type(letter: key)
            default: session.type(symbol: String(key))
            }
            // 알림은 키 뒤에 늦게 온다.
            session.textDidChange()
        }
    }
}

@MainActor @Test(arguments: [1, 2, 3, 5])
func composesWithLateContext(lag: Int) {
    for (keys, expected) in [("dkssudgktpdy", "안녕하세요"), ("ekfrdl", "닭이"), ("ekfr<<<", "ㄷ")] {
        let rig = Rig(SlowField(lag: lag))
        rig.type(keys)
        #expect(rig.field.text == expected, "lag \(lag): \(keys)")
    }
}

@MainActor @Test(arguments: [0.02, 1.0])
func composesWithoutContext(interval: Double) {
    for (keys, expected) in [("dkssudgktpdy", "안녕하세요"), ("ekfrdl", "닭이"), ("ekfr<<<", "ㄷ")] {
        let rig = Rig(SlowField(hidesContext: true))
        rig.type(keys, interval: interval)
        #expect(rig.field.text == expected, "\(keys)")
    }
}

@MainActor @Test(arguments: [0, 1, 2, 3])
func convertsAndUndoesWithLateContext(lag: Int) {
    let english = Rig(SlowField("네 ", lag: lag), .english)
    english.type("dkssud ")
    #expect(english.field.text == "네 안녕 ")
    english.type("<")
    #expect(english.field.text == "네 dkssud ")

    let korean = Rig(SlowField("네 ", lag: lag))
    korean.type("hello ")
    #expect(korean.field.text == "네 hello ")
}

@MainActor @Test func withoutContextNeverDeletesWholeWords() {
    let rig = Rig(SlowField(hidesContext: true), .english)
    rig.type("dkssud ")
    #expect(rig.field.text == "dkssud ")

    // 변환한 뒤에 문맥이 사라지면 되돌리지 않고 한 글자만 지운다.
    let later = Rig(SlowField("네 "), .english)
    later.type("dkssud ")
    later.field.hidesContext = true
    later.type("<")
    #expect(later.field.text == "네 안녕")
}

@MainActor @Test func externalChangeInTheMiddle() {
    let rig = Rig(SlowField(lag: 1))
    rig.type("gk")
    rig.field.replace("다른 글 ")
    rig.type("s", interval: 1)
    #expect(rig.field.text == "다른 글 ㄴ")

    // 보내기로 칸이 비었다는 알림이 오면 앞 조합을 잇지 않는다.
    let sent = Rig(SlowField())
    sent.type("gk")
    sent.field.replace("")
    sent.time.now += 1
    sent.session.textDidChange()
    sent.type("s")
    #expect(sent.field.text == "ㄴ")

    // 키를 친 직후라도 우리가 만든 적 없는 값이면 외부 변경이다.
    let quick = Rig(SlowField())
    quick.type("gk")
    quick.field.replace("abc")
    quick.type("s")
    #expect(quick.field.text == "abcㄴ")
}

/// 두 번 누르기 간격(0.45초)은 늦은 문맥을 받는 시간(0.3초)보다 길 수 있다. 그 사이에 눌러도 합친다.
@MainActor @Test func longDoubleTapBeyondStaleWindow() {
    for (name, field, head) in [("문맥", SlowField("네 "), "네 "), ("문맥 없음", SlowField("네 ", hidesContext: true), "네 ")] {
        for (keys, text) in [("q", "ㅃ"), ("dlt", "있")] {
            field.replace(head)
            let rig = Rig(field)
            rig.session.doubleTapEnabled = true
            rig.session.doubleTapWindow = DoubleTapInterval.long.seconds
            rig.type(keys)
            rig.type(String(keys.last!), interval: 0.4)
            #expect(rig.field.text == head + text, "\(name): \(keys)")
        }
    }
    // 그 사이에 보내기로 비워진 칸에는 앞 누름을 잇지 않는다.
    let sent = Rig(SlowField())
    sent.session.doubleTapEnabled = true
    sent.session.doubleTapWindow = DoubleTapInterval.long.seconds
    sent.type("q")
    sent.field.replace("")
    sent.type("q", interval: 0.4)
    #expect(sent.field.text == "ㅂ")
}

/// 키보다 문맥이 0.3초 넘게 늦는 칸은 간격 설정과 관계없이 조합이 끊긴다(원래 있던 한계).
@MainActor @Test func lateContextBeyondStaleWindowBreaksComposition() {
    let plain = Rig(SlowField("네 ", lag: 1))
    plain.type("g")
    plain.type("k", interval: 0.4)
    #expect(plain.field.text == "네 ㅎㅏ")

    let tapped = Rig(SlowField("네 ", lag: 1))
    tapped.session.doubleTapEnabled = true
    tapped.session.doubleTapWindow = DoubleTapInterval.long.seconds
    tapped.type("q")
    tapped.type("q", interval: 0.4)
    #expect(tapped.field.text == "네 ㅂㅂ")
}

@MainActor @Test func newlineAfterConversionIsInsertedSeparately() {
    let rig = Rig(SlowField(), .english)
    rig.type("dkssud\n")
    #expect(rig.field.text == "안녕\n")
    #expect(rig.field.inserts.suffix(2) == ["안녕", "\n"])
}

/// 메신저에서 보내기를 눌러 칸이 비워진 직후.
@MainActor @Test(arguments: [true, false])
func startsFreshAfterFieldIsEmptied(notified: Bool) {
    for hidden in [false, true] {
        let rig = Rig(SlowField())
        rig.type("gk")
        rig.field.replace("")
        rig.field.hidesContext = hidden // 빈 칸은 nil로도 온다
        if notified { rig.session.textDidChange() } // 알림이 키 직후에 온 경우
        rig.type("s", interval: 1)
        #expect(rig.field.text == "ㄴ", "nil: \(hidden)")
    }
    // 열 때 이미 글이 있던 칸도 문맥을 주는 칸이다.
    let rig = Rig(SlowField("네 "))
    rig.type("g")
    rig.field.replace("")
    rig.time.now += 1
    if notified { rig.session.textDidChange() }
    rig.type("k")
    #expect(rig.field.text == "ㅏ")
}

/// 문맥을 주다가 가끔 nil을 주는 칸. 쉬었다 치면 조합이 끊기는 것은 받아들이고, 빠르게 치면 잇는다.
@MainActor @Test func occasionalNilBreaksCompositionOnlyAfterPause() {
    let quick = Rig(SlowField())
    quick.type("g")
    quick.field.hidesContext = true
    quick.type("ks")
    #expect(quick.field.text == "한")

    let slow = Rig(SlowField())
    slow.type("g")
    slow.field.hidesContext = true
    slow.type("k", interval: 1)
    #expect(slow.field.text == "ㅎㅏ")
}
