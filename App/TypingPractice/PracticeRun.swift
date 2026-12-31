import KeyboardCore
import SwiftUI
import UIKit

/// 연습 글을 담아 둘 뿐인 글 칸. 어디에도 저장하지 않는다.
@MainActor
private final class PracticeText: TextClient {
    var text = ""
    func insertText(_ text: String) { self.text += text }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
    var contextBefore: String? { text }
    var contextAfter: String? { nil }
}

/// 연습 한 번. 앱 안의 `KeyboardView`를 키보드 확장처럼 움직이고 누른 자리를 모은다.
@MainActor
@Observable
final class PracticeRun {
    let keyboard = KeyboardView()
    let sentences = TypingSentence.all
    private(set) var index = 0
    private(set) var typed = ""
    private(set) var strokeCount = 0
    private(set) var finished = false
    /// 홈 버튼이 있는 iPhone은 확장이 키보드 안에 지구본 키를 그리고 아래에 시스템 줄이 없다.
    let needsGlobe: Bool

    private let store = TypingStore()
    private var record = PracticeSession(date: Date(), doubleTapWindow: SharedSettings.doubleTap ? SharedSettings.doubleTapInterval.seconds : nil,
                                         method: TypingAnalysis.method)
    private var touches: [TouchRecord] = []
    private var start = 0.0
    private var field = PracticeText()
    private var input: InputSession?
    private var shift = ShiftState()

    var sentence: TypingSentence { sentences[index] }
    var isLast: Bool { index == sentences.count - 1 }
    /// 거의 치지 않고 넘기면 모두 ‘빠짐’이 되므로 절반은 쳐야 넘어간다.
    var canAdvance: Bool { strokeCount * 2 >= sentence.keys.count }

    init() {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        needsGlobe = window?.safeAreaInsets.bottom == 0
        // 지구본에는 동작을 붙이지 않아 눌러도 아무 일도 없다.
        keyboard.state.needsGlobe = needsGlobe
        keyboard.theme = SharedSettings.theme
        keyboard.spaceSwipeEnabled = SharedSettings.spaceSwipe
        keyboard.longPressEnabled = SharedSettings.longPress
        keyboard.showsHints = SharedSettings.longPressHints
        keyboard.splitEnabled = SharedSettings.landscapeSplit
        // 슬라이드 입력은 키 하나하나를 재는 데 맞지 않아 쓰지 않는다.
        keyboard.onAction = { [weak self] in self?.handle($0) }
        // 키보드 확장과 똑같이 고른다. 문맥은 연습 중에 실제로 들어간 글자다.
        keyboard.wordKeys = { [weak self] in self?.input?.keysBeforeCaret }
        keyboard.onTouchRecord = { [weak self] in self?.add($0) }
        keyboard.onTouchDown = { [weak self] in self?.tapHaptic() }
        keyboard.onMenuFeedback = { [weak self] in self?.tapHaptic() }
        keyboard.onSpaceArm = { [weak self] armed in if armed { self?.tapHaptic() } }
        show()
    }

    /// 지금 문장의 기록을 저장하고 다음 문장으로 간다.
    func next() {
        // VoiceOver처럼 누른 자리가 없으면 남기지 않는다.
        if !touches.isEmpty {
            record.sentences.append(SentenceLog(sentence: index, touches: touches))
            store.save(record)
        }
        if isLast {
            finished = true
        } else {
            index += 1
            show()
        }
    }

    private func show() {
        field = PracticeText()
        let input = InputSession(client: field)
        // 앱에서 친 글은 고치거나 배우지 않는다.
        input.conversionEnabled = false
        input.correctionEnabled = false
        input.suggestionsEnabled = false
        input.shortcutsEnabled = false
        input.doubleTapEnabled = SharedSettings.doubleTap
        input.doubleTapWindow = SharedSettings.doubleTapInterval.seconds
        input.layout = sentence.korean ? .korean : .english
        self.input = input
        shift.reset()
        typed = ""
        strokeCount = 0
        touches = []
        var state = keyboard.state
        state.korean = sentence.korean
        state.plane = .letters
        state.shifted = false
        state.capsLocked = false
        keyboard.state = state
        start = CACurrentMediaTime()
    }

    private func add(_ touch: TouchRecord) {
        var touch = touch
        touch.downTime -= start
        touch.upTime -= start
        touch.insertedTime = touch.insertedTime.map { $0 - start }
        // 앞 문장에서 누르고 있던 손가락은 버린다.
        if touch.downTime >= 0 { touches.append(touch) }
    }

    /// 키보드 확장의 `handle`에서 글자 입력에 필요한 것만 옮겼다. 지우기와 커서 옮기기는 하지 않는다.
    private func handle(_ action: KeyAction) {
        guard let input else { return }
        var state = keyboard.state
        switch action {
        case .letter(let letter):
            input.type(letter: shift.isUppercase ? Character(letter.uppercased()) : letter)
            shift.didTypeLetter()
            strokeCount += 1
        case .symbol(let text):
            input.type(symbol: text)
            strokeCount += 1
            if text == "'", state.plane != .letters { state.plane = .letters }
        case .space:
            input.space()
            strokeCount += 1
            state.plane = .letters
        case .newline:
            state.plane = .letters
        case .shift:
            shift.press(at: CACurrentMediaTime())
            if state.korean { shift.unlock() }
        case .shiftRelease:
            shift.release()
        case .language:
            state.korean.toggle()
            state.plane = .letters
            shift.reset()
            input.layout = state.korean ? .korean : .english
        case .numbers: state.plane = .numbers
        case .symbols: state.plane = .symbols
        case .letters: state.plane = .letters
        case .backspace, .deleteWord, .deletePress, .cancelDelete, .deleteLine, .globe:
            break
        }
        state.shifted = shift.isUppercase
        state.capsLocked = shift.mode == .locked
        keyboard.state = state
        typed = field.text
    }

    private func tapHaptic() {
        guard SharedSettings.haptics else { return }
        UIImpactFeedbackGenerator(style: SharedSettings.hapticStrength.style, view: keyboard).impactOccurred()
    }
}

/// `KeyboardView`를 SwiftUI에 놓는다.
struct PracticeKeyboard: UIViewRepresentable {
    let keyboard: KeyboardView

    /// 순정 테마에서 시스템이 키보드 아래에 까는 색.
    static let background = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 1) : UIColor(red: 0.82, green: 0.83, blue: 0.85, alpha: 1) })
    /// 키보드 확장 아래에 시스템이 두는 지구본 줄의 높이(화면 끝 874pt − 키보드 끝 799pt).
    static let systemRow: CGFloat = 75

    private final class Host: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            // 확장처럼, 화면 가장자리 키의 터치가 시스템 제스처 때문에 늦어지지 않게 한다.
            window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            subviews.first?.frame = bounds
        }
    }

    func makeUIView(context: Context) -> UIView {
        let host = Host()
        host.addSubview(keyboard)
        return host
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
