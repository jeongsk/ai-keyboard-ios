import KeyboardCore
import UIKit
#if canImport(LanguageDetector)
import LanguageDetector
#endif

// 절대 규칙: 사용자가 입력한 글은 로그, print, 파일에 남기지 않는다(예외 단어 목록 제외).
final class KeyboardViewController: UIInputViewController {
    private let keyboard = KeyboardView()
    private lazy var session = InputSession(client: ProxyClient(controller: self))
    private var shift = ShiftState()
    private let impact = UIImpactFeedbackGenerator(style: .light)
    private var haptics = false
    private var fieldType: UIKeyboardType?
    private var documentID: UUID?
    private var loadingDetector = false
    /// 자동 대문자를 마지막으로 맞춘 글. 같은 글이면 사용자가 누른 shift를 덮어쓰지 않는다.
    private var capitalizedFor: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboard.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keyboard)
        let height = keyboard.heightAnchor.constraint(equalToConstant: KeyboardView.height)
        height.priority = .init(999)
        NSLayoutConstraint.activate([
            height,
            keyboard.topAnchor.constraint(equalTo: view.topAnchor),
            keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        keyboard.onAction = { [unowned self] in handle($0) }
        keyboard.onTouchDown = { [unowned self] in
            UIDevice.current.playInputClick()
            if haptics { impact.impactOccurred() }
        }
        keyboard.onCursorMove = { [unowned self] in textDocumentProxy.adjustTextPosition(byCharacterOffset: $0) }
        keyboard.onCursorEnd = { [unowned self] in
            session.reset()
            update()
        }
        keyboard.onNotice = { [unowned self] in
            session.undo()
            update()
        }
        keyboard.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        keyboard.state.korean = UserDefaults.standard.object(forKey: "korean") as? Bool ?? true
        session.layout = keyboard.state.korean ? .korean : .english
        session.onException = { word in
            if !SharedSettings.exceptions.contains(word) { SharedSettings.exceptions.append(word) }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        session.exceptions = Set(SharedSettings.exceptions)
        haptics = hasFullAccess && SharedSettings.haptics
        fieldType = nil
        session.reset()
        configure()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 화면 가장자리 키의 터치가 시스템 제스처 때문에 늦어지지 않게 한다.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
        loadDetector()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        keyboard.state.needsGlobe = needsInputModeSwitchKey
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        session.textDidChange()
        configure()
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        session.textDidChange()
    }

    /// 글 칸에 맞춘다. 칸이 바뀌었을 때만 판을 새로 고른다.
    private func configure() {
        let proxy = textDocumentProxy
        let type = proxy.keyboardType ?? .default
        var state = keyboard.state
        if type != fieldType || proxy.documentIdentifier != documentID {
            fieldType = type
            documentID = proxy.documentIdentifier
            session.reset()
            shift.reset()
            capitalizedFor = nil
            state.plane = .letters
            switch type {
            case .numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad, .numbersAndPunctuation:
                state.plane = .numbers
            case .URL, .emailAddress, .webSearch, .asciiCapable:
                if type != .webSearch {
                    state.korean = false
                    session.layout = .english
                }
            default:
                state.korean = UserDefaults.standard.object(forKey: "korean") as? Bool ?? true
                session.layout = state.korean ? .korean : .english
            }
        }
        let plain: Bool = switch type {
        case .URL, .emailAddress, .numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad, .numbersAndPunctuation: true
        default: false
        }
        session.conversionEnabled = SharedSettings.autoConvert && !plain
        state.returnType = proxy.returnKeyType ?? .default
        keyboard.overrideUserInterfaceStyle = proxy.keyboardAppearance == .dark ? .dark : .unspecified
        keyboard.state = state
        update()
    }

    private var capitalization: Capitalization {
        // 주소·이메일 칸은 자동 대문자를 하지 않는다.
        if let type = textDocumentProxy.keyboardType, type == .URL || type == .emailAddress { return .none }
        return switch textDocumentProxy.autocapitalizationType ?? .sentences {
        case .none: .none
        case .words: .words
        case .allCharacters: .all
        default: .sentences
        }
    }

    private func handle(_ action: KeyAction) {
        var state = keyboard.state
        var converts = false
        switch action {
        case .letter(let letter):
            let upper = shift.isUppercase
            session.type(letter: upper ? Character(letter.uppercased()) : letter,
                         autoCapitalized: upper && !shift.isHeld && shift.isAutomatic)
            shift.didTypeLetter()
        case .symbol(let text):
            session.type(symbol: text)
            converts = true
            if text == "'", state.plane != .letters { state.plane = .letters }
        case .space:
            session.space()
            converts = true
            state.plane = .letters
        case .newline:
            session.newline()
            converts = true
            state.plane = .letters
        case .backspace:
            session.backspace()
        case .shift:
            shift.press(at: CACurrentMediaTime())
            if state.korean { shift.unlock() }
        case .shiftRelease:
            let before = shift.mode
            shift.release()
            // 누른 채 친 뒤라면 지금 글에 맞춰 자동 대문자를 다시 판단한다.
            if before != shift.mode { capitalizedFor = nil }
        case .language:
            state.korean.toggle()
            state.plane = .letters
            shift.reset()
            capitalizedFor = nil
            session.layout = state.korean ? .korean : .english
            UserDefaults.standard.set(state.korean, forKey: "korean")
        case .numbers: state.plane = .numbers
        case .symbols: state.plane = .symbols
        case .letters: state.plane = .letters
        case .globe: break
        }
        keyboard.state = state
        if converts, let done = session.lastConversion {
            keyboard.showNotice("\(done.converted) ← \(done.original)")
        }
        update(applyingCapitalization: action != .shift)
    }

    /// shift 표시와 알림 줄을 지금 상태에 맞춘다.
    private func update(applyingCapitalization: Bool = true) {
        var state = keyboard.state
        if applyingCapitalization {
            if state.korean {
                if shift.isAutomatic { shift.reset() }
            } else {
                let context = session.context
                if context != capitalizedFor {
                    capitalizedFor = context
                    shift.applyAutomatic(capitalization.shouldCapitalize(after: context))
                }
            }
        }
        state.shifted = shift.isUppercase
        state.capsLocked = shift.mode == .locked
        keyboard.state = state
        if session.lastConversion == nil { keyboard.showNotice(nil) }
    }

    /// 첫 화면이 뜬 뒤 배경에서 읽는다. 준비 전이나 실패하면 변환 없이 입력한다.
    private func loadDetector() {
        #if canImport(LanguageDetector)
        guard !loadingDetector else { return }
        loadingDetector = true
        Task { [weak self] in
            guard let detector = await Task.detached(priority: .utility, operation: { try? LanguageDetector() }).value else { return }
            self?.session.converter = { keys, typedOn, previous in
                detector.conversion(keys: keys,
                                    typedOn: typedOn == .korean ? .korean : .english,
                                    previous: previous.map { $0 == .korean ? .korean : .english })
            }
        }
        #endif
    }
}

private struct ProxyClient: TextClient {
    unowned let controller: UIInputViewController
    func insertText(_ text: String) { controller.textDocumentProxy.insertText(text) }
    func deleteBackward() { controller.textDocumentProxy.deleteBackward() }
    var contextBefore: String? { controller.textDocumentProxy.documentContextBeforeInput }
    var contextAfter: String? { controller.textDocumentProxy.documentContextAfterInput }
}
