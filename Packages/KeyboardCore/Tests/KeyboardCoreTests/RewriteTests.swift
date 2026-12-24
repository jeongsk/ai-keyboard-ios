import Testing
@testable import KeyboardCore

/// 선택과 커서 위치까지 다루는 글 칸.
@MainActor
private final class RewriteField: TextClient {
    private(set) var text: String
    private var history: [String]
    private(set) var cursor: Int
    private var selectionRange: Range<Int>?
    var lag = 0
    var hidesContext = false
    /// 문맥을 뒤에서 이만큼만 준다.
    var limit = Int.max
    private(set) var inserts: [String] = []
    private(set) var deletes = 0

    init(_ text: String) {
        self.text = text
        history = [text]
        cursor = text.count
    }

    private func index(_ offset: Int) -> String.Index {
        text.index(text.startIndex, offsetBy: offset)
    }

    var selectedText: String? {
        guard let range = selectionRange else { return nil }
        return String(text[index(range.lowerBound)..<index(range.upperBound)])
    }

    /// 글 안에서 처음 나오는 부분을 선택한다.
    func select(_ part: String) {
        guard let range = text.range(of: part) else { return }
        let lower = text.distance(from: text.startIndex, to: range.lowerBound)
        let upper = text.distance(from: text.startIndex, to: range.upperBound)
        selectionRange = lower..<upper
        cursor = lower
    }

    func insertText(_ s: String) {
        inserts.append(s)
        let range = selectionRange ?? cursor..<cursor
        selectionRange = nil
        let lower = index(range.lowerBound)
        let upper = index(range.upperBound)
        text.replaceSubrange(lower..<upper, with: s)
        cursor = range.lowerBound + s.count
        history.append(text)
    }

    func deleteBackward() {
        deletes += 1
        if let range = selectionRange {
            let lower = index(range.lowerBound)
            let upper = index(range.upperBound)
            selectionRange = nil
            text.removeSubrange(lower..<upper)
            cursor = range.lowerBound
        } else if cursor > 0 {
            let end = index(cursor)
            let start = text.index(before: end)
            text.removeSubrange(start..<end)
            cursor -= 1
        }
        history.append(text)
    }

    var contextBefore: String? {
        if hidesContext { return nil }
        if let range = selectionRange {
            return String(text.prefix(range.lowerBound).suffix(limit))
        }
        if lag == 0 {
            return String(text.prefix(cursor).suffix(limit))
        }
        let snapshot = history[max(0, history.count - 1 - lag)]
        return String(snapshot.suffix(limit))
    }

    var contextAfter: String? {
        if hidesContext { return nil }
        let start = selectionRange?.upperBound ?? cursor
        return String(text.dropFirst(start))
    }

    /// 앱이 우리 몰래 글을 바꾼 것.
    func replace(_ new: String) {
        text = new
        history = [new]
        selectionRange = nil
        cursor = new.count
    }
}

@MainActor
private final class RewriteClock { var now = 0.0 }

@MainActor @Test func rewritesAndUndoes() throws {
    let field = RewriteField("안녕하세요")
    let session = InputSession(client: field)
    session.layout = .korean
    let target = try #require(session.rewriteTarget(selection: nil))
    #expect(target.text == "안녕하세요")
    #expect(target.leading.isEmpty && target.trailing.isEmpty)
    #expect(!target.isSelection)
    #expect(target.source == "안녕하세요")

    #expect(session.rewrite(target, with: "반갑습니다", selection: nil))
    #expect(field.text == "반갑습니다")
    #expect(session.canUndoRewrite)
    #expect(session.undoRewrite())
    #expect(field.text == "안녕하세요")
    #expect(!session.canUndoRewrite)
    #expect(!session.undoRewrite())
}

@MainActor @Test func preservesSurroundingWhitespace() throws {
    let original = "  \n고칠 글\n  "
    let field = RewriteField(original)
    let session = InputSession(client: field)
    let target = try #require(session.rewriteTarget(selection: nil))
    #expect(target.leading == "  \n")
    #expect(target.text == "고칠 글")
    #expect(target.trailing == "\n  ")
    #expect(target.source == original)

    #expect(session.rewrite(target, with: "바꾼 글", selection: nil))
    #expect(field.text == "  \n바꾼 글\n  ")
    #expect(session.undoRewrite())
    #expect(field.text == original)

    // 공백만 있는 글은 바꿀 대상이 아니다.
    let blank = RewriteField(" \n ")
    let blankSession = InputSession(client: blank)
    #expect(blankSession.rewriteTarget(selection: nil) == nil)
}

@MainActor @Test func rewritesAndUndoesSelection() throws {
    let field = RewriteField("앞부분 바꿀 글 뒤부분")
    field.select("바꿀 글")
    let session = InputSession(client: field)
    let target = try #require(session.rewriteTarget(selection: field.selectedText))
    #expect(target.isSelection)
    #expect(target.text == "바꿀 글")
    #expect(target.source == "바꿀 글")

    #expect(session.rewrite(target, with: "새 글", selection: field.selectedText))
    #expect(field.text == "앞부분 새 글 뒤부분")
    #expect(field.inserts == ["새 글"])
    #expect(field.deletes == 0)
    #expect(session.canUndoRewrite)
    #expect(session.undoRewrite())
    #expect(field.text == "앞부분 바꿀 글 뒤부분")
}

@MainActor @Test func rewritesAndUndoesLongText() throws {
    let original = String(repeating: "가", count: 1000)
    let result = String(repeating: "나", count: 1000)
    let field = RewriteField(original)
    let session = InputSession(client: field)
    let target = try #require(session.rewriteTarget(selection: nil))
    #expect(target.text.count == 1000)

    #expect(session.rewrite(target, with: result, selection: nil))
    #expect(field.text == result)
    #expect(session.canUndoRewrite)
    #expect(session.undoRewrite())
    #expect(field.text == original)
}

@MainActor @Test func keepsEmoji() throws {
    let original = "가족 👨‍👩‍👧 사진"
    let field = RewriteField(original)
    let session = InputSession(client: field)
    let target = try #require(session.rewriteTarget(selection: nil))

    #expect(session.rewrite(target, with: "우리 👨‍👩‍👧", selection: nil))
    #expect(field.text == "우리 👨‍👩‍👧")
    #expect(session.undoRewrite())
    #expect(field.text == original)
}

@MainActor @Test func refusesWhenTextChanged() throws {
    let field = RewriteField("원래 글")
    let session = InputSession(client: field)
    let target = try #require(session.rewriteTarget(selection: nil))
    field.replace("다른 글")

    #expect(!session.rewrite(target, with: "바뀐 글", selection: nil))
    #expect(field.text == "다른 글")
    #expect(field.inserts.isEmpty && field.deletes == 0)
    #expect(!session.canUndoRewrite)
}

@MainActor @Test func refusesWhenSelectionAppears() throws {
    let field = RewriteField("원래 글")
    let session = InputSession(client: field)
    let target = try #require(session.rewriteTarget(selection: nil))
    field.select("원래 글")

    #expect(!session.rewrite(target, with: "바뀐 글", selection: field.selectedText))
    #expect(field.text == "원래 글")

    // 선택 대상이 바뀌어도 거절한다.
    let selectedField = RewriteField("바꿀 글")
    selectedField.select("바꿀 글")
    let selectedSession = InputSession(client: selectedField)
    let selectedTarget = try #require(selectedSession.rewriteTarget(selection: selectedField.selectedText))
    #expect(!selectedSession.rewrite(selectedTarget, with: "새 글", selection: "바꿀"))
    #expect(selectedField.text == "바꿀 글")
}

@MainActor @Test(arguments: [
    "type", "space", "newline", "backspace", "deleteWord",
    "pressDelete", "deleteLine", "accept", "keepTyped",
])
func nextKeyClearsUndo(_ action: String) throws {
    let field = RewriteField("원래 글")
    let session = InputSession(client: field)
    let target = try #require(session.rewriteTarget(selection: nil))
    #expect(session.rewrite(target, with: "바꾼 글", selection: nil))
    #expect(session.canUndoRewrite)

    switch action {
    case "type": session.type(letter: "a")
    case "space": session.space()
    case "newline": session.newline()
    case "backspace": session.backspace()
    case "deleteWord": session.deleteWord()
    case "pressDelete": session.pressDelete()
    case "deleteLine": session.deleteLine()
    case "accept": session.accept("후보")
    case "keepTyped": session.keepTyped()
    default: Issue.record("알 수 없는 동작: \(action)")
    }

    #expect(!session.canUndoRewrite, "\(action)")
    #expect(!session.undoRewrite(), "\(action)")
}

@MainActor @Test func resetClearsUndo() throws {
    let field = RewriteField("원래 글")
    let session = InputSession(client: field)
    let target = try #require(session.rewriteTarget(selection: nil))
    #expect(session.rewrite(target, with: "바꾼 글", selection: nil))

    session.reset()
    #expect(!session.canUndoRewrite)
    #expect(!session.undoRewrite())
    #expect(field.text == "바꾼 글")
}

@MainActor @Test func sentFieldClearsUndo() throws {
    let clock = RewriteClock()
    let field = RewriteField("원래 글")
    let session = InputSession(client: field, now: { clock.now })
    let target = try #require(session.rewriteTarget(selection: nil))
    #expect(session.rewrite(target, with: "바꾼 글", selection: nil))

    // 보내기로 칸이 비었다.
    field.replace("")
    clock.now += 1
    session.textDidChange()
    #expect(!session.canUndoRewrite)
    #expect(!session.undoRewrite())
    #expect(field.text == "")
}

@MainActor @Test func lateContextKeepsUndo() throws {
    let clock = RewriteClock()
    let field = RewriteField("원래 글")
    let session = InputSession(client: field, now: { clock.now })
    let target = try #require(session.rewriteTarget(selection: nil))
    #expect(session.rewrite(target, with: "바꾼 글", selection: nil))

    // 늦게 도착한 옛 문맥이 외부 변경처럼 보여도 되돌리기 정보는 남는다.
    field.lag = 100
    clock.now += 1
    session.textDidChange()
    field.lag = 0

    #expect(session.canUndoRewrite)
    #expect(session.undoRewrite())
    #expect(field.text == "원래 글")
}

@MainActor @Test func typesKoreanAfterRewrite() throws {
    let field = RewriteField("원래 ")
    let session = InputSession(client: field)
    session.layout = .korean
    let target = try #require(session.rewriteTarget(selection: nil))
    #expect(target.text == "원래" && target.trailing == " ")

    #expect(session.rewrite(target, with: "바꾼", selection: nil))
    #expect(field.text == "바꾼 ")
    for key in "dkssud" { session.type(letter: key) }
    #expect(field.text == "바꾼 안녕")
    #expect(!session.canUndoRewrite)
}

@MainActor @Test func handlesParagraphTruncatedContext() throws {
    let field = RewriteField("원래 글")
    let session = InputSession(client: field)
    let target = try #require(session.rewriteTarget(selection: nil))
    #expect(session.rewrite(target, with: "첫줄\n둘째줄", selection: nil))
    #expect(field.text == "첫줄\n둘째줄")

    // 앱이 마지막 문단만 문맥으로 준다.
    field.limit = "둘째줄".count
    #expect(field.contextBefore == "둘째줄")
    #expect(session.canUndoRewrite)
    #expect(session.undoRewrite())
    #expect(field.text == "원래 글")
}

@MainActor @Test func doesNotLearnRewrite() throws {
    let field = RewriteField("원래 글")
    let session = InputSession(client: field)
    var learned: [String] = []
    var retracted: [String] = []
    session.onWord = { learned.append($0) }
    session.onRetractWord = { retracted.append($0) }

    let target = try #require(session.rewriteTarget(selection: nil))
    #expect(session.rewrite(target, with: "바꾼 글", selection: nil))
    #expect(session.undoRewrite())
    #expect(learned.isEmpty && retracted.isEmpty)
}
