import KeyboardCore
import KeyOdds
import UIKit
import XCTest

/// 키 경계 보정: 누른 점을 3pt 올리고, 글자 키를 새로 누를 때 낱말 확률로 옆 키를 고른다.
@MainActor
final class KeyOddsViewTests: XCTestCase {
    private var view: KeyboardView!
    private var actions: [KeyAction] = []
    private var word: String? = "th"
    private final class Finger {}

    override func setUp() async throws {
        view = KeyboardView()
        actions = []
        word = "th"
        view.state.korean = false
        view.onAction = { [unowned self] in actions.append($0) }
        view.wordKeys = { [unowned self] in word }
        view.isVoiceOverRunning = { false }
        resize(402)
    }

    private func resize(_ width: CGFloat) {
        view.frame = CGRect(x: 0, y: 0, width: width, height: view.preferredHeight(width: width))
        view.layoutIfNeeded()
    }

    private func frame(_ id: String) -> CGRect {
        view.subviews.first { $0.accessibilityIdentifier == id && !$0.isHidden }!.frame
    }

    private func center(_ id: String) -> CGPoint { CGPoint(x: frame(id).midX, y: frame(id).midY) }

    /// w의 e 쪽 가장자리. 3pt 올리면 높이가 가운데가 된다.
    private var nearE: CGPoint { CGPoint(x: frame("w").maxX - 1, y: frame("w").midY + 3) }

    @discardableResult
    private func tap(_ point: CGPoint, moves: [CGPoint] = []) -> [KeyAction] {
        actions = []
        let finger = Finger()
        view.touchDown(ObjectIdentifier(finger), at: point)
        for move in moves { view.touchMove(ObjectIdentifier(finger), to: move) }
        view.touchUp(ObjectIdentifier(finger))
        return actions
    }

    func testThePointIsLiftedThreePoints() {
        // q 아래, a 쪽 빈틈. 누른 자리로는 a가 가깝고 3pt 올리면 q가 가깝다.
        word = nil // 낱말 확률 없이 올리기만 본다.
        let point = CGPoint(x: frame("q").midX, y: frame("q").maxY + 7)
        XCTAssertEqual(tap(point), [.letter("q")])
        view.isVoiceOverRunning = { true }
        XCTAssertEqual(tap(point), [.letter("a")], "VoiceOver에서는 짚은 키 그대로")
    }

    func testTheBarUsesThePressedPoint() {
        XCTAssertEqual(tap(CGPoint(x: center("q").x, y: KeyboardView.barHeight - 0.5)), [])
        XCTAssertEqual(tap(CGPoint(x: center("q").x, y: KeyboardView.barHeight + 1)), [.letter("q")])
    }

    func testTheLikelierNeighborIsTypedAndRecordedWhereTheFingerWas() {
        var records: [TouchRecord] = []
        view.onTouchRecord = { records.append($0) }
        XCTAssertEqual(tap(nearE), [.letter("e")])
        XCTAssertEqual(records.map(\.down), [nearE])
        XCTAssertEqual(records.map(\.downKey), ["e"])
        XCTAssertEqual(records.map(\.keyFrame), [frame("e")])
    }

    func testNothingChangesWithoutAWord() {
        word = nil
        XCTAssertEqual(tap(nearE), [.letter("w")])
        word = "th"
        view.wordKeys = nil
        XCTAssertEqual(tap(nearE), [.letter("w")])
    }

    func testVoiceOverTypesTheTouchedKey() {
        view.isVoiceOverRunning = { true }
        XCTAssertEqual(tap(nearE), [.letter("w")])
    }

    /// 손끝이 조금 흔들려도 고른 키가 남고, 끌고 가면 끌어간 키가 들어간다.
    func testSlippingKeepsTheChosenKeyAndDraggingDoesNotCorrect() {
        XCTAssertEqual(tap(nearE, moves: [CGPoint(x: nearE.x - 1, y: nearE.y + 1)]), [.letter("e")])
        XCTAssertEqual(tap(nearE, moves: [center("q")]), [.letter("q")])
        XCTAssertEqual(tap(center("a"), moves: [nearE]), [.letter("w")])
    }

    /// 위아래 줄로 바꿔 골라 누른 점이 그 키에서 먼 때도, 작은 흔들림에는 남는다.
    func testSlippingAfterACorrectionAcrossRows() {
        word = ""
        view.wordKeys = { "" }
        for x in stride(from: frame("a").minX, through: frame("a").maxX, by: 2) {
            for y in stride(from: frame("q").maxY + 1, through: frame("q").maxY + 16, by: 1) {
                let point = CGPoint(x: x, y: y)
                let first = tap(point)
                XCTAssertEqual(tap(point, moves: [CGPoint(x: x, y: y + 1)]), first, "\(point)")
            }
        }
    }

    func testShiftedAndKoreanKeysAreCorrected() {
        view.state.shifted = true
        XCTAssertEqual(tap(nearE), [.letter("e")])
        view.state = KeyboardState()
        word = "dkssud"
        // ㄹ(f)의 ㅎ(g) 쪽 가장자리.
        XCTAssertEqual(tap(CGPoint(x: frame("f").maxX - 1, y: frame("f").midY + 3)), [.letter("g")])
        word = "zz"
        XCTAssertEqual(tap(CGPoint(x: frame("f").maxX - 1, y: frame("f").midY + 3)), [.letter("f")])
    }

    func testOtherPlanesAreNotAsked() {
        view.state.plane = .numbers
        view.wordKeys = { XCTFail("숫자판에서는 낱말을 읽지 않는다"); return "" }
        XCTAssertEqual(tap(center("1")), [.symbol("1")])
    }

    /// 가운데를 누르면 어떤 낱말 뒤에서도 그 키가 들어간다.
    func testEveryKeyCenterTypesThatKey() {
        let words = ["", "a", "th", "dk", "dkssud", "qqqq", "hell", "rk", "zzzz"]
        for (width, split) in [(375.0, false), (402.0, false), (440.0, false), (874.0, true), (667.0, true)] {
            view.splitEnabled = split
            resize(width)
            for korean in [true, false] {
                view.state.korean = korean
                for letter in "qwertyuiopasdfghjklzxcvbnm" {
                    for context in words {
                        word = context
                        XCTAssertEqual(tap(center(String(letter))), [.letter(letter)], "\(width) \(korean) \(context) \(letter)")
                    }
                }
            }
        }
    }

    /// 주소·이메일·암호 칸과 자동 바꾸기를 끈 칸에서는 다시 고르지 않는다.
    func testSensitiveFieldsAreNotCorrected() {
        func off(plain: Bool = false, secure: Bool = false, autocorrection: UITextAutocorrectionType = .default,
                 type: UITextContentType? = nil) -> Bool {
            KeyboardViewController.isSensitive(isPlain: plain, isSecure: secure, autocorrection: autocorrection, contentType: type)
        }
        XCTAssertFalse(off())
        XCTAssertFalse(off(type: .name))
        XCTAssertTrue(off(plain: true))
        XCTAssertTrue(off(secure: true))
        XCTAssertTrue(off(autocorrection: .no))
        XCTAssertTrue(off(type: .password))
        XCTAssertTrue(off(type: .emailAddress))
    }

    /// 문맥은 `InputSession`에서 읽어, 지운 뒤에도 맞는다.
    func testTheWordComesFromTheTypedText() {
        final class Field: TextClient {
            var text = ""
            func insertText(_ s: String) { text += s }
            func deleteBackward() { if !text.isEmpty { text.removeLast() } }
            var contextBefore: String? { text }
            var contextAfter: String? { "" }
        }
        let field = Field()
        let input = InputSession(client: field)
        input.layout = .english
        view.wordKeys = { input.keysBeforeCaret }
        view.onAction = { if case .letter(let letter) = $0 { input.type(letter: letter) } }
        tap(center("t"))
        tap(center("h"))
        tap(nearE)
        XCTAssertEqual(field.text, "the")
        input.backspace()
        tap(nearE)
        XCTAssertEqual(field.text, "the")
    }
}
