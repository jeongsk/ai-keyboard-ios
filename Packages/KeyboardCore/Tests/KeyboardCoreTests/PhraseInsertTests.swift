import Testing
@testable import KeyboardCore

/// 커서가 있는 글 칸. 커서를 옮긴 뒤처럼 마지막 문단만 주게 할 수 있다.
@MainActor
private final class PhraseField: TextClient {
    var text: String
    var cursor: Int
    var lastParagraphOnly = false
    var selection: Range<Int>?

    init(_ text: String = "") {
        self.text = text
        cursor = text.count
    }

    /// 커서 뒤로 주는 글자 수.
    var afterLimit = Int.max

    private func index(_ offset: Int) -> String.Index { text.index(text.startIndex, offsetBy: offset) }

    var selectedText: String? { selection.map { String(text[index($0.lowerBound)..<index($0.upperBound)]) } }

    func insertText(_ s: String) {
        text.insert(contentsOf: s, at: index(cursor))
        cursor += s.count
    }

    /// Safari처럼 글자 단위로 옮긴다. 아니면 UTF-16 단위다.
    var movesByCharacter = false

    func moveCaret(by offset: Int) {
        if movesByCharacter {
            if (0...text.count).contains(cursor + offset) { cursor += offset }
            return
        }
        let utf16 = text[..<index(cursor)].utf16.count + offset
        guard (0...text.utf16.count).contains(utf16) else { return }
        cursor = text.distance(from: text.startIndex, to: String.Index(utf16Offset: utf16, in: text))
    }

    func deleteBackward() {
        guard cursor > 0 else { return }
        text.remove(at: index(cursor - 1))
        cursor -= 1
    }

    var contextBefore: String? {
        let head = String(text[..<index(cursor)])
        guard lastParagraphOnly, !head.isEmpty else { return head }
        // 줄바꿈으로 끝나면 그 줄바꿈만 준다(시뮬레이터에서 잰 값).
        if head.last == "\n" { return "\n" }
        return String(head.split(separator: "\n", omittingEmptySubsequences: false).last!)
    }

    var contextAfter: String? { String(text[index(cursor)...].prefix(afterLimit)) }
}

@MainActor
private struct Rig {
    let field: PhraseField
    let session: InputSession
    final class Log {
        var words: [String] = []
        var pairs: [String] = []
    }
    let log = Log()

    init(_ text: String = "") {
        field = PhraseField(text)
        session = InputSession(client: field)
        session.onWord = { [log] in log.words.append($0) }
        session.onPair = { [log] in log.pairs.append("\($0) \($1)") }
    }

    func type(_ keys: String) {
        for key in keys {
            if key == " " { session.space() } else { session.type(letter: key) }
        }
    }
}

@MainActor
struct PhraseInsertTests {
    @Test func insertsMultilineAndEmojiThenUndoes() {
        for phrase in ["첫째 줄\n둘째 줄", "안녕 👨‍👩‍👧 🇰🇷", "끝 줄바꿈\n", "가\n\n나"] {
            let rig = Rig("앞 ")
            rig.session.insertPhrase(phrase)
            #expect(rig.field.text == "앞 " + phrase)
            #expect(rig.session.canUndoRewrite)
            #expect(rig.session.undoRewrite())
            #expect(rig.field.text == "앞 ")
            #expect(!rig.session.canUndoRewrite)
        }
    }

    @Test func keepsTypedWordWithoutConvertingOrLearning() {
        let rig = Rig()
        rig.session.layout = .english
        rig.session.converter = { _, _, _ in "바뀜" }
        rig.type("dkssud")
        rig.session.insertPhrase("문구 끝")
        #expect(rig.field.text == "dkssud문구 끝")
        #expect(rig.log.words.isEmpty)
        #expect(rig.log.pairs.isEmpty)
    }

    @Test func undoRestoresTheWordBeingComposed() {
        let rig = Rig()
        rig.type("dk")
        rig.session.insertPhrase("문구")
        #expect(rig.session.undoRewrite())
        rig.type("s")
        #expect(rig.field.text == "안")
    }

    @Test func nextWordIsNotPairedWithPhraseOrEarlierWord() {
        for phrase in ["문구 ", "문구"] {
            let rig = Rig()
            rig.session.layout = .english
            rig.type("hello ")
            rig.session.insertPhrase(phrase)
            rig.type(" there ")
            #expect(rig.log.pairs.isEmpty)
            #expect(!rig.log.words.contains("문구"))
        }
    }

    @Test func nextKeyDropsUndo() {
        let rig = Rig()
        rig.session.insertPhrase("문구")
        rig.session.space()
        #expect(!rig.session.canUndoRewrite)
        #expect(!rig.session.undoRewrite(verifiedBefore: true))
        #expect(rig.field.text == "문구 ")
    }

    @Test func undoAfterCaretMoveWithLastParagraphOnly() {
        for phrase in ["첫째 줄\n둘째 줄", "끝 줄바꿈\n", "가\n\n나"] {
            let rig = Rig("앞 ")
            rig.session.insertPhrase(phrase)
            let verified = rig.session.canUndoRewrite
            rig.field.lastParagraphOnly = true
            #expect(rig.session.undoRewrite(verifiedBefore: verified))
            #expect(rig.field.text == "앞 ")
        }
    }

    /// 마지막 문단만 주는 칸에서 끝이 같은 다른 줄로 옮기면 되돌리지 않는다.
    @Test func hidesUndoWhenOnlyTheSameTailIsVisible() {
        let rig = Rig("둘째 줄\n")
        rig.session.insertPhrase("첫째 줄\n둘째 줄")
        rig.field.lastParagraphOnly = true
        rig.field.cursor = 4
        rig.session.textDidChange()
        #expect(!rig.session.canUndoRewrite)
        #expect(!rig.session.undoRewrite(verifiedBefore: rig.session.canUndoRewrite))
        #expect(rig.field.text == "둘째 줄\n첫째 줄\n둘째 줄")
    }

    /// 빈 칸에서 넣은 뒤 문구 안으로 커서를 옮기면, 보이는 끝부분이 같아도 되돌리지 않는다.
    @Test func hidesUndoAfterMovingInsidePhraseInEmptyField() {
        for (phrase, lastOnly, cursor) in [("000-000", false, 3), ("감사합니다\n정말 감사합니다", true, 5)] {
            let rig = Rig()
            rig.session.insertPhrase(phrase)
            rig.field.lastParagraphOnly = lastOnly
            rig.field.cursor = cursor
            rig.session.textDidChange()
            #expect(!rig.session.canUndoRewrite)
            #expect(!rig.session.undoRewrite(verifiedBefore: rig.session.canUndoRewrite))
            #expect(rig.field.text == phrase)
        }
    }

    @Test func verifiedUndoRefusesAnotherPlace() {
        let rig = Rig("다른 곳\n")
        rig.session.insertPhrase("문구")
        rig.field.cursor = 4
        #expect(!rig.session.undoRewrite(verifiedBefore: true))
        #expect(rig.field.text == "다른 곳\n문구")
    }

    // MARK: - 커서 자리

    @Test func splitsAtTheFirstMark() {
        #expect(PhraseCaret.split("가나") == ("가나", ""))
        #expect(PhraseCaret.split("가{커서}나{커서}다") == ("가", "나다"))
        #expect(PhraseCaret.split("{커서}") == ("", ""))
        #expect(PhraseCaret.split("{ 커서}{cursor}") == ("{ 커서}{cursor}", ""))
        #expect(Phrase(title: "{커서}", text: "a{커서}b").shown(at: .now).text == "ab")
    }

    /// 넣고, 그 자리에서 이어 치고, 되돌린다. 이모지는 커서 이동 단위(UTF-16)와 글자 수가 다르다.
    @Test func putsTheCaretAtTheMarkAndUndoes() {
        for (head, tail) in [("안녕하세요, ", "님"), ("", " 드림"), ("가\n", "\n감사합니다 👨‍👩‍👧"), ("👍", "🇰🇷 끝")] {
            for (before, byCharacter) in [("", false), ("앞 글 ", false), ("", true), ("앞 글 ", true),
                                          ("👨‍👩‍👧 이모지가 있는 긴 앞 글입니다 ", true)] {
                let rig = Rig(before)
                rig.field.movesByCharacter = byCharacter
                rig.session.insertPhrase(head, tail: tail)
                #expect(rig.session.moveToPhraseCaret())
                #expect(rig.session.fixPhraseCaret() == (byCharacter && tail.count != tail.utf16.count))
                #expect(!rig.session.fixPhraseCaret(), "한 번만 바로잡는다")
                rig.session.textDidChange()
                #expect(rig.field.text == before + head + tail)
                #expect(rig.field.contextBefore == before + head)
                #expect(rig.session.canUndoRewrite)
                #expect(rig.session.moveToEndForUndo())
                #expect(rig.session.undoRewrite(verifiedBefore: true))
                #expect(rig.field.text == before)
                #expect(rig.log.words.isEmpty && rig.log.pairs.isEmpty)
            }
        }
    }

    @Test func typingAtTheMarkGoesThereAndDropsUndo() {
        let rig = Rig("앞 ")
        rig.session.insertPhrase("안녕, ", tail: "님")
        #expect(rig.session.moveToPhraseCaret())
        rig.type("gks")
        #expect(rig.field.text.hasPrefix("앞 안녕, ") && rig.field.text.hasSuffix("님"))
        #expect(rig.field.contextAfter == "님")
        #expect(!rig.session.canUndoRewrite)
        #expect(!rig.session.moveToEndForUndo())
    }

    /// 커서를 다른 곳으로 옮기면 되돌리지 않는다.
    @Test func hidesUndoAfterLeavingTheMark() {
        let rig = Rig("앞 ")
        rig.session.insertPhrase("가나", tail: "다라")
        #expect(rig.session.moveToPhraseCaret())
        for cursor in [0, 2, 3, 5] {
            rig.field.cursor = cursor
            #expect(!rig.session.canUndoRewrite, "\(cursor)")
            #expect(!rig.session.moveToEndForUndo())
        }
        #expect(rig.field.text == "앞 가나다라")
    }

    /// 옮기기 전에 다른 글을 쳤거나 커서가 떠났으면 옮기지 않는다. 커서를 옮기지 못해도 되돌릴 수 있다.
    @Test func staysWhenTheTextMovedOnBeforeTheCaret() {
        let typed = Rig()
        typed.session.insertPhrase("가", tail: "나")
        typed.type("a")
        #expect(!typed.session.moveToPhraseCaret())
        let moved = Rig()
        moved.session.insertPhrase("가", tail: "나")
        moved.field.cursor = 0
        #expect(!moved.session.moveToPhraseCaret())
        #expect(moved.field.cursor == 0)
        let still = Rig()
        still.session.insertPhrase("가", tail: "나")
        #expect(still.session.canUndoRewrite)
        #expect(still.session.undoRewrite(verifiedBefore: true))
        #expect(still.field.text.isEmpty)
        still.session.insertPhrase("가")
        #expect(!still.session.moveToPhraseCaret(), "커서 자리가 없는 문구")
    }

    /// 줄바꿈 바로 앞이 커서 자리일 때도 그 뒤에 다른 글이 생기면 되돌리지 않는다.
    @Test func hidesUndoWhenTextAppearsAfterTheMark() {
        let rig = Rig()
        rig.session.insertPhrase("안녕하세요", tail: "\n감사합니다")
        #expect(rig.session.moveToPhraseCaret())
        #expect(rig.session.canUndoRewrite)
        rig.field.text = "안녕하세요 추가\n감사합니다"
        rig.field.cursor = 5
        #expect(!rig.session.canUndoRewrite)
        #expect(!rig.session.moveToEndForUndo())
        #expect(rig.field.cursor == 5)
    }

    @Test func undoesLongTailWhenTheFieldCutsIt() {
        let rig = Rig("앞 ")
        rig.field.afterLimit = 100
        rig.session.insertPhrase("가", tail: String(repeating: "나다 ", count: 60))
        #expect(rig.session.moveToPhraseCaret())
        #expect(rig.session.canUndoRewrite)
        #expect(rig.session.moveToEndForUndo())
        #expect(rig.session.undoRewrite(verifiedBefore: true))
        #expect(rig.field.text == "앞 ")
    }

    @Test func replacesSelectionAndPutsTheCaretAtTheMark() {
        let rig = Rig("앞 고른 글")
        let target = InputSession.RewriteTarget(text: "고른 글", leading: "", trailing: "",
                                                isSelection: true, source: "고른 글")
        #expect(rig.session.rewrite(target, with: "가", tail: "나", selection: nil, verified: true, isPhrase: true))
        #expect(rig.session.moveToPhraseCaret())
        #expect(rig.field.text == "앞 가나")
        #expect(rig.field.contextBefore == "앞 가")
        #expect(rig.session.moveToEndForUndo())
        #expect(rig.session.undoRewrite(verifiedBefore: true))
        #expect(rig.field.text == "앞 고른 글")
    }

    @Test func replacesSelectionWithoutOuterSpacesAndUndoes() {
        let rig = Rig("앞 고른 글")
        rig.field.selection = 2..<6
        let target = InputSession.RewriteTarget(text: "고른 글", leading: "", trailing: "",
                                                isSelection: true, source: "고른 글")
        rig.field.selection = nil
        #expect(rig.session.rewrite(target, with: " 문구\n", selection: nil, verified: true, isPhrase: true))
        #expect(rig.field.text == "앞  문구\n")
        #expect(rig.session.undoRewrite())
        #expect(rig.field.text == "앞 고른 글")
        #expect(rig.log.words.isEmpty)
    }
}
