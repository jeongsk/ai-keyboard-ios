import AIText
import KeyboardCore
import UIKit
#if canImport(LanguageDetector)
import LanguageDetector
#endif

// 절대 규칙: 사용자가 입력한 글은 로그, print, 파일에 남기지 않는다.
// 예외는 다섯: 되돌린 단어(예외 목록), 자주 쓰는 단어와 횟수, 이어 쓴 두 단어와 횟수, 최근 쓴 이모지, 사용자가 붙여넣기로 담은 글(1시간, 기본 꺼짐).
// 단어와 조합은 "자주 쓰는 단어 기억하기"가 켜져 있고 민감한 칸이 아닐 때만 저장한다.
// 조합으로 쓴 내용을 일부 짐작할 수 있으므로 문장, 차례, 시각은 저장하지 않는다.
// AI 요청도 사용자가 다듬기·말투·번역을 누를 때만 외부로 보낸다.
final class KeyboardViewController: UIInputViewController {
    private let keyboard = KeyboardView()
    private lazy var session = InputSession(client: ProxyClient(controller: self))
    private var shift = ShiftState()
    /// 진동을 쓸 수 없거나 껐으면 nil.
    private var impact: UIImpactFeedbackGenerator?
    private var impactStrength: HapticStrength?
    private var fieldType: UIKeyboardType?
    private var documentID: UUID?
    private var loadingDetector = false
    /// 자동 대문자를 마지막으로 맞춘 글. 같은 글이면 사용자가 누른 shift를 덮어쓰지 않는다.
    private var capitalizedFor: String?

    private var engine: SuggestionEngine?
    /// 계산 중이거나 마지막으로 계산한 단어와 그 결과.
    private var requested: InputSession.Word?
    private var candidates: [String] = []
    private var suggestionTask: Task<Void, Never>?
    private var userDictionary = UserDictionary()
    private var learned: [String: Int] = [:]
    private var pairs = LearnedPairs()
    /// 텍스트 대치와 연락처 이름. 메모리에만 둔다.
    private var lexiconWords: [String] = []
    private var lexiconShortcuts: [String: String] = [:]
    /// 슬라이드 입력을 켰을 때만 읽는다.
    private var slideEngine: SlideEngine?
    private var loadingSlide = false
    /// 방금 넣은 슬라이드 단어와 다른 후보.
    private var slideWords: [String] = []
    private var slideFailed = false
    /// 선택한 글을 문구로 바꾸지 못했다. 다음 키를 칠 때까지 알린다.
    private var phraseFailed = false
    /// 방금 바꾼 것을 되돌리는 칸을 보여 주는 동안.
    private var showsUndo = false
    private var lineArmed = false
    private var undoTimer: Timer?
    /// AI 요청은 한 번에 하나만 둔다. 요청 번호가 다르면 늦게 온 결과를 버린다.
    private var aiTask: Task<Void, Never>?
    private var aiRequestID = 0
    /// 결과를 받은 뒤 '바꾸기'까지 메모리에만 둔다.
    private var aiTarget: InputSession.RewriteTarget?
    private var aiResult: String?
    private var aiLastTask: AITask?
    /// 답장할 받은 메시지. 화면을 닫거나 답장을 넣으면 지운다.
    private var aiMessage: String?
    /// 파일 읽기·쓰기는 키 입력 밖에서 차례대로 한다.
    private let storeQueue = DispatchQueue(label: "user-store", qos: .utility)
    /// 커서를 뺐다 되돌리는 동안 문맥이 잠시 옛 값으로 보일 수 있다.
    private var settling = false
    private let caret = CaretMover()
    private var heightConstraint: NSLayoutConstraint?

    /// iOS가 `view`를 놓지 않아, 떼지 않으면 뜰 때마다 자판이 하나씩 남는다.
    /// 잠깐 사라졌다 다시 나타날 때 비지 않도록 `viewWillDisappear`가 아니라 여기서 뗀다.
    isolated deinit {
        caret.cancel()
        keyboard.disconnect()
        keyboard.removeFromSuperview()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboard.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keyboard)
        let height = keyboard.heightAnchor.constraint(equalToConstant: KeyboardView.height)
        height.priority = .init(999)
        heightConstraint = height
        NSLayoutConstraint.activate([
            height,
            keyboard.topAnchor.constraint(equalTo: view.topAnchor),
            keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        keyboard.onAction = { [unowned self] in handle($0) }
        // 주소·이메일·암호 칸과 자동 바꾸기를 끈 칸에서는 누른 키를 낱말 확률로 다시 고르지 않는다.
        // 이모지를 찾는 동안에는 글 칸의 낱말이 치는 낱말이 아니다.
        keyboard.wordKeys = { [weak self] in
            guard let self, emojiQuery == nil,
                  Self.correctsKeys(isSensitive: isSensitiveField, contentType: textDocumentProxy.textContentType ?? nil)
            else { return nil }
            return session.keysBeforeCaret
        }
        keyboard.onTouchDown = { [unowned self] in
            caret.cancel()
            UIDevice.current.playInputClick()
            tapHaptic()
        }
        keyboard.onCursorMove = { [unowned self] in
            // 이모지를 찾는 동안에는 글 칸을 건드리지 않는다.
            guard emojiQuery == nil else { return }
            caret.move(dx: $0, dy: $1)
        }
        keyboard.onCursorEnd = { [unowned self] in
            guard emojiQuery == nil else { return }
            caret.finish { [unowned self] in
                session.reset()
                update()
            }
        }
        caret.context = { [unowned self] in
            (textDocumentProxy.documentContextBeforeInput ?? "", textDocumentProxy.documentContextAfterInput ?? "")
        }
        caret.adjust = { [unowned self] in textDocumentProxy.adjustTextPosition(byCharacterOffset: $0) }
        caret.document = { [unowned self] in documentID }
        keyboard.onBar = { [unowned self] in tapBar($0) }
        keyboard.onSlide = { [unowned self] in handleSlide($0) }
        keyboard.onAI = { [unowned self] in handleAI($0) }
        keyboard.canSwipeDelete = { [unowned self] in emojiQuery == nil && session.canSwipeDelete }
        keyboard.onLineArm = { [unowned self] armed in
            lineArmed = armed
            if armed { tapHaptic() }
            showBar()
        }
        keyboard.onSpaceArm = { [unowned self] armed in
            if armed { tapHaptic() }
        }
        keyboard.onMenuFeedback = { [unowned self] in tapHaptic() }
        keyboard.onMenu = { [unowned self] in openMenuItem($0) }
        keyboard.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        keyboard.state.korean = UserDefaults.standard.object(forKey: "korean") as? Bool ?? true
        session.layout = keyboard.state.korean ? .korean : .english
        session.onWord = { [unowned self] in learn($0) }
        session.onRetractWord = { [unowned self] word in
            guard allowsLearning else { return }
            let store = SharedSettings.userStore
            storeQueue.async { store.retract(word) }
        }
        session.onPair = { [unowned self] in learnPair($0, $1) }
        session.onRetractPair = { [unowned self] in retractPair($0, $1) }
        // 응답은 배경 큐에서 오므로 주 액터에 묶이지 않게 한다.
        requestSupplementaryLexicon { @Sendable [weak self] lexicon in
            let entries = lexicon.entries.map { (input: $0.userInput, text: $0.documentText) }
            Task { @MainActor in
                guard let self else { return }
                self.lexiconWords = entries.filter { $0.input == $0.text }.map(\.text)
                self.lexiconShortcuts = Dictionary(entries.filter { $0.input != $0.text }.map { ($0.input, $0.text) },
                                                   uniquingKeysWith: { first, _ in first })
                self.applyUserWords()
            }
        }
        session.onExceptionRemoved = { word in SharedSettings.exceptions.removeAll { $0 == word } }
        session.onException = { [unowned self] word in
            guard !isSensitiveField else { return }
            if !SharedSettings.exceptions.contains(word) { SharedSettings.exceptions.append(word) }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        session.exceptions = Set(SharedSettings.exceptions)
        refreshHaptics()
        keyboard.theme = SharedSettings.theme
        fieldType = nil
        session.reset()
        slideFailed = false
        phraseFailed = false
        // 앱에서 고친 사전은 다음에 뜰 때 반영한다.
        userDictionary = SharedSettings.userStore.dictionary
        learned = SharedSettings.learning ? SharedSettings.userStore.learned : [:]
        loadPairs()
        applyUserWords()
        cleanClips()
        configure()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        caret.cancel()
        cancelAI()
        if keyboard.ai != .hidden { keyboard.ai = .hidden }
        keyboard.cover = nil
        endEmojiSearch()
        keyboard.closeMenu()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        refreshHaptics()
        #if DEBUG
        // 시험용: 진동이 안 울릴 때 전체 접근 여부를 확인한다.
        UserDefaults.standard.set(hasFullAccess, forKey: "debugFullAccess")
        #endif
        // 화면 가장자리 키의 터치가 시스템 제스처 때문에 늦어지지 않게 한다.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
        loadDetector()
        loadSuggester()
        captureClip()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        keyboard.state.needsGlobe = needsInputModeSwitchKey
        updateHeight()
    }

    /// 화면을 돌리거나 자판 나누기 설정이 바뀌면 높이도 바꾼다.
    private func updateHeight() {
        let height = keyboard.preferredHeight(width: view.bounds.width)
        if heightConstraint?.constant != height { heightConstraint?.constant = height }
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        caret.contextChanged()
        // 커서를 뺐다 되돌리는 동안의 중간 문맥으로 단어 상태나 AI 미리 보기를 취소하지 않는다.
        guard !settling else { return }
        session.textDidChange()
        configure()
        checkAIAfterTextChange()
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        caret.contextChanged()
        guard !settling else { return }
        session.textDidChange()
        checkAIAfterTextChange()
        // 선택한 글이 생기면 되돌리기 칸을 숨긴다.
        showBar()
    }

    /// Safari는 '전체 선택'을 알려 주지 않아(selectedText nil, 문맥은 옛 값) 첫 deleteBackward가 글 전체를 지운다.
    /// 커서를 한 글자 뒤로 뺐다 되돌려 선택을 풀고, 잠시 뒤 갱신된 문맥을 읽는다.
    /// -1과 +1을 붙여 부르면 Safari가 합쳐 선택이 풀리지 않으므로 사이에도 150ms를 둔다.
    /// -1 뒤 150ms 시점의 문맥을 돌려준다. `moveFirst`는 그 전에 커서를 옮기고, 옮겼으면 true를 준다.
    @discardableResult
    private func settleCaret(moveFirst: () -> Bool = { false }) async -> (before: String?, after: String?) {
        settling = true
        // 커서가 옮겨진 사이 친 글자가 엉뚱한 곳에 들어가지 않게 입력을 막는다.
        keyboard.isUserInteractionEnabled = false
        defer {
            keyboard.isUserInteractionEnabled = true
            settling = false
            configure()
        }
        if moveFirst() { try? await Task.sleep(for: .milliseconds(150)) }
        textDocumentProxy.adjustTextPosition(byCharacterOffset: -1)
        try? await Task.sleep(for: .milliseconds(150))
        let stepped = (before: textDocumentProxy.documentContextBeforeInput,
                       after: textDocumentProxy.documentContextAfterInput)
        textDocumentProxy.adjustTextPosition(byCharacterOffset: 1)
        try? await Task.sleep(for: .milliseconds(150))
        return stepped
    }

    /// 글 칸에 맞춘다. 칸이 바뀌었을 때만 판을 새로 고른다.
    private func configure() {
        let proxy = textDocumentProxy
        let type = proxy.keyboardType ?? .default
        var state = keyboard.state
        let identifier = fieldIdentifier
        if type != fieldType || identifier != documentID {
            fieldType = type
            documentID = identifier
            phraseFailed = false
            cancelAI()
            keyboard.ai = .hidden
            keyboard.cover = nil
            endEmojiSearch()
            keyboard.closeMenu()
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
        let plain = isPlainField
        // 주소·이메일·숫자 칸은 추천, 교정, 학습을 모두 끈다.
        let correctable = !plain && proxy.autocorrectionType != .no
        keyboard.spaceSwipeEnabled = SharedSettings.spaceSwipe
        if SharedSettings.slideTyping { loadSlideEngine() } else { slideEngine = nil }
        keyboard.slideEnabled = slideEngine != nil && !plain && emojiQuery == nil
        session.doubleTapEnabled = SharedSettings.doubleTap
        session.doubleTapWindow = SharedSettings.doubleTapInterval.seconds
        keyboard.longPressEnabled = SharedSettings.longPress
        keyboard.showsHints = SharedSettings.longPressHints
        keyboard.splitEnabled = SharedSettings.landscapeSplit
        updateHeight()
        session.conversionEnabled = SharedSettings.autoConvert && correctable
        session.correctionEnabled = SharedSettings.autoCorrect && correctable
        session.suggestionsEnabled = SharedSettings.suggestions && !plain
        session.shortcutsEnabled = !plain
        state.returnType = proxy.returnKeyType ?? .default
        // 밝은·어두운 모양은 시스템이 키보드 전체에 전달하는 trait을 그대로 따른다.
        // keyboardAppearance는 늦게 바뀌어, 그 값으로 덮으면 배경은 밝은데 키만 어두워진다.
        keyboard.state = state
        update()
    }

    /// `documentIdentifier`는 칸이 사라지는 순간 nil이 와서, 그대로 읽으면 UUID 변환에서 죽는다.
    private var fieldIdentifier: UUID? {
        let proxy = textDocumentProxy as AnyObject
        let getter = NSSelectorFromString("documentIdentifier")
        guard proxy.responds(to: getter) else { return nil }
        return proxy.perform(getter)?.takeUnretainedValue() as? UUID
    }

    private var isPlainField: Bool {
        switch textDocumentProxy.keyboardType ?? .default {
        case .URL, .emailAddress, .numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad, .numbersAndPunctuation: true
        default: false
        }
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
        if emojiQuery != nil, searchEmoji(action) { return }
        #if DEBUG
        // 시험용 계측: 키 한 번에 주 스레드를 쓴 가장 긴 시간(숫자만 남긴다).
        let began = CACurrentMediaTime()
        defer {
            let spent = (CACurrentMediaTime() - began) * 1000
            if spent > UserDefaults.standard.double(forKey: "slowestKeyMs") {
                UserDefaults.standard.set(spent, forKey: "slowestKeyMs")
            }
        }
        #endif
        // 메뉴가 열려 있으면 키를 누르는 순간 닫고, 그 키는 그대로 입력한다.
        if keyboard.ai == .menu || keyboard.ai == .tones {
            keyboard.ai = .button
        }
        slideFailed = false
        phraseFailed = false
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
        case .deleteWord:
            session.deleteWord()
        case .deletePress:
            session.pressDelete(hasSelection: textDocumentProxy.selectedText?.isEmpty == false)
        case .cancelDelete:
            session.revertPressDelete()
        case .deleteLine:
            session.revertPressDelete()
            session.deleteLine()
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
        if converts, session.lastConversion != nil { offerUndo() }
        update(applyingCapitalization: action != .shift)
    }

    // MARK: - 슬라이드 입력

    private func loadSlideEngine() {
        guard slideEngine == nil, !loadingSlide else { return }
        loadingSlide = true
        Task { [weak self] in
            let engine = await Task.detached(priority: .utility, operation: { try? SlideEngine() }).value
            guard let self else { return }
            loadingSlide = false
            guard let engine, SharedSettings.slideTyping else { return }
            slideEngine = engine
            keyboard.slideEnabled = !isPlainField && emojiQuery == nil
        }
    }

    /// 바로 이어 친 키가 앞서지 않도록 그 자리에서 고른다(Mac에서 한 단어에 수 ms).
    private func handleSlide(_ path: SlidePath) {
        guard let slideEngine else { return }
        if keyboard.ai == .menu || keyboard.ai == .tones { keyboard.ai = .button }
        let words = slideEngine.words(for: path, korean: keyboard.state.korean, previousWord: session.slidePreviousWord,
                                      userWords: userDictionary.words + lexiconWords,
                                      learned: SharedSettings.learning ? learned : [:])
        slideFailed = words.isEmpty
        if let best = words.first {
            let locked = shift.mode == .locked
            let upper = !keyboard.state.korean && shift.isUppercase
            let cased = { (word: String) in
                !upper ? word : locked ? word.uppercased() : word.prefix(1).uppercased() + word.dropFirst()
            }
            slideWords = words.map(cased)
            session.insertSlide(cased(best))
            shift.didTypeLetter()
            showsUndo = false
        }
        update()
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
        refreshSuggestions()
    }

    // MARK: - 진동

    /// 설정과 전체 접근 여부에 맞춘다. 전체 접근이 없으면 iOS가 키보드의 진동을 막는다.
    private func refreshHaptics() {
        let strength = hasFullAccess && SharedSettings.haptics ? SharedSettings.hapticStrength : nil
        if strength != impactStrength {
            impactStrength = strength
            impact = strength.map { UIImpactFeedbackGenerator(style: $0.style, view: view) }
        }
        impact?.prepare()
    }

    private func tapHaptic() {
        impact?.impactOccurred()
        // 다음 키에서 늦지 않게 미리 깨워 둔다.
        impact?.prepare()
    }

    // MARK: - 한/영 키 메뉴

    private func openMenuItem(_ item: KeyboardMenuItem) {
        dismissAI()
        endEmojiSearch()
        switch item {
        case .emoji: openEmoji()
        case .phrases: openPhrases()
        case .settings: openQuickSettings()
        }
    }

    private func openQuickSettings() {
        let current = QuickSettings(autoConvert: SharedSettings.autoConvert, spaceSwipe: SharedSettings.spaceSwipe,
                                    autoCorrect: SharedSettings.autoCorrect, suggestions: SharedSettings.suggestions,
                                    haptics: SharedSettings.haptics, hapticStrength: SharedSettings.hapticStrength.rawValue)
        let panel = QuickSettingsPanel(settings: current, fullAccess: hasFullAccess)
        panel.onClose = { [unowned self] in keyboard.cover = nil }
        panel.onChange = { [unowned self] in save($0) }
        keyboard.cover = panel
    }

    private func save(_ settings: QuickSettings) {
        guard hasFullAccess else { return }
        let defaults = SharedSettings.defaults
        defaults.set(settings.autoConvert, forKey: SharedSettings.autoConvertKey)
        defaults.set(settings.spaceSwipe, forKey: SharedSettings.spaceSwipeKey)
        defaults.set(settings.autoCorrect, forKey: SharedSettings.autoCorrectKey)
        defaults.set(settings.suggestions, forKey: SharedSettings.suggestionsKey)
        defaults.set(settings.haptics, forKey: SharedSettings.hapticsKey)
        defaults.set(settings.hapticStrength, forKey: SharedSettings.hapticStrengthKey)
        refreshHaptics()
        configure()
        tapHaptic()
    }

    private static let recentEmojiKey = "recentEmoji"

    private func openEmoji() {
        let recent = UserDefaults.standard.stringArray(forKey: Self.recentEmojiKey) ?? []
        let panel = EmojiPanel(groups: EmojiCatalog.groups, recent: recent, returnTitle: keyboard.state.korean ? "한글" : "ABC")
        panel.onTouch = { [unowned self] in
            UIDevice.current.playInputClick()
            tapHaptic()
        }
        panel.onEmoji = { [unowned self] in insertEmoji($0) }
        panel.onSearch = { [unowned self] in startEmojiSearch() }
        panel.onDelete = { [unowned self] in handle(.backspace) }
        panel.onClearRecent = { UserDefaults.standard.removeObject(forKey: Self.recentEmojiKey) }
        panel.onClose = { [unowned self] in keyboard.cover = nil }
        keyboard.cover = panel
    }

    private func insertEmoji(_ emoji: String) {
        slideFailed = false
        phraseFailed = false
        session.type(symbol: emoji)
        if session.lastConversion != nil { offerUndo() }
        update()
        guard !isSensitiveField else { return }
        let recent = UserDefaults.standard.stringArray(forKey: Self.recentEmojiKey) ?? []
        UserDefaults.standard.set(EmojiCatalog.recent(adding: emoji, to: recent), forKey: Self.recentEmojiKey)
    }

    // MARK: - 이모지 검색

    /// 검색어를 조합하는 세션. 글 칸 대신 메모리의 글에 쓰고, 검색을 닫으면 버린다. nil이면 찾는 중이 아니다.
    private var emojiQuery: InputSession?
    private var emojiFinder: EmojiSearch?

    private func startEmojiSearch() {
        let query = InputSession(client: QueryClient())
        query.layout = session.layout
        query.conversionEnabled = false
        query.correctionEnabled = false
        query.suggestionsEnabled = false
        query.doubleTapEnabled = SharedSettings.doubleTap
        query.doubleTapWindow = SharedSettings.doubleTapInterval.seconds
        query.koreanWeight = session.koreanWeight
        emojiQuery = query
        let bar = EmojiSearchBar()
        bar.onTouch = { [unowned self] in
            UIDevice.current.playInputClick()
            tapHaptic()
        }
        bar.onEmoji = { [unowned self] in insertEmoji($0) }
        bar.onClose = { [unowned self] in endEmojiSearch() }
        keyboard.emojiSearch = bar
        keyboard.cover = nil
        // 주소 칸처럼 영문으로 시작한 칸도 찾는 동안 글자판을 쓴다.
        keyboard.state.plane = .letters
        keyboard.slideEnabled = false
        showEmojiResults()
        guard emojiFinder == nil else { return }
        Task { [weak self] in
            let finder = await Task.detached(priority: .userInitiated) { EmojiSearch() }.value
            self?.emojiFinder = finder
            self?.showEmojiResults()
        }
    }

    private func endEmojiSearch() {
        guard emojiQuery != nil else { return }
        emojiQuery = nil
        keyboard.emojiSearch = nil
        keyboard.slideEnabled = slideEngine != nil && !isPlainField
    }

    private func showEmojiResults() {
        guard let emojiQuery, let bar = keyboard.emojiSearch else { return }
        let query = emojiQuery.context
        let blank = query.allSatisfy(\.isWhitespace)
        // 표를 아직 읽는 중이면 없다고 하지 않고 비워 둔다.
        let found = blank ? UserDefaults.standard.stringArray(forKey: Self.recentEmojiKey) ?? [] : emojiFinder?.find(query) ?? []
        bar.show(query: blank ? "" : query, emoji: found, ready: emojiFinder != nil)
    }

    /// 글자와 지우기를 검색어로 보낸다. shift·자판 전환처럼 글을 바꾸지 않는 키는 false를 돌려 평소대로 처리한다.
    private func searchEmoji(_ action: KeyAction) -> Bool {
        guard let emojiQuery else { return false }
        switch action {
        case .letter(let letter):
            emojiQuery.type(letter: shift.isUppercase ? Character(letter.uppercased()) : letter)
            shift.didTypeLetter()
            var state = keyboard.state
            state.shifted = shift.isUppercase
            keyboard.state = state
        case .symbol(let text): emojiQuery.type(symbol: text)
        case .space:
            // 스페이스 두 번이 마침표가 되면 아무것도 찾지 못한다.
            if emojiQuery.context.last?.isWhitespace == false { emojiQuery.space() }
        case .newline:
            // 맨 앞 결과를 넣는다. 최근 쓴 것만 보일 때는 넣지 않는다.
            if !emojiQuery.context.allSatisfy(\.isWhitespace), let first = keyboard.emojiSearch?.emoji.first { insertEmoji(first) }
        case .backspace, .deletePress: emojiQuery.backspace()
        case .deleteWord, .deleteLine: emojiQuery.deleteWord()
        case .cancelDelete: break
        case .language:
            emojiQuery.layout = keyboard.state.korean ? .english : .korean
            return false
        case .shift, .shiftRelease, .numbers, .symbols, .letters, .globe: return false
        }
        showEmojiResults()
        return true
    }

    // MARK: - 자주 쓰는 문구

    /// 앱에서 고친 것이 바로 보이게 열 때마다 읽는다.
    private func openPhrases() {
        let content: PhrasePanel.Content
        do {
            content = .phrases(try SharedSettings.phraseStore.load())
        } catch {
            content = .unreadable
        }
        let panel = PhrasePanel(content: content, returnTitle: keyboard.state.korean ? "한글" : "ABC")
        panel.onTouch = { [unowned self] in
            UIDevice.current.playInputClick()
            tapHaptic()
        }
        panel.onPick = { [unowned self] text in
            keyboard.cover = nil
            let (head, tail) = PhraseCaret.split(text)
            insertPhrase(head, tail: tail)
        }
        panel.onClose = { [unowned self] in keyboard.cover = nil }
        if SharedSettings.clips { panel.onShowClips = { [unowned self] in openClips() } }
        keyboard.cover = panel
    }

    // MARK: - 담아 둔 글

    /// 키보드 안에만 둔다. 앱과 나누지 않는다.
    private let clipStore = ClipStore(directory: URL.applicationSupportDirectory.appending(path: "Clips"))

    private func clipContent() -> ClipPanel.Content {
        guard !isSensitiveField else { return .blocked }
        guard hasFullAccess else { return .needsFullAccess }
        do { return .clips(try clipStore.load()) } catch { return .unreadable }
    }

    private func openClips() {
        let store = clipStore
        let panel = ClipPanel(content: clipContent(), returnTitle: keyboard.state.korean ? "한글" : "ABC",
                              remaining: { store.remaining($0) })
        panel.onTouch = { [unowned self] in
            UIDevice.current.playInputClick()
            tapHaptic()
        }
        // 아래 둘은 나중에 불려서, 그 사이 키보드가 사라졌을 수 있다.
        panel.onRefresh = { [weak self, weak panel] in
            guard let self, let panel else { return }
            panel.content = clipContent()
        }
        panel.onPaste = { [weak self, weak panel] text in
            // 받는 사이에 칸이 바뀌었을 수 있다.
            guard let self, let panel, !isSensitiveField, SharedSettings.clips else { return }
            panel.notice = addClip(text)
            panel.content = clipContent()
        }
        panel.onPick = { [unowned self, unowned panel] clip in
            guard !isSensitiveField, clipStore.remaining(clip) > 0 else {
                panel.content = clipContent()
                return
            }
            keyboard.cover = nil
            insertPhrase(clip.text)
        }
        panel.onRemove = { [unowned self, unowned panel] clip in
            do { _ = try clipStore.remove(clip.id); panel.notice = nil } catch { panel.notice = "지우지 못했어요" }
            panel.content = clipContent()
        }
        panel.onRemoveAll = { [unowned self, unowned panel] in
            do { try clipStore.removeAll(); panel.notice = nil } catch { panel.notice = "지우지 못했어요" }
            panel.content = clipContent()
        }
        if SharedSettings.autoClips, hasFullAccess {
            panel.onStopAuto = { [unowned panel] in
                SharedSettings.autoClips = false
                panel.onStopAuto = nil
                panel.notice = "저절로 담기를 멈췄어요"
            }
        } else if SharedSettings.autoClipsStopped, hasFullAccess {
            panel.notice = "iOS가 읽기를 막아 저절로 담기를 멈췄어요. ‘붙여넣기’는 쓸 수 있어요."
        }
        panel.onShowPhrases = { [unowned self] in openPhrases() }
        panel.onClose = { [unowned self] in keyboard.cover = nil }
        keyboard.cover = panel
    }

    private nonisolated static let seenPasteboardKey = "seenPasteboard"
    /// 뜰 때마다 컨트롤러가 새로 생기므로 줄은 함께 쓴다. 한 번에 하나만 닿아, 앞에서 본 것을 다시 읽지 않는다.
    private nonisolated static let pasteboardQueue = DispatchQueue(label: "pasteboard", qos: .userInitiated)

    private enum Copied: Sendable {
        case nothing, blocked, text(String)
    }

    /// 새로 복사한 글을 읽는다. 클립보드는 보낸 앱이 늦게 주면 몇 초씩 막히므로 주 스레드에서 부르지 않는다.
    private nonisolated static func readNewCopy(sensitive: Bool) -> Copied {
        // 여기부터 types까지는 iOS가 알리지 않는 정보만 본다.
        let board = UIPasteboard.general
        let count = board.changeCount
        let store = UserDefaults.standard
        guard count != store.object(forKey: seenPasteboardKey) as? Int else { return .nothing }
        store.set(count, forKey: seenPasteboardKey)
        // 민감한 칸에 넣으려고 복사한 글과 암호 관리 앱이 숨기라고 한 글은 나중에도 담지 않는다.
        guard !sensitive, board.hasStrings,
              !board.types.contains("org.nspasteboard.ConcealedType") else { return .nothing }
        // iOS가 허용할지 묻는 동안에도 읽기가 멈춰 있다.
        return board.string.map(Copied.text) ?? .blocked
    }

    /// 저절로 담기를 켰을 때만, 키보드가 뜰 때 새로 복사한 글 하나를 읽는다.
    private func captureClip() {
        guard SharedSettings.autoClips, hasFullAccess else { return }
        let sensitive = isSensitiveField
        Task { [weak self] in
            let copied = await withCheckedContinuation { done in
                Self.pasteboardQueue.async { done.resume(returning: Self.readNewCopy(sensitive: sensitive)) }
            }
            guard SharedSettings.autoClips else { return }
            switch copied {
            case .nothing:
                break
            case .blocked:
                // 묻는 알림이 매번 뜨지 않게 스스로 멈춘다.
                SharedSettings.autoClips = false
                SharedSettings.autoClipsStopped = true
            case .text(let text):
                guard let self, !self.isSensitiveField else { return }
                _ = try? self.clipStore.add(text)
                (self.keyboard.cover as? ClipPanel)?.content = self.clipContent()
            }
        }
    }

    /// 담은 결과를 알릴 말.
    private func addClip(_ text: String?) -> String {
        guard let text else { return "글만 담을 수 있어요" }
        do {
            _ = try clipStore.add(text)
            return "담았어요"
        } catch {
            return switch error {
            case .blank: "빈 글이라 담지 않았어요"
            case .tooLong: "2,000자가 넘어 담지 않았어요"
            case .looksLikeCode: "인증번호일 수 있어 담지 않았어요"
            case .unreadable, .writeFailed: "담지 못했어요. 잠시 뒤 다시 해 주세요."
            }
        }
    }

    /// 키보드가 뜰 때 지난 글을 파일에서 지운다. 기능을 껐으면 모두 지운다.
    private func cleanClips() {
        if SharedSettings.clips {
            _ = try? clipStore.load()
            if hasFullAccess { SharedSettings.fullAccessSeen = Date() }
        } else {
            try? clipStore.removeAll()
        }
    }

    /// `tail`은 이어서 넣되 커서는 그 앞에 둔다.
    private func insertPhrase(_ text: String, tail: String = "") {
        guard !settling else { return }
        slideFailed = false
        phraseFailed = false
        showsUndo = false
        guard let selection = textDocumentProxy.selectedText, !selection.isEmpty else {
            session.insertPhrase(text, tail: tail)
            finishPhrase()
            if !tail.isEmpty {
                let document = documentID
                Task { [weak self] in await self?.placePhraseCaret(document) }
            }
            return
        }
        // 선택한 글은 긴 글에서 잘려 올 수 있어 AI '바꾸기'처럼 확인한 뒤에만 바꾼다. 앞뒤 공백은 붙이지 않는다.
        let target = InputSession.RewriteTarget(text: selection, leading: "", trailing: "",
                                                isSelection: true, source: selection)
        let document = documentID
        Task { [weak self] in
            guard let self else { return }
            let stepped = await self.settleCaret()
            guard document == self.documentID else { return }
            let settled = self.textDocumentProxy.documentContextBeforeInput
            if !target.isVerified(steppedBefore: stepped.before, steppedAfter: stepped.after, settledBefore: settled)
                || !self.session.rewrite(target, with: text, tail: tail, selection: self.textDocumentProxy.selectedText,
                                         verified: true, isPhrase: true) {
                self.phraseFailed = true
                self.session.textDidChange()
            } else if !tail.isEmpty {
                await self.placePhraseCaret(document)
            }
            self.finishPhrase()
        }
    }

    /// 문구를 넣은 뒤 커서 자리로 옮긴다. 글 칸이 따라온 뒤의 문맥으로 자리를 확인하고, 어긋났으면 바로잡는다.
    private func placePhraseCaret(_ document: UUID?) async {
        settling = true
        keyboard.isUserInteractionEnabled = false
        defer {
            keyboard.isUserInteractionEnabled = true
            settling = false
            configure()
        }
        try? await Task.sleep(for: .milliseconds(150))
        guard document == documentID, session.moveToPhraseCaret() else { return }
        // 이어 친 글자가 끝에 들어가지 않게 커서가 옮겨질 때까지 기다린다.
        try? await Task.sleep(for: .milliseconds(150))
        if session.fixPhraseCaret() { try? await Task.sleep(for: .milliseconds(150)) }
    }

    private func finishPhrase() {
        candidates = []
        requested = nil
        suggestionTask?.cancel()
        update()
    }

    // MARK: - 추천 줄

    private func offerUndo() {
        showsUndo = true
        undoTimer?.invalidate()
        undoTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.showsUndo = false
                self?.showBar()
            }
        }
    }

    /// 단어가 달라졌으면 배경에서 다시 계산한다. 늦게 온 옛 결과는 버린다.
    private func refreshSuggestions() {
        let word = session.suggestionWord
        if word != requested {
            requested = word
            suggestionTask?.cancel()
            if word?.text.isEmpty != false { candidates = [] }
            if let word, let engine {
                // 문장 첫머리의 다음 단어 추천은 대문자로 보여 준다.
                let capitalizeNext = word.text.isEmpty && shift.isAutomatic
                let words = userDictionary.words + lexiconWords
                let shortcuts = session.shortcuts
                let learned = SharedSettings.learning ? self.learned : [:]
                let followers = word.text.isEmpty ? followers(of: word.previous) : [:]
                suggestionTask = Task.detached(priority: .userInitiated) { [weak self] in
                    if Task.isCancelled { return }
                    let result = engine.suggest(text: word.query, keys: word.keys, korean: word.layout == .korean,
                                                previousWord: word.previous, context: word.context,
                                                words: words, shortcuts: shortcuts, learned: learned, followers: followers)
                    let restore = { (text: String) in
                        capitalizeNext ? text.prefix(1).uppercased() + text.dropFirst() : word.restore(text)
                    }
                    await self?.receive(result.autoReplacement.map(restore), result.candidates.map(restore), for: word)
                }
            }
        }
        showBar()
    }

    private func receive(_ replacement: String?, _ found: [String], for word: InputSession.Word) {
        guard word == requested, word == session.suggestionWord else { return }
        session.setCorrection(replacement, for: word)
        candidates = found
        showBar()
    }

    private var barItems: [BarItem?] = []

    /// 바뀔 글이 있으면 [친 글, 바뀔 글, 다른 후보], 방금 바꿨으면 왼쪽에 되돌리기, 그 밖에는 후보 셋.
    private func showBar() {
        syncAI()
        let hasSelection = !(textDocumentProxy.selectedText ?? "").isEmpty
        let done = session.lastConversion
        if done == nil || hasSelection { showsUndo = false }
        var items: [BarItem?] = []
        // 줄 지우기의 안내와 되돌리기는 추천을 끄는 칸에서도 보인다.
        let lineItem: BarItem? = lineArmed ? BarItem(text: "놓으면 한 줄 지우기", style: .message)
            : session.deletedLine != nil && !hasSelection ? BarItem(text: "되돌리기", style: .undo) : nil
        let rewriteItem: BarItem? = canUndoRewrite ? BarItem(text: "되돌리기", style: .undo) : nil
        let failure: BarItem? = phraseFailed ? BarItem(text: "선택한 글을 못 읽어 넣지 않았어요", style: .message) : nil
        // 주소·이메일·숫자 칸에는 문구와 줄 지우기의 안내만 보인다.
        if isPlainField {
            let item = lineArmed ? lineItem : failure ?? rewriteItem ?? lineItem
            barItems = [item]
            keyboard.showBar(item.map { [$0] })
            return
        }
        let shown = session.suggestionsEnabled ? candidates : []
        // 우선순위: 한 줄 지우기 안내 > AI 되돌리기 > 줄 지우기 되돌리기 > 변환 되돌리기.
        if let lineItem, lineItem.style == .message {
            items = [lineItem]
        } else if let failure {
            items = [failure]
        } else if slideFailed {
            items = [BarItem(text: "단어를 찾지 못했어요", style: .message)]
        } else if let word = session.slideWord {
            items = slideWords.filter { $0 != word }.prefix(3).map { BarItem(text: $0) }
        } else if let rewriteItem {
            items = [rewriteItem] + shown.prefix(2).map { BarItem(text: $0) }
        } else if let lineItem {
            items = [lineItem] + shown.prefix(2).map { BarItem(text: $0) }
        } else if showsUndo, let done {
            items = [BarItem(text: done.original, style: .undo)] + shown.prefix(2).map { BarItem(text: $0) }
        } else if let replacement = session.pendingReplacement {
            items = [BarItem(text: session.currentWord, style: .typed),
                     BarItem(text: replacement, style: .replacement),
                     shown.first { $0 != replacement }.map { BarItem(text: $0) }]
        } else {
            items = shown.prefix(3).map { BarItem(text: $0) }
            // 치고 있는 단어에 어울리는 이모지가 있으면 끝 칸에 보인다. 교정·되돌리기·안내가 있을 때는 넣지 않는다.
            if session.suggestionsEnabled, SharedSettings.emojiHints, let word = session.suggestionWord, !hasSelection,
               let emoji = EmojiHint.emoji(for: word.text), !isSensitiveField {
                items = [shown.first.map { BarItem(text: $0) }, shown.dropFirst().first.map { BarItem(text: $0) },
                         BarItem(text: emoji, style: .emoji)]
            }
        }
        barItems = items
        keyboard.showBar(items)
    }

    private var canUndoRewrite: Bool {
        (textDocumentProxy.selectedText ?? "").isEmpty && session.canUndoRewrite
    }

    private func tapBar(_ index: Int) {
        guard index < barItems.count, let item = barItems[index] else { return }
        UIDevice.current.playInputClick()
        switch item.style {
        case .undo:
            guard !settling else { return }
            // 선택한 글이 있으면 되돌리지 않는다.
            guard (textDocumentProxy.selectedText ?? "").isEmpty else { return }
            if session.canUndoRewrite {
                // 커서를 옮긴 뒤 돌아온 문맥으로 되돌릴 수 있을 때만 되돌린다.
                Task { [weak self] in
                    guard let self else { return }
                    // 문구는 커서를 옮기면 마지막 문단만 주는 칸이 있어 옮기기 전의 확인을 함께 넘긴다.
                    let verified = self.session.canUndoRewrite
                    // 문구의 커서 자리에 있으면 문구 끝으로 옮긴 뒤 지운다.
                    await self.settleCaret { self.session.moveToEndForUndo() }
                    if !(self.textDocumentProxy.selectedText ?? "").isEmpty
                        || !self.session.undoRewrite(verifiedBefore: verified) {
                        self.session.textDidChange()
                    }
                    self.candidates = []
                    self.requested = nil
                    self.update()
                }
                return
            } else if session.deletedLine != nil {
                session.restoreDeletedLine()
            } else {
                session.undo()
            }
        case .message: return
        case .emoji:
            // 친 단어는 두고 뒤에 붙인다.
            insertEmoji(item.text)
            return
        case .typed: session.keepTyped()
        case .normal, .replacement:
            // 슬라이드 뒤의 후보는 덧붙이지 않고 방금 넣은 단어와 바꾼다.
            if session.slideWord != nil { session.replaceSlide(with: item.text) } else { session.accept(item.text) }
        }
        candidates = []
        requested = nil
        update()
    }

    // MARK: - AI 줄

    private var aiAllowed: Bool {
        SharedSettings.aiEnabled && !isSensitiveField
    }

    private func syncAI() {
        guard aiAllowed else {
            cancelAI()
            if keyboard.ai != .hidden { keyboard.ai = .hidden }
            return
        }
        if keyboard.ai == .hidden { keyboard.ai = .button }
    }

    /// 요청을 무르고 결과·바꿀 글을 메모리에서 지운다.
    private func cancelAI() {
        aiRequestID &+= 1
        aiTask?.cancel()
        aiTask = nil
        aiTarget = nil
        aiResult = nil
        aiLastTask = nil
        aiMessage = nil
    }

    private func dismissAI() {
        cancelAI()
        keyboard.ai = aiAllowed ? .button : .hidden
    }

    private func handleAI(_ action: AIBarAction) {
        switch action {
        case .open:
            guard aiAllowed else {
                keyboard.ai = .hidden
                return
            }
            cancelAI()
            keyboard.ai = .menu
        case .close:
            dismissAI()
        case .refine:
            startAI(.refine)
        case .tones:
            guard aiAllowed else {
                keyboard.ai = .hidden
                return
            }
            keyboard.ai = .tones
        case .tone(let index):
            guard AITone.allCases.indices.contains(index) else { return }
            startAI(.tone(AITone.allCases[index]))
        case .translate:
            startAI(.translate)
        case .retry:
            guard let task = aiLastTask else { return }
            if task != .reply { startAI(task) } else if let aiMessage { suggestReplies(to: aiMessage) } else { openReply() }
        case .apply:
            applyAI()
        case .reply:
            openReply()
        case .pasted(let text):
            guard aiAllowed, aiLastTask == .reply else { return }
            guard let text, ClipStore.rejection(text) != .blank else {
                keyboard.ai = .paste(notice: "글만 쓸 수 있어요. 받은 메시지를 복사한 뒤 다시 눌러 주세요.")
                return
            }
            guard ClipStore.rejection(text) != .looksLikeCode else {
                keyboard.ai = .paste(notice: "인증번호일 수 있어 보내지 않았어요. 받은 메시지를 복사한 뒤 다시 눌러 주세요.")
                return
            }
            suggestReplies(to: text)
        case .pick(let index):
            guard aiAllowed, !settling, case .replies(let replies) = keyboard.ai, replies.indices.contains(index) else { return }
            dismissAI()
            insertPhrase(replies[index])
        }
    }

    // MARK: - 답장

    /// 메시지를 받기 전에, 쓸 수 없는 상태면 이유부터 알린다.
    private func openReply() {
        cancelAI()
        guard aiAllowed else {
            syncAI()
            return
        }
        aiLastTask = .reply
        guard hasFullAccess else {
            keyboard.ai = .failed(title: AITask.reply.title,
                                  message: "답장을 쓰려면 복사한 메시지를 받아야 해요. 설정에서 ‘전체 접근 허용’을 켜 주세요.")
            return
        }
        guard AIService.isReady(SharedSettings.aiEngineReply) else {
            keyboard.ai = .failed(title: AITask.reply.title,
                                  message: "답장은 OpenRouter를 써요. 앱의 AI 설정에서 API 키를 입력하거나, 답장을 Apple Intelligence로 바꿔 주세요.")
            return
        }
        keyboard.ai = .paste()
    }

    private func suggestReplies(to message: String) {
        aiTask?.cancel()
        aiRequestID &+= 1
        let request = aiRequestID
        aiMessage = message
        aiLastTask = .reply
        keyboard.ai = .loading(title: AITask.reply.title)
        let engine = SharedSettings.aiEngineReply
        let fullAccess = hasFullAccess
        aiTask = Task { [weak self] in
            do {
                let output = try await AIService.run(task: .reply, input: message, engine: engine, hasFullAccess: fullAccess)
                let replies = try AIOutput.replies(output, to: message)
                guard let self, request == aiRequestID, aiAllowed else { return }
                aiTask = nil
                keyboard.ai = .replies(replies)
            } catch is CancellationError {
                // 취소는 조용히 넘긴다.
            } catch {
                self?.failAI(error, task: .reply, request: request)
            }
        }
    }

    private func startAI(_ task: AITask) {
        guard aiAllowed else {
            syncAI()
            return
        }
        aiTask?.cancel()
        aiRequestID &+= 1
        let request = aiRequestID
        aiResult = nil
        aiLastTask = task
        guard let target = session.rewriteTarget(selection: textDocumentProxy.selectedText) else {
            aiTarget = nil
            aiTask = nil
            // 커서 뒤에 글이 있으면 커서를 끝으로 옮기라는 안내를 띄운다.
            // Safari는 마침표로 끝난 글 끝에서 앞글을 알려 주지 않는다.
            let after = textDocumentProxy.documentContextAfterInput ?? ""
            let error: AIError = after.contains(where: { !$0.isWhitespace }) || textDocumentProxy.hasText
                ? .noTextBeforeCursor
                : .emptyInput
            keyboard.ai = .failed(title: task.title, message: error.message)
            return
        }
        aiTarget = target
        keyboard.ai = .loading(title: task.title)
        let engine = SharedSettings.aiEngine(for: task)
        let input = target.text
        let fullAccess = hasFullAccess
        aiTask = Task { [weak self] in
            do {
                let result = try await AIService.run(task: task, input: input, engine: engine,
                                                     hasFullAccess: fullAccess)
                self?.finishAI(result, task: task, request: request)
            } catch is CancellationError {
                // 취소는 조용히 넘긴다.
            } catch {
                self?.failAI(error, task: task, request: request)
            }
        }
    }

    private func finishAI(_ result: String, task: AITask, request: Int) {
        guard request == aiRequestID, aiAllowed, aiTarget != nil else { return }
        aiTask = nil
        aiResult = result
        // 비교 기준은 글 칸에 있는 원문이다(`text`는 치던 낱말의 오타 교정이 들어가 있다).
        keyboard.ai = .preview(title: task.title, text: result, original: task == .refine ? aiTarget?.source : nil)
    }

    private func failAI(_ error: Error, task: AITask, request: Int) {
        guard request == aiRequestID, aiAllowed else { return }
        if error is CancellationError { return }
        aiTask = nil
        aiResult = nil
        let message = (error as? AIError)?.message ?? AIError.badResponse.message
        keyboard.ai = .failed(title: task.title, message: message)
    }

    private func applyAI() {
        guard aiAllowed, !settling, let target = aiTarget, let result = aiResult else { return }
        // 선택은 기다리기 전에 지금 값이 그대로인지 본다.
        if target.isSelection, textDocumentProxy.selectedText != target.source {
            failAIApply("글이 바뀌어 바꿀 수 없어요. 다시 시도해 주세요.")
            return
        }
        let request = aiRequestID
        Task { [weak self] in
            guard let self else { return }
            let stepped = await self.settleCaret()
            guard request == self.aiRequestID, self.aiAllowed,
                  let target = self.aiTarget, let result = self.aiResult else { return }
            if target.isSelection {
                let settledBefore = self.textDocumentProxy.documentContextBeforeInput
                guard target.isVerified(steppedBefore: stepped.before, steppedAfter: stepped.after,
                                        settledBefore: settledBefore) else {
                    self.failAIApply("선택한 글을 모두 읽지 못해 바꾸지 않았어요. 한두 문장씩 선택해 주세요.")
                    return
                }
            }
            self.commitAI(target, with: result, verified: target.isSelection)
        }
    }

    /// 실제로 글을 바꾼다.
    private func commitAI(_ target: InputSession.RewriteTarget, with result: String, verified: Bool = false) {
        guard session.rewrite(target, with: result, selection: textDocumentProxy.selectedText,
                              verified: verified) else {
            failAIApply("글이 바뀌어 바꿀 수 없어요. 다시 시도해 주세요.")
            return
        }
        // 적용하면 결과는 메모리에서 지운다.
        cancelAI()
        keyboard.ai = .button
        candidates = []
        requested = nil
        suggestionTask?.cancel()
        update()
    }

    /// 바꾸지 못했을 때 결과를 비우고 이유를 알린다.
    private func failAIApply(_ message: String) {
        let title = aiLastTask?.title ?? "AI"
        aiResult = nil
        aiTarget = nil
        session.textDidChange()
        keyboard.ai = .failed(title: title, message: message)
    }

    /// 패널이 떠 있는 동안 글 칸 알림이 와도 내용이 그대로면 닫지 않는다.
    private func checkAIAfterTextChange() {
        guard keyboard.ai.coversKeyboard else { return }
        guard aiAllowed else {
            cancelAI()
            keyboard.ai = .hidden
            return
        }
        // 답장은 글 칸의 글을 고치지 않는다.
        guard aiLastTask != .reply else { return }
        if let target = aiTarget {
            guard aiTargetStillMatches(target) else {
                dismissAI()
                return
            }
        } else if session.rewriteTarget(selection: textDocumentProxy.selectedText) != nil {
            dismissAI()
        }
    }

    private func aiTargetStillMatches(_ target: InputSession.RewriteTarget) -> Bool {
        let selection = textDocumentProxy.selectedText
        if target.isSelection {
            return selection == target.source
        }
        guard (selection ?? "").isEmpty else { return false }
        guard let current = session.rewriteTarget(selection: selection) else { return false }
        return !current.isSelection && current.source == target.source
    }

    // MARK: - 사용자 단어

    private func applyUserWords() {
        session.userWords = userDictionary.words + lexiconWords
        session.shortcuts = lexiconShortcuts.merging(userDictionary.shortcuts) { _, mine in mine }
        requested = nil
    }

    /// 친 글을 남기면 안 되는 칸: 비밀번호, 아이디, 인증번호, 연락처, 카드. 학습과 예외 저장을 하지 않고, 키를 낱말 확률로 다시 고르지 않는다.
    private var isSensitiveField: Bool {
        let proxy = textDocumentProxy
        return Self.isSensitive(isPlain: isPlainField, isSecure: proxy.isSecureTextEntry == true,
                                autocorrection: proxy.autocorrectionType ?? .default, contentType: proxy.textContentType ?? nil)
    }

    static func isSensitive(isPlain: Bool, isSecure: Bool, autocorrection: UITextAutocorrectionType,
                            contentType: UITextContentType?) -> Bool {
        // 자동 교정을 끈 칸에는 "비밀번호 보기"로 드러난 칸과 아이디 칸이 들어간다.
        if isPlain || isSecure || autocorrection == .no { return true }
        guard let contentType else { return false }
        let sensitive: [UITextContentType] = [
            .password, .newPassword, .oneTimeCode, .username, .emailAddress, .telephoneNumber,
            .creditCardNumber, .creditCardExpiration, .creditCardExpirationMonth, .creditCardExpirationYear,
            .creditCardSecurityCode, .creditCardType, .creditCardName, .creditCardGivenName,
            .creditCardMiddleName, .creditCardFamilyName,
        ]
        return sensitive.contains(contentType)
    }

    /// 누른 키를 낱말 확률로 다시 골라도 되는 칸인지. 주소를 받는 `.URL` 칸은 학습은 두고 이것만 끈다.
    static func correctsKeys(isSensitive: Bool, contentType: UITextContentType?) -> Bool {
        !isSensitive && contentType != .URL
    }

    private var allowsLearning: Bool {
        SharedSettings.learning && !isSensitiveField
    }

    private func learn(_ word: String) {
        guard allowsLearning, UserStore.isLearnable(word) else { return }
        learned[word, default: 0] += 1
        let store = SharedSettings.userStore
        storeQueue.async { store.record(word) }
    }

    private func learnPair(_ previous: String, _ word: String) {
        guard allowsLearning else { return }
        pairs.record(previous, word)
        let store = SharedSettings.userStore
        storeQueue.async { store.recordPair(previous, word) }
    }

    private func retractPair(_ previous: String, _ word: String) {
        guard allowsLearning else { return }
        pairs.retract(previous, word)
        let store = SharedSettings.userStore
        storeQueue.async { store.retractPair(previous, word) }
    }

    private func followers(of previous: String?) -> [String: Int] {
        guard SharedSettings.learning, let previous else { return [:] }
        return pairs.followers(of: previous)
    }

    /// 앞서 넣은 저장이 끝난 뒤 읽는다.
    private func loadPairs() {
        pairs = LearnedPairs()
        guard SharedSettings.learning else { return }
        let store = SharedSettings.userStore
        storeQueue.async { [weak self] in
            let pairs = store.pairs
            Task { @MainActor in self?.pairs = pairs }
        }
    }

    private func loadSuggester() {
        guard engine == nil else { return }
        Task { [weak self] in
            let engine = await Task.detached(priority: .utility, operation: { try? SuggestionEngine() }).value
            guard let self, let engine else { return }
            self.engine = engine
            session.koreanWeight = { engine.koreanWeight(prefix: $0) }
            requested = nil
            refreshSuggestions()
        }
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

/// 이모지 검색어. 글 칸에 쓰지 않는다.
private final class QueryClient: TextClient {
    private var text = ""
    func insertText(_ text: String) { self.text += text }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
    var contextBefore: String? { text }
    var contextAfter: String? { "" }
}

private struct ProxyClient: TextClient {
    unowned let controller: UIInputViewController
    func insertText(_ text: String) { controller.textDocumentProxy.insertText(text) }
    func deleteBackward() { controller.textDocumentProxy.deleteBackward() }
    var contextBefore: String? { controller.textDocumentProxy.documentContextBeforeInput }
    var contextAfter: String? { controller.textDocumentProxy.documentContextAfterInput }
    func moveCaret(by offset: Int) { controller.textDocumentProxy.adjustTextPosition(byCharacterOffset: offset) }
}
