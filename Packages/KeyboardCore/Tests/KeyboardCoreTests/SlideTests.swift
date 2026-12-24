import Testing
@testable import KeyboardCore

@MainActor
private final class Field: TextClient {
    var text: String
    var hidesContext = false
    init(_ text: String) { self.text = text }
    func insertText(_ s: String) { text += s }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
    var contextBefore: String? { hidesContext ? nil : text }
    var contextAfter: String? { "" }
}

@MainActor
private final class Rig {
    let field: Field
    let session: InputSession
    var learned: [String] = []

    init(_ layout: InputLayout = .english, text: String = "") {
        field = Field(text)
        session = InputSession(client: field)
        session.layout = layout
        session.converter = { keys, typedOn, _ in keys == "dkssud" && typedOn == .english ? "안녕" : nil }
        session.onWord = { [unowned self] in learned.append($0) }
        session.onRetractWord = { [unowned self] word in learned.removeAll { $0 == word } }
    }

    func type(_ keys: String) { for key in keys { session.type(letter: key) } }
}

@MainActor @Test func slidesFollowEachOtherWithSpaces() {
    let rig = Rig(.korean)
    rig.session.insertSlide("오늘")
    rig.session.insertSlide("날씨")
    #expect(rig.field.text == "오늘 날씨 ")
    // 후보를 누른 것처럼 스페이스는 이미 넣었고, 문장부호는 붙인다.
    rig.session.space()
    #expect(rig.field.text == "오늘 날씨 ")
    rig.session.insertSlide("좋다")
    rig.session.type(symbol: ".")
    #expect(rig.field.text == "오늘 날씨 좋다.")
    rig.session.insertSlide("정말")
    #expect(rig.field.text == "오늘 날씨 좋다. 정말 ")
    // 앞에 넣은 띄어쓰기까지 한 번에 무른다.
    rig.session.backspace()
    #expect(rig.field.text == "오늘 날씨 좋다.")
}

@MainActor @Test func oneBackspaceRemovesOnlyTheSlidWord() {
    let rig = Rig(text: "say ")
    rig.session.insertSlide("hello")
    #expect(rig.session.slideWord == "hello")
    rig.session.backspace()
    #expect(rig.field.text == "say ")
    #expect(rig.session.slideWord == nil)
    rig.session.backspace()
    #expect(rig.field.text == "say")
}

@MainActor @Test func anotherKeyEndsTheUndo() {
    let rig = Rig()
    rig.session.insertSlide("hello")
    rig.type("a")
    #expect(rig.session.slideWord == nil)
    rig.session.backspace()
    #expect(rig.field.text == "hello ")
    rig.session.insertSlide("you")
    rig.session.space()
    rig.session.backspace()
    #expect(rig.field.text == "hello you")
}

/// 같은 글을 손으로 다시 쳐도 옛 슬라이드로 착각하지 않는다.
@MainActor @Test func typedTwinIsNotASlide() {
    let rig = Rig()
    rig.session.insertSlide("hello")
    rig.type("hello")
    rig.session.keepTyped()
    #expect(rig.field.text == "hello hello ")
    #expect(rig.session.slideWord == nil)
    rig.session.backspace()
    #expect(rig.field.text == "hello hello")
}

@MainActor @Test func slideFinishesTheTypedWordFirst() {
    let korean = Rig(.korean)
    korean.type("dhsmf")
    korean.session.insertSlide("날씨")
    #expect(korean.field.text == "오늘 날씨 ")
    korean.session.backspace()
    #expect(korean.field.text == "오늘 ")

    // 치던 단어의 한/영 변환도 그대로 된다.
    let english = Rig()
    english.type("dkssud")
    english.session.insertSlide("hello")
    #expect(english.field.text == "안녕 hello ")
    english.session.backspace()
    #expect(english.field.text == "안녕 ")
}

@MainActor @Test func slideReplacesWithAnotherCandidate() {
    let rig = Rig(text: "(")
    rig.session.insertSlide("tool")
    #expect(rig.field.text == "(tool ")
    #expect(rig.session.replaceSlide(with: "to"))
    #expect(rig.field.text == "(to ")
    #expect(rig.session.slideWord == "to")
    rig.session.backspace()
    #expect(rig.field.text == "(")
    #expect(!rig.session.replaceSlide(with: "tool"))
    #expect(rig.field.text == "(")
}

@MainActor @Test func slideLearnsOnlyWhatStays() {
    let rig = Rig()
    rig.session.insertSlide("tool")
    #expect(rig.learned.isEmpty)
    rig.session.replaceSlide(with: "to")
    rig.session.insertSlide("wrong")
    #expect(rig.learned == ["to"])
    rig.session.backspace()
    rig.type("a")
    #expect(rig.learned == ["to"])
    rig.session.insertSlide("sent")
    // 보내기로 칸이 비면 배우지 않는다.
    rig.session.reset()
    rig.type("b")
    #expect(rig.learned == ["to", "a"])
}

/// 지우기를 밀다 되돌리면 단어도, 지우기 한 번으로 무를 수 있는 상태도 돌아온다.
@MainActor @Test func cancelledDeleteSwipeKeepsSlide() {
    let rig = Rig(text: "say ")
    rig.session.insertSlide("hello")
    rig.session.pressDelete()
    #expect(rig.field.text == "say ")
    rig.session.revertPressDelete()
    #expect(rig.field.text == "say hello ")
    #expect(rig.learned.isEmpty)
    rig.session.backspace()
    #expect(rig.field.text == "say ")

    rig.session.insertSlide("hello")
    rig.session.pressDelete()
    rig.session.revertPressDelete()
    rig.session.deleteLine()
    #expect(rig.field.text == "")
}

@MainActor @Test func hiddenContextDeletesOneCharacter() {
    let rig = Rig()
    rig.field.hidesContext = true
    rig.session.insertSlide("hello")
    rig.session.backspace()
    #expect(rig.field.text == "hello")
}

/// 밖에서 글이 바뀌면 무르지 않는다.
@MainActor @Test func outsideChangeForgetsSlide() {
    let rig = Rig()
    rig.session.insertSlide("hello")
    rig.field.text = "other text "
    rig.session.textDidChange()
    #expect(rig.session.slideWord == nil)
    rig.session.backspace()
    #expect(rig.field.text == "other text")
}
