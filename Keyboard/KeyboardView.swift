import KeyOdds
import UIKit

enum KeyAction: Equatable {
    case letter(Character)   // QWERTY 자리(소문자)
    case symbol(String)
    case space, newline, backspace, deleteWord, deletePress, cancelDelete, deleteLine, shift, shiftRelease, language, numbers, symbols, letters, globe
}

struct KeyboardState: Equatable {
    enum Plane { case letters, numbers, symbols }
    var korean = true
    var plane = Plane.letters
    var shifted = false
    var capsLocked = false
    var returnType = UIReturnKeyType.default
    var needsGlobe = false
}

/// 손가락 하나가 키를 누르고 뗀 기록. 앱의 타자 연습만 받는다.
struct TouchRecord: Codable, Equatable, Sendable {
    var down: CGPoint
    var up: CGPoint
    /// `CACurrentMediaTime()` 기준의 초. 연습 화면이 문장 시작부터의 초로 바꾼다.
    var downTime: Double
    var upTime: Double
    /// 누를 때 고른 키의 id.
    var downKey: String
    /// 실제로 들어간 글자. 대문자는 shift, 띄어쓰기는 " ". 아무것도 안 들어갔으면 nil.
    var inserted: String?
    /// 그 글자가 들어간 시각. 누른 때가 아니라 떼거나 다음 키를 누른 때이고, 두 번 누르기 간격은 이것으로 잰다.
    var insertedTime: Double?
    /// 누를 때 고른 키의 자리.
    var keyFrame: CGRect
}

/// 추천 줄의 한 칸.
struct BarItem: Equatable {
    enum Style { case normal, typed, replacement, undo, message, emoji }
    var text: String
    var style = Style.normal

    var title: String {
        switch style {
        case .typed: "“\(text)”"
        case .undo: "↩ \(text)"
        default: text
        }
    }
}

/// 순정처럼 세 칸과 가는 구분선.
private final class SuggestionBar: UIView {
    var onTap: ((Int) -> Void)?
    private(set) var buttons: [UIButton] = []
    private var dividers: [UIView] = []
    private let highlight = UIView()

    init() {
        super.init(frame: .zero)
        // 순정(iOS 27) 추천 줄에서 잰 값: 칸 너비의 알약 모양 강조, 17pt 회색 글자.
        highlight.backgroundColor = .barHighlight
        highlight.layer.cornerRadius = 19
        highlight.layer.cornerCurve = .continuous
        highlight.isUserInteractionEnabled = false
        addSubview(highlight)
        for index in 0..<3 {
            let button = UIButton(type: .system)
            button.tintColor = .barText
            button.titleLabel?.font = .systemFont(ofSize: 17)
            button.titleLabel?.lineBreakMode = .byTruncatingMiddle
            button.accessibilityIdentifier = "candidate-\(index)"
            button.addAction(UIAction { [unowned self] _ in onTap?(index) }, for: .touchUpInside)
            addSubview(button)
            buttons.append(button)
        }
        for _ in 0..<2 {
            let line = UIView()
            line.backgroundColor = .themeSeparator
            addSubview(line)
            dividers.append(line)
        }
        show([])
    }

    required init?(coder: NSCoder) { fatalError() }

    private var items: [BarItem?] = []

    func show(_ items: [BarItem?]) {
        self.items = items
        highlight.isHidden = true
        for (index, button) in buttons.enumerated() {
            let item = index < items.count ? items[index] : nil
            button.setTitle(item?.title, for: .normal)
            button.tintColor = item?.style == .replacement ? .barTextHighlighted : .barText
            button.isHidden = item == nil
            if item?.style == .replacement { highlight.isHidden = false }
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width / 3
        for (index, button) in buttons.enumerated() {
            let item = index < items.count ? items[index] : nil
            button.frame = item?.style == .message
                ? CGRect(x: 4, y: 6, width: bounds.width - 8, height: 38)
                : CGRect(x: CGFloat(index) * width + 4, y: 6, width: width - 8, height: 38)
            if item?.style == .replacement {
                highlight.frame = CGRect(x: CGFloat(index) * width, y: 6, width: width, height: 38)
            }
        }
        for (index, line) in dividers.enumerated() {
            line.frame = CGRect(x: CGFloat(index + 1) * width - 0.5, y: 13, width: 1, height: 24)
            // 강조 칸 옆에는 구분선을 두지 않는다. 안내 문구는 줄 전체를 쓴다.
            line.isHidden = items.contains { $0?.style == .message }
                || [index, index + 1].contains { $0 < items.count && items[$0]?.style == .replacement }
        }
    }
}

private struct Key {
    var id: String
    var action: KeyAction
    var frame: CGRect
    var title = ""
    var symbol: String?
    var fontSize: CGFloat = 22
    var label: String
    var prominent = false
    var mark: String?
    /// 길게 누르면 대신 넣을 숫자·기호.
    var alternate: String?

    var showsPopup: Bool {
        switch action {
        case .letter, .symbol: true
        default: false
        }
    }
}

private final class KeyView: UIView {
    let key: Key
    private let title = UILabel()
    private let prompt = UILabel()
    private let icon = UIImageView()
    private let hint = UILabel()
    var activate: (() -> Void)?

    init(_ key: Key, showsHint: Bool) {
        self.key = key
        super.init(frame: key.frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = 9
        layer.cornerCurve = .continuous

        let color: UIColor = key.prominent ? .themeAccentText : .themeText
        if let symbol = key.symbol {
            icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .regular))
            icon.tintColor = color
            icon.contentMode = .center
            icon.frame = bounds
            addSubview(icon)
        } else {
            title.text = key.title
            title.font = .systemFont(ofSize: key.fontSize)
            title.textColor = color
            title.textAlignment = .center
            title.frame = bounds.offsetBy(dx: 0, dy: Self.titleOffset(key.title))
            addSubview(title)
        }
        backgroundColor = key.prominent ? .themeAccent : .key
        // 순정처럼 스페이스 오른쪽 아래에 지금 자판을 작게 적는다.
        if let mark = key.mark {
            title.text = mark
            title.font = .systemFont(ofSize: 13)
            title.textColor = .themeHint
            title.textAlignment = .right
            title.frame = CGRect(x: 0, y: bounds.maxY - 19, width: bounds.width - 7, height: 16)
        }
        if showsHint, let alternate = key.alternate {
            hint.text = alternate
            hint.font = .systemFont(ofSize: 10)
            hint.textColor = .barText
            hint.textAlignment = .right
            hint.frame = CGRect(x: 0, y: 1, width: bounds.width - 4, height: 12)
            addSubview(hint)
            // W나 ㅓ처럼 넓거나 높은 글자가 표시에 닿지 않게 조금 내린다.
            title.frame.origin.y += 2
        }
        // 스페이스 밀기 준비 중 바뀔 언어를 가운데에 보여 준다.
        prompt.font = .systemFont(ofSize: 16)
        prompt.textColor = .themeText
        prompt.textAlignment = .center
        prompt.frame = bounds.offsetBy(dx: 0, dy: -1)
        prompt.isHidden = true
        addSubview(prompt)

        isAccessibilityElement = true
        accessibilityIdentifier = key.id
        accessibilityLabel = key.label
        accessibilityTraits = .keyboardKey
    }

    required init?(coder: NSCoder) { fatalError() }

    /// 순정은 글자 모양에 맞춰 세로 위치를 잡는다. 화면에서 잰 차이를 pt로 옮긴 값.
    private static func titleOffset(_ title: String) -> CGFloat {
        guard title.count == 1, let c = title.first else { return -1 }
        if "ㅕㅑㅐㅔㅓㅏㅣㅒㅖ".contains(c) { return -1 }
        if "ㅠㅜㅡ".contains(c) { return -4.33 }
        if ("ㄱ"..."ㅎ").contains(c) || "ㅛㅗ".contains(c) { return 0 }
        return c.isLowercase ? -2.33 : -1
    }

    var isPressed = false {
        didSet {
            backgroundColor = key.prominent ? .themeAccent : (isPressed && !key.showsPopup ? .pressedKey : .key)
        }
    }

    var spacePrompt: String? {
        didSet {
            prompt.text = spacePrompt
            prompt.isHidden = spacePrompt == nil
            title.isHidden = spacePrompt != nil
        }
    }

    var isFaded = false {
        didSet {
            title.alpha = isFaded ? 0 : 1
            prompt.alpha = isFaded ? 0 : 1
            icon.alpha = isFaded ? 0 : 1
            hint.alpha = isFaded ? 0 : 1
        }
    }

    override func accessibilityActivate() -> Bool {
        activate?()
        return true
    }
}

/// 누른 글자를 키 위에 크게 보여 준다.
private final class PopupView: UIView {
    init(key: Key, in width: CGFloat) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        let k = key.frame
        let w = k.width + 26
        let x = min(max(k.midX - w / 2, 2), width - w - 2)
        let head = CGRect(x: x, y: k.minY - 52, width: w, height: 48)

        let path = UIBezierPath()
        let r: CGFloat = 12
        path.move(to: CGPoint(x: head.minX, y: head.minY + r))
        path.addQuadCurve(to: CGPoint(x: head.minX + r, y: head.minY), controlPoint: head.origin)
        path.addLine(to: CGPoint(x: head.maxX - r, y: head.minY))
        path.addQuadCurve(to: CGPoint(x: head.maxX, y: head.minY + r), controlPoint: CGPoint(x: head.maxX, y: head.minY))
        path.addLine(to: CGPoint(x: head.maxX, y: head.maxY - 8))
        path.addCurve(to: CGPoint(x: k.maxX, y: k.minY + 12),
                      controlPoint1: CGPoint(x: head.maxX, y: head.maxY + 2), controlPoint2: CGPoint(x: k.maxX, y: k.minY))
        path.addLine(to: CGPoint(x: k.maxX, y: k.maxY - 9))
        path.addQuadCurve(to: CGPoint(x: k.maxX - 9, y: k.maxY), controlPoint: CGPoint(x: k.maxX, y: k.maxY))
        path.addLine(to: CGPoint(x: k.minX + 9, y: k.maxY))
        path.addQuadCurve(to: CGPoint(x: k.minX, y: k.maxY - 9), controlPoint: CGPoint(x: k.minX, y: k.maxY))
        path.addLine(to: CGPoint(x: k.minX, y: k.minY + 12))
        path.addCurve(to: CGPoint(x: head.minX, y: head.maxY - 8),
                      controlPoint1: CGPoint(x: k.minX, y: k.minY), controlPoint2: CGPoint(x: head.minX, y: head.maxY + 2))
        path.close()

        let shape = CAShapeLayer()
        shape.path = path.cgPath
        shape.shadowColor = UIColor.black.cgColor
        shape.shadowOpacity = 0.2
        shape.shadowRadius = 6
        shape.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(shape)
        self.shape = shape

        let title = UILabel(frame: head)
        title.text = key.title
        title.font = .systemFont(ofSize: 34)
        title.textColor = .themeText
        title.textAlignment = .center
        addSubview(title)
        updateColor()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, KeyboardThemeTrait.self]) { (view: PopupView, _) in view.updateColor() }
    }

    private var shape: CAShapeLayer?
    private func updateColor() { shape?.fillColor = UIColor.popup.resolvedColor(with: traitCollection).cgColor }

    required init?(coder: NSCoder) { fatalError() }
}

/// 키를 직접 배치하고 터치를 처리한다. 순정 위치는 402pt 폭(iPhone 18 Pro)에서 잰 값이다.
/// 키 소리(playInputClick)는 입력 뷰가 이 프로토콜을 채택해야 난다. 자판은 컨트롤러의 기본 입력 뷰 위에 놓이므로 거기에 적용한다.
extension UIInputView: @retroactive UIInputViewAudioFeedback {
    public var enableInputClicksWhenVisible: Bool { true }
}

/// `UIInputView`로 두면 안 된다. UIKit이 한 번 만든 `UIInputView`를 놓지 않아 뜰 때마다 자판이 남는다.
final class KeyboardView: UIView {
    static let barHeight: CGFloat = 44
    /// 시스템은 서드파티 키보드 아래에 지구본 줄을 따로 두어 화면이 순정보다 17pt 위에서 끝난다.
    /// 아래 여백(순정 13pt)을 없애도 우리 화면 끝(799pt)이 순정 맨 아래 줄 끝(803pt)보다 위라서
    /// 키는 순정보다 4pt 위에 놓인다.
    static let height: CGFloat = 257
    /// 나눈 자판의 높이. 가로 화면은 낮아서 더 높으면 카카오톡의 입력 칸이 제목 줄 뒤로 밀려 가려진다.
    static let splitHeight: CGFloat = 211

    var onAction: ((KeyAction) -> Void)?
    /// 키를 누르는 순간(소리·진동).
    var onTouchDown: (() -> Void)?
    /// 커서를 옆으로 몇 글자, 아래로 몇 줄 옮길지(왼쪽과 위는 음수).
    var onCursorMove: ((_ dx: Int, _ dy: Int) -> Void)?
    var onCursorEnd: (() -> Void)?
    var onBar: ((Int) -> Void)?
    /// AI 줄 버튼. 요청·취소는 컨트롤러가 한다.
    var onAI: ((AIBarAction) -> Void)?
    /// 지우기를 밀 수 있는지(문맥이 있고 선택한 글이 없을 때).
    var canSwipeDelete: (() -> Bool)?
    /// 줄 지우기 준비 상태가 바뀌었다.
    var onLineArm: ((Bool) -> Void)?
    /// 스페이스 밀기 준비 상태가 바뀌었다.
    var onSpaceArm: ((Bool) -> Void)?
    /// 한/영 키를 길게 눌러 뜬 메뉴에서 골랐다.
    var onMenu: ((KeyboardMenuItem) -> Void)?
    /// 메뉴가 뜨거나 강조한 항목이 바뀌었다. 길게 눌러 숫자·기호로 바뀌었을 때도 부른다(진동).
    var onMenuFeedback: (() -> Void)?
    /// 스페이스를 옆으로 밀어 한/영 전환. 끄면 예전과 같다.
    var spaceSwipeEnabled = true
    /// 글자 위를 미끄러져 단어 넣기. 끄면 예전과 같다.
    var slideEnabled = false {
        didSet { if !slideEnabled { cancelSlide() } }
    }
    /// 슬라이드를 마쳤다.
    var onSlide: ((SlidePath) -> Void)?
    /// 커서 앞 지금 낱말에 들어간 키(`InputSession.keysBeforeCaret`). nil이면 낱말 확률로 다시 고르지 않는다.
    /// 없거나 nil을 돌려주는 동안(주소·암호 칸, 낱말을 모를 때)에도 누른 점은 올려서 고른다.
    var wordKeys: (() -> String?)?
    /// 처음 글자를 누를 때 읽는다. mmap이라 메모리에는 읽은 쪽만 올라온다.
    private lazy var koreanOdds = KeyOdds(korean: true)
    private lazy var englishOdds = KeyOdds(korean: false)
    /// 손가락을 뗄 때 누른 자리를 알린다. 타자 연습만 쓰고 키보드 확장은 두지 않는다.
    var onTouchRecord: ((TouchRecord) -> Void)?
    /// VoiceOver에서는 슬라이드를 쓰지 않는다. 시험에서 바꿔 넣는다.
    var isVoiceOverRunning: () -> Bool = { UIAccessibility.isVoiceOverRunning }
    /// 글자 키를 길게 눌러 숫자·기호 넣기. 끄면 예전과 같다.
    var longPressEnabled = false {
        didSet { if longPressEnabled != oldValue { rebuild() } }
    }
    /// 길게 누르면 나올 글자를 키 모서리에 작게 적는다.
    var showsHints = false {
        didSet { if showsHints != oldValue { rebuild() } }
    }
    /// 가로 화면에서 자판을 좌우로 나눈다. 끄면 세로 배치를 늘려 쓴다.
    var splitEnabled = false {
        didSet {
            guard splitEnabled != oldValue else { return }
            if bounds.width >= Self.splitWidth { cancelKeyTouches() }
            rebuild()
        }
    }
    /// 이보다 넓으면 가로 화면이다. 세로는 가장 넓은 iPhone도 440pt다.
    static let splitWidth: CGFloat = 560
    private var isSplit: Bool { splitEnabled && bounds.width >= Self.splitWidth }
    func preferredHeight(width: CGFloat) -> CGFloat {
        splitEnabled && width >= Self.splitWidth ? Self.splitHeight : Self.height
    }
    static let swipeStart: CGFloat = 10
    static let swipeArm: CGFloat = 40
    /// 커서를 한 글자, 한 줄 옮기는 데 끄는 거리.
    static let cursorColumn: CGFloat = 9
    static let cursorLine: CGFloat = 18
    /// 글자를 누른 손끝이 키 밖으로 이만큼 벗어나야 옆 키로 옮긴다. 손끝이 조금 밀려 옆 글자가 들어가지 않게 한다.
    static let keySlip: CGFloat = 14
    let globeButton = UIButton(type: .system)

    var state = KeyboardState() {
        didSet { if state != oldValue { rebuild() } }
    }

    /// AI 줄 상태. 기본값이면 지금 모양과 같다.
    var ai: AIBarState = .hidden {
        didSet {
            guard ai != oldValue else { return }
            aiPanel.state = ai
            if ai.coversKeyboard, !oldValue.coversKeyboard { cancelKeyTouches() }
            updateKeyVisibility()
            layoutAI()
            updateAccessibility()
        }
    }

    /// 추천 줄까지 키보드 전체를 덮는 화면(이모지, 빠른 설정). nil이면 자판을 보여 준다.
    var cover: UIView? {
        didSet {
            guard cover !== oldValue else { return }
            oldValue?.removeFromSuperview()
            if let cover {
                cancelKeyTouches()
                addSubview(cover)
            }
            updateKeyVisibility()
            layoutAI()
            updateAccessibility()
            UIAccessibility.post(notification: .screenChanged, argument: cover)
        }
    }

    /// 이모지를 찾는 동안 추천 줄과 AI 줄 대신 보이는 줄. 자판은 그대로 쓴다.
    var emojiSearch: EmojiSearchBar? {
        didSet {
            guard emojiSearch !== oldValue else { return }
            oldValue?.removeFromSuperview()
            if let emojiSearch {
                addSubview(emojiSearch)
                emojiSearch.onSwitch = { [weak self] in self?.updateAccessibility() }
            }
            layoutAI()
            updateAccessibility()
        }
    }

    private var isCovered: Bool { cover != nil || ai.coversKeyboard }

    private enum Mode {
        case press          // 떼면 입력
        case done           // 이미 처리함
        case shift          // shift를 누르고 있음(글자로 끌 수도 있다)
        case delete(startX: CGFloat, swiping: Bool, armed: Bool)
        case space(start: CGPoint, armed: Bool, wasArmed: Bool)
        case cursor(last: CGPoint)
        case peek(from: KeyboardState.Plane, start: String) // 123을 누른 채 끌기
        case slide          // 글자 위를 미끄러지는 중
    }
    private struct Touch {
        var key: Key
        var mode: Mode
        var location: CGPoint
        /// 글자·숫자·기호 키에서 시작한 터치.
        let startedOnCharacter: Bool
        let downPoint: CGPoint
        let downTime: Double
        /// 기록에 남길 키. 길게 눌러 숫자·기호로 바뀌면 그 키로 고친다.
        var downKey: Key
        /// 낱말 확률로 바꾸기 전에 누른 점으로 고른 키.
        let nearest: Key
        /// 낱말 확률로 옆 키로 바꿔 골랐다.
        var corrected = false
        var inserted: String?
        var insertedTime: Double?
    }
    /// 손가락 하나를 가리킨다. 시험에서는 아무 객체나 쓴다.
    typealias TouchID = ObjectIdentifier

    private var keys: [Key] = []
    private var keyViews: [String: KeyView] = [:]
    private var touches: [TouchID: Touch] = [:]
    private var popups: [TouchID: PopupView] = [:]
    private var deleteTimer: Timer?
    /// 반복 삭제가 시작되면 밀기로 바뀌지 않는다.
    private var isRepeating = false
    private var cursorTimer: Timer?
    private var menuTimer: Timer?
    private var alternateTimer: Timer?
    /// alternateTimer가 기다리는 손가락.
    private var alternateTouch: TouchID?
    private var menu: LanguageMenu?
    /// 메뉴를 고르고 있는 손가락. 메뉴를 띄운 채 손을 떼면 nil이다.
    private var menuTouch: TouchID?
    /// 그 손가락이 아직 한/영 키 위에 있는지.
    private var menuTouchOnKey = false
    private var slide: SlideTracker?
    private var slideTrail: SlideTrailView?
    private let bar = SuggestionBar()
    private let aiPanel = AIPanel()
    private let themeBackground = ThemeBackground()
    private var showsSuggestionBar = false
    private var builtWidth: CGFloat = 0

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 402, height: Self.height))
        isMultipleTouchEnabled = true
        // 완전히 투명하면 확장에서 터치를 못 받는다.
        backgroundColor = UIColor(white: 0.5, alpha: 0.001)
        addSubview(themeBackground)
        bar.onTap = { [unowned self] in onBar?($0) }
        addSubview(bar)
        globeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        globeButton.tintColor = .themeText
        globeButton.backgroundColor = .key
        globeButton.layer.cornerRadius = 9
        globeButton.accessibilityIdentifier = "globe"
        globeButton.accessibilityLabel = "다음 키보드"
        addSubview(globeButton)
        aiPanel.onAction = { [weak self] in self?.onAI?($0) }
        addSubview(aiPanel)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// 컨트롤러가 사라진다. 늦게 온 터치나 타이머가 사라진 컨트롤러를 부르지 않게 콜백을 끊고 타이머를 멈춘다.
    func disconnect() {
        onAction = nil
        onTouchDown = nil
        onCursorMove = nil
        onCursorEnd = nil
        onBar = nil
        onAI = nil
        canSwipeDelete = nil
        onLineArm = nil
        onSpaceArm = nil
        onMenu = nil
        onMenuFeedback = nil
        onSlide = nil
        onTouchRecord = nil
        wordKeys = nil
        // 덮은 화면의 콜백도 컨트롤러를 가리키므로 떼고, 남은 타이머와 눌림 표시를 거둔다.
        cover = nil
        emojiSearch = nil
        cancelKeyTouches()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != builtWidth {
            // 화면을 돌려 배치가 달라지면 누르고 있던 키는 버린다.
            if builtWidth > 0, splitEnabled, (builtWidth >= Self.splitWidth) != isSplit { cancelKeyTouches() }
            rebuild()
        }
        layoutAI()
    }

    /// AI 줄과 추천 줄 자리를 상태에 맞춘다. 키 위치와 높이는 건드리지 않는다.
    private func layoutAI() {
        themeBackground.frame = bounds
        aiPanel.frame = bounds
        bar.frame = ai == .button
            ? CGRect(x: 40, y: 0, width: max(0, bounds.width - 40), height: Self.barHeight)
            : CGRect(x: 0, y: 0, width: bounds.width, height: Self.barHeight)
        bar.isHidden = !showsSuggestionBar || ai.hidesSuggestionBar || cover != nil || emojiSearch != nil
        aiPanel.isHidden = cover != nil || emojiSearch != nil
        emojiSearch?.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.barHeight)
        emojiSearch?.isHidden = cover != nil
        cover?.frame = bounds
    }

    /// 추천 줄. 키 배치(state)와 따로 바뀌어 키를 다시 만들지 않는다. nil이면 줄을 비운다.
    func showBar(_ items: [BarItem?]?) {
        showsSuggestionBar = items != nil
        bar.show(items ?? [])
        layoutAI()
        updateAccessibility()
    }

    private func updateAccessibility() {
        if let cover {
            accessibilityElements = [cover]
            return
        }
        if let menu {
            accessibilityElements = menu.accessibilityItems
            return
        }
        var elements: [Any] = emojiSearch?.accessibilityItems ?? aiPanel.accessibilityItems
        if !ai.coversKeyboard {
            elements += (bar.isHidden ? [] : bar.buttons.filter { !$0.isHidden })
            elements += keys.compactMap { keyViews[$0.id] }
            if state.needsGlobe { elements.append(globeButton) }
        }
        accessibilityElements = elements
    }

    // MARK: - 배치

    private func rebuild() {
        builtWidth = bounds.width
        keys = makeKeys(width: bounds.width)
        keyViews.values.forEach { $0.removeFromSuperview() }
        keyViews = [:]
        for key in keys {
            let view = KeyView(key, showsHint: longPressEnabled && showsHints)
            view.activate = { [unowned self] in
                onTouchDown?()
                onAction?(key.action)
                if key.action == .shift { onAction?(.shiftRelease) }
            }
            if key.action == .language {
                view.accessibilityCustomActions = KeyboardMenuItem.allCases.map { item in
                    UIAccessibilityCustomAction(name: item.title) { [weak self] _ in
                        self?.onMenu?(item)
                        return true
                    }
                }
            }
            if longPressEnabled, let alternate = key.alternate {
                view.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "\(alternate) 넣기") { [weak self] _ in
                    self?.onTouchDown?()
                    self?.onAction?(.symbol(alternate))
                    return true
                }]
            }
            view.isPressed = touches.values.contains { $0.key.id == key.id }
            view.isFaded = isCursorMode
            insertSubview(view, at: 0)
            keyViews[key.id] = view
        }
        // 누른 채 다시 그려져도 스페이스 밀기를 이어 간다. 터치를 지우면 띄어쓰기가 사라진다.
        if touches.values.contains(where: { if case .space(_, true, _) = $0.mode { true } else { false } }) {
            setSpaceArmed(true)
        }
        updateKeyVisibility()
        updateAccessibility()
    }

    /// 패널이 자판을 덮으면 키와 지구본을 숨겨 아래 자판이 비쳐 보이지 않게 한다.
    private func updateKeyVisibility() {
        let covered = isCovered
        for view in keyViews.values { view.isHidden = covered }
        globeButton.isHidden = covered || !state.needsGlobe
    }

    private func makeKeys(width: CGFloat) -> [Key] {
        isSplit ? makeSplitKeys(width: width) : makeFullKeys(width: width)
    }

    /// 가로 화면: 양쪽 엄지에 맞춰 좌우로 나눈다. 줄과 글자는 세로 배치와 같고 키가 낮다.
    private func makeSplitKeys(width: CGFloat) -> [Key] {
        /// 왼쪽이나 오른쪽 반에서 `from`번째 칸부터 `count`칸.
        func frame(_ index: Int, right: Bool, _ from: CGFloat, _ count: CGFloat) -> CGRect {
            KeyLayout.splitFrame(width: width, top: Self.barHeight, row: index, right: right, from: from, count: count)
        }
        let layout = KeyLayout.split(width: width, top: Self.barHeight)
        var keys: [Key] = []
        func symbols(_ index: Int, _ list: String, right: Bool, from: CGFloat = 0, span: CGFloat = 1) {
            for (offset, character) in list.enumerated() {
                let text = String(character)
                keys.append(Key(id: text, action: .symbol(text), frame: frame(index, right: right, from + CGFloat(offset) * span, span),
                                title: text, fontSize: 22, label: text))
            }
        }
        func letters(_ list: String) {
            for letter in list { keys.append(letterKey(letter, frame: layout.letters[letter]!)) }
        }

        let side = layout.shift
        switch state.plane {
        case .letters:
            // VoiceOver가 읽는 순서대로: 윗줄, 가운뎃줄, shift, 아랫줄.
            letters("qwertyuiopasdfghjkl")
            keys.append(shiftKey(side))
            letters("zxcvbnm")
        case .numbers, .symbols:
            let isNumbers = state.plane == .numbers
            symbols(0, isNumbers ? "12345" : "[]{}#", right: false)
            symbols(0, isNumbers ? "67890" : "%^*+=", right: true)
            symbols(1, isNumbers ? "-/:;(" : "_\\|~<", right: false)
            symbols(1, isNumbers ? ")₩&@\"" : ">$£¥•", right: true)
            keys.append(symbolsKey(side))
            symbols(2, ".,?", right: false, from: 1.5, span: 4 / 3)
            symbols(2, "!'", right: true, from: 0.5, span: 1.5)
        }
        keys.append(deleteKey(layout.delete))

        let toLetters = state.plane != .letters
        keys.append(planeKey(frame(3, right: false, 0, toLetters ? 2 : 1)))
        if !toLetters { keys.append(languageKey(frame(3, right: false, 1, 1))) }
        globeButton.isHidden = isCovered || !state.needsGlobe
        // iOS가 지구본을 따로 보여 주지 않으면 쉼표 자리를 내준다.
        if state.needsGlobe {
            globeButton.frame = frame(3, right: false, 2, 1)
        } else {
            keys.append(Key(id: "comma", action: .symbol(","), frame: frame(3, right: false, 2, 1), title: ",", label: ","))
        }
        keys.append(spaceKey(frame(3, right: false, 3, 2.5)))
        keys.append(spaceKey(frame(3, right: true, -0.5, 3), id: "space2"))
        keys.append(Key(id: "period", action: .symbol("."), frame: frame(3, right: true, 2.5, 1), title: ".", label: "."))
        keys.append(returnKey(frame(3, right: true, 3.5, 1.5)))
        return keys
    }

    // 두 배치가 함께 쓰는 키.

    private func letterKey(_ letter: Character, frame: CGRect) -> Key {
        let typed = state.shifted ? Character(letter.uppercased()) : letter
        let title = state.korean ? String(Self.jamo[typed] ?? Self.jamo[letter]!) : String(typed)
        // 순정 획을 3배율 픽셀로 재서 맞춘 크기. 소문자만 크다.
        return Key(id: String(letter), action: .letter(letter), frame: frame, title: title,
                   fontSize: state.korean || state.shifted ? 22 : 24.5, label: title, alternate: Self.alternates[letter])
    }

    private func shiftKey(_ frame: CGRect) -> Key {
        Key(id: "shift", action: .shift, frame: frame,
            symbol: state.capsLocked ? "capslock.fill" : (state.shifted ? "shift.fill" : "shift"),
            label: state.capsLocked ? "대문자 고정" : "시프트")
    }

    /// 숫자판과 기호판을 오가는 키.
    private func symbolsKey(_ frame: CGRect) -> Key {
        let isNumbers = state.plane == .numbers
        return Key(id: "symbols", action: isNumbers ? .symbols : .numbers, frame: frame,
                   title: isNumbers ? "#+=" : "123", fontSize: isNumbers ? 14 : 18, label: isNumbers ? "기호" : "숫자")
    }

    private func deleteKey(_ frame: CGRect) -> Key {
        Key(id: "delete", action: .backspace, frame: frame, symbol: "delete.left", label: "삭제")
    }

    /// 글자판과 숫자판을 오가는 키.
    private func planeKey(_ frame: CGRect) -> Key {
        let toLetters = state.plane != .letters
        return Key(id: "numbers", action: toLetters ? .letters : .numbers, frame: frame,
                   title: toLetters ? (state.korean ? "한글" : "ABC") : "123", fontSize: toLetters ? 14 : 18,
                   label: toLetters ? "문자" : "숫자")
    }

    private func languageKey(_ frame: CGRect) -> Key {
        Key(id: "language", action: .language, frame: frame, title: "한/영", fontSize: 14, label: "한영 전환")
    }

    private func spaceKey(_ frame: CGRect, id: String = "space") -> Key {
        Key(id: id, action: .space, frame: frame, title: "", label: "스페이스", mark: state.korean ? "한" : "A")
    }

    private func returnKey(_ frame: CGRect) -> Key {
        let title = Self.returnTitle(state.returnType)
        return Key(id: "return", action: .newline, frame: frame, title: title ?? "", symbol: title == nil ? "return.left" : nil,
                   fontSize: 16, label: title ?? "줄바꿈", prominent: title != nil)
    }

    private func makeFullKeys(width: CGFloat) -> [Key] {
        let margin: CGFloat = 6.67, gap: CGFloat = 6, height: CGFloat = 43
        let unit = (width - margin * 2 - gap * 9) / 10
        func y(_ row: Int) -> CGFloat { Self.barHeight + 8 + CGFloat(row) * 54 }
        func centered(_ count: Int, _ w: CGFloat) -> CGFloat { (width - CGFloat(count) * w - CGFloat(count - 1) * gap) / 2 }
        var keys: [Key] = []

        func characters(_ row: Int, _ list: [(String, KeyAction, String, String)], width w: CGFloat, size: CGFloat) {
            var x = centered(list.count, w)
            for (id, action, title, label) in list {
                keys.append(Key(id: id, action: action, frame: CGRect(x: x, y: y(row), width: w, height: height),
                                title: title, fontSize: size, label: label))
                x += w + gap
            }
        }

        let layout = KeyLayout.full(width: width, top: Self.barHeight)
        let side = layout.shift
        let delete = deleteKey(layout.delete)

        switch state.plane {
        case .letters:
            for letter in "qwertyuiopasdfghjklzxcvbnm" {
                keys.append(letterKey(letter, frame: layout.letters[letter]!))
            }
            keys.append(shiftKey(side))
        case .numbers, .symbols:
            let isNumbers = state.plane == .numbers
            let rows = isNumbers
                ? [["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"], ["-", "/", ":", ";", "(", ")", "₩", "&", "@", "\""]]
                : [["[", "]", "{", "}", "#", "%", "^", "*", "+", "="], ["_", "\\", "|", "~", "<", ">", "$", "£", "¥", "•"]]
            for (row, list) in rows.enumerated() {
                characters(row, list.map { ($0, .symbol($0), $0, $0) }, width: unit, size: 22)
            }
            let punctuation = [".", ",", "?", "!", "'"]
            characters(2, punctuation.map { ($0, .symbol($0), $0, $0) }, width: unit + 16, size: 22)
            keys.append(symbolsKey(side))
        }
        keys.append(delete)

        // 맨 아래 줄: 123 · (지구본) · 한/영 · space · return
        let edge = (width * 92.67 / 402).rounded(.toNearestOrAwayFromZero)
        let small = (edge - gap) / 2
        func bottom(_ x: CGFloat, _ w: CGFloat) -> CGRect { CGRect(x: x, y: y(3), width: w, height: height) }
        let toLetters = state.plane != .letters
        keys.append(planeKey(bottom(margin, toLetters ? edge : small)))
        // 숫자·기호판에서는 '한글'과 '한/영'이 같은 키처럼 보여, '한글' 하나로 두 자리를 채운다.
        if !toLetters {
            keys.append(languageKey(bottom(margin + small + gap, small)))
        }
        var spaceX = margin + edge + gap
        globeButton.isHidden = isCovered || !state.needsGlobe
        if state.needsGlobe {
            globeButton.frame = bottom(spaceX, small)
            spaceX += small + gap
        }
        let returnX = width - margin - edge
        keys.append(spaceKey(bottom(spaceX, returnX - gap - spaceX)))
        keys.append(returnKey(bottom(returnX, edge)))
        return keys
    }

    private static let jamo: [Character: Character] = [
        "q": "ㅂ", "w": "ㅈ", "e": "ㄷ", "r": "ㄱ", "t": "ㅅ", "y": "ㅛ", "u": "ㅕ", "i": "ㅑ", "o": "ㅐ", "p": "ㅔ",
        "a": "ㅁ", "s": "ㄴ", "d": "ㅇ", "f": "ㄹ", "g": "ㅎ", "h": "ㅗ", "j": "ㅓ", "k": "ㅏ", "l": "ㅣ",
        "z": "ㅋ", "x": "ㅌ", "c": "ㅊ", "v": "ㅍ", "b": "ㅠ", "n": "ㅜ", "m": "ㅡ",
        "Q": "ㅃ", "W": "ㅉ", "E": "ㄸ", "R": "ㄲ", "T": "ㅆ", "O": "ㅒ", "P": "ㅖ",
    ]

    /// 123 자판과 같은 줄, 비슷한 자리에 둔다. 아랫줄 끝의 "와 ~만 더했다.
    private static let alternates: [Character: String] = Dictionary(
        uniqueKeysWithValues: zip("qwertyuiopasdfghjklzxcvbnm", "1234567890-/:;()₩&@.,?!'\"~").map { ($0, String($1)) })

    private static func returnTitle(_ type: UIReturnKeyType) -> String? {
        switch type {
        case .go: "이동"
        case .search, .google, .yahoo: "검색"
        case .send: "보내기"
        case .next: "다음"
        case .done: "완료"
        case .join: "연결"
        case .route: "경로"
        case .continue: "계속"
        case .emergencyCall: "긴급"
        default: nil
        }
    }

    // MARK: - 터치

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard self.point(inside: point, with: event) else { return nil }
        if let cover { return cover.hitTest(convert(point, to: cover), with: event) ?? self }
        // 메뉴가 떠 있으면 추천 줄과 지구본을 눌러도 메뉴부터 닫는다.
        if menu != nil { return self }
        if let emojiSearch, let hit = emojiSearch.hitTest(convert(point, to: emojiSearch), with: event) { return hit }
        if let hit = aiPanel.hitTest(convert(point, to: aiPanel), with: event) { return hit }
        if ai.coversKeyboard { return self }
        if point.y < Self.barHeight {
            if !bar.isHidden {
                let barPoint = convert(point, to: bar)
                if let button = bar.buttons.first(where: { !$0.isHidden && $0.frame.minX <= barPoint.x && barPoint.x <= $0.frame.maxX }) {
                    return button
                }
            }
            return self
        }
        if state.needsGlobe, globeButton.frame.insetBy(dx: -3, dy: -5).contains(point) { return globeButton }
        return self
    }

    /// 빈틈은 가장 가까운 키가 받는다. 손끝은 아래로 처지므로 누른 점을 조금 올려 고른다.
    /// VoiceOver에서는 짚은 키가 그대로 들어가야 해서 올리지 않는다.
    private func key(at point: CGPoint) -> Key? {
        guard point.y >= Self.barHeight else { return nil }
        let chosen = isVoiceOverRunning() ? point : KeyTouch.lifted(point)
        return KeyTouch.nearest(to: chosen, in: keys.map(\.frame), split: isSplit, midX: bounds.midX).map { keys[$0] }
    }

    /// 새로 누른 글자 키를 낱말 확률로 다시 고른다. 두 키의 경계 가까이를 눌렀을 때만 바뀐다.
    private func corrected(_ key: Key, at point: CGPoint) -> Key {
        guard case .letter(let letter) = key.action, !isVoiceOverRunning(), let word = wordKeys?(),
              let odds = state.korean ? koreanOdds : englishOdds else { return key }
        var letters: [Character: CGRect] = [:]
        for key in keys {
            if case .letter(let letter) = key.action { letters[letter] = key.frame }
        }
        let chosen = KeyTouch.correct(letter, at: KeyTouch.lifted(point), letters: letters, word: word,
                                      korean: state.korean, odds: odds)
        return chosen == letter ? key : keys.first { $0.action == .letter(chosen) } ?? key
    }

    private var isCursorMode: Bool {
        touches.values.contains { if case .cursor = $0.mode { true } else { false } }
    }

    override func touchesBegan(_ began: Set<UITouch>, with event: UIEvent?) {
        for touch in began { touchDown(TouchID(touch), at: touch.location(in: self)) }
    }

    override func touchesMoved(_ moved: Set<UITouch>, with event: UIEvent?) {
        for touch in moved { touchMove(TouchID(touch), to: touch.location(in: self)) }
    }

    override func touchesEnded(_ ended: Set<UITouch>, with event: UIEvent?) {
        for touch in ended {
            touches[TouchID(touch)]?.location = touch.location(in: self) // 뗀 자리
            touchUp(TouchID(touch))
        }
    }

    override func touchesCancelled(_ cancelled: Set<UITouch>, with event: UIEvent?) {
        for touch in cancelled { touchUp(TouchID(touch), cancelled: true) }
    }

    /// 앞 손가락이 아직 누르고 있는 글자를 지금 입력한다.
    private func commitPending() {
        for (id, held) in touches {
            switch held.mode {
            case .press: commit(id)
            case .space: commitSpace(id)
            case .slide: finishSlide(id)
            default: break
            }
        }
        // 다른 손가락이 끼어든 뒤에는 슬라이드가 되지 않는다.
        slide = nil
    }

    // MARK: 슬라이드 입력

    private func startSlide(_ id: TouchID, _ held: Touch) {
        release(id, held.key)
        touches[id]?.mode = .slide
        let trail = SlideTrailView()
        addSubview(trail)
        slideTrail = trail
    }

    private func finishSlide(_ id: TouchID) {
        touches[id]?.mode = .done
        let points = slide?.points ?? []
        endSlide(animated: true)
        var centers: [Character: CGPoint] = [:]
        for key in keys {
            if case .letter(let letter) = key.action { centers[letter] = CGPoint(x: key.frame.midX, y: key.frame.midY) }
        }
        guard let q = centers["q"], let w = centers["w"], points.count > 1 else { return }
        onSlide?(SlidePath(points: points, centers: centers, pitch: w.x - q.x))
    }

    private func endSlide(animated: Bool) {
        slide = nil
        slideTrail?.finish(animated: animated)
        slideTrail = nil
    }

    /// 긋던 것을 버린다. 그 손가락은 떼어도 아무것도 넣지 않는다.
    private func cancelSlide() {
        for (id, held) in touches {
            if case .slide = held.mode { touches[id]?.mode = .done }
        }
        endSlide(animated: false)
    }

    /// 스페이스 터치를 지금 끝낸다. 준비였으면 전환하고, 해제된 뒤였으면 아무것도 하지 않는다.
    private func commitSpace(_ id: TouchID) {
        guard var held = touches[id], case .space(_, let armed, let wasArmed) = held.mode else { return }
        held.mode = .done
        touches[id] = held
        cursorTimer?.invalidate()
        release(id, held.key)
        if armed {
            setSpaceArmed(false)
            onSpaceArm?(false)
            onAction?(.language)
        } else if !wasArmed {
            send(id, .space)
        }
    }

    private func setSpaceArmed(_ armed: Bool) {
        // 나눈 자판에는 스페이스가 둘이다. 누른 쪽에만 보인다.
        for key in keys where key.action == .space {
            let held = armed && touches.values.contains { $0.key.id == key.id }
            keyViews[key.id]?.spacePrompt = held ? (state.korean ? "English" : "한국어") : nil
        }
    }

    func touchDown(_ id: TouchID, at point: CGPoint) {
        guard !isCovered else { return }
        if isCursorMode { return }
        if let menu {
            // 메뉴 밖을 누르면 닫기만 하고 글자는 넣지 않는다.
            guard menuTouch == nil else { return closeMenu() }
            menu.highlight(at: point)
            guard menu.highlighted != nil else { return closeMenu() }
            menuTouch = id
            menuTouchOnKey = false
            onMenuFeedback?()
            return
        }
        // 앞 키를 누른 채 다음 키를 누르면 앞 키를 바로 입력한다.
        commitPending()
        // 밀던 중에 다른 키를 누르면 밀기는 취소한다.
        for (other, held) in touches {
            if case .delete(_, true, _) = held.mode { touchUp(other, cancelled: true) }
        }
        guard let nearest = self.key(at: point) else { return }
        let key = corrected(nearest, at: point)
        onTouchDown?()
        var mode = Mode.press
        alternateTimer?.invalidate()
        switch key.action {
        case .letter:
            if longPressEnabled { startAlternateTimer(id) }
            // 나눈 자판에서는 가운데를 건너 긋기 어렵다.
            if slideEnabled, !isSplit, touches.isEmpty, !isVoiceOverRunning() { slide = SlideTracker(id: id, at: point) }
        case .backspace:
            mode = .delete(startX: point.x, swiping: false, armed: false)
            startDeleting()
        case .shift:
            mode = .shift
        case .numbers, .symbols, .letters:
            mode = .peek(from: state.plane, start: key.id)
        case .space:
            if spaceSwipeEnabled { mode = .space(start: point, armed: false, wasArmed: false) }
            startCursorTimer(id)
        case .language:
            startMenuTimer(id)
        default:
            break
        }
        let startedOnCharacter = switch key.action {
        case .letter, .symbol: true
        default: false
        }
        touches[id] = Touch(key: key, mode: mode, location: point, startedOnCharacter: startedOnCharacter,
                            downPoint: point, downTime: CACurrentMediaTime(), downKey: key, nearest: nearest)
        touches[id]?.corrected = key.id != nearest.id
        press(id, key)
        switch key.action {
        case .backspace: onAction?(.deletePress)
        case .shift, .numbers, .symbols, .letters: onAction?(key.action)
        default: break
        }
    }

    func touchMove(_ id: TouchID, to point: CGPoint) {
        if id == menuTouch {
            menuTouchOnKey = key(at: point)?.action == .language
            if menu?.highlight(at: point) == true { onMenuFeedback?() }
            return
        }
        guard var held = touches[id] else { return }
        held.location = point
        touches[id] = held
        if slide?.id == id, slide?.move(to: point) == true { startSlide(id, held) }
        if let slide, slide.id == id, slide.isSliding {
            slideTrail?.show(slide.points)
            return
        }
        switch held.mode {
        case .cursor(var last):
            let dx = Int((point.x - last.x) / Self.cursorColumn)
            let dy = Int((point.y - last.y) / Self.cursorLine)
            guard dx != 0 || dy != 0 else { return }
            last.x += CGFloat(dx) * Self.cursorColumn
            last.y += CGFloat(dy) * Self.cursorLine
            // 한쪽으로 끌 때 조금씩 비껴 가는 것은 잊어, 옆으로 길게 끌어도 줄이 바뀌지 않게 한다.
            func forget(_ value: inout CGFloat, toward now: CGFloat, by limit: CGFloat) {
                value += min(max(now - value, -limit), limit)
            }
            if dy == 0 { forget(&last.y, toward: point.y, by: CGFloat(abs(dx)) * Self.cursorColumn / 3) }
            if dx == 0 { forget(&last.x, toward: point.x, by: CGFloat(abs(dy)) * Self.cursorLine / 3) }
            held.mode = .cursor(last: last)
            touches[id] = held
            onCursorMove?(dx, dy)
        case .press, .peek, .shift:
            // 스페이스는 누른 채 움직여도 다른 키로 넘어가지 않는다.
            guard held.key.action != .space, let key = key(at: point), key.id != held.key.id else { return }
            // 옆 키로 바꿔 고른 터치는 누른 점이 그 키에서 멀 수 있어, 누른 점에서 움직인 거리도 본다.
            if case .press = held.mode, held.startedOnCharacter,
               KeyTouch.distance(point, held.key.frame) < Self.keySlip
                || held.corrected && hypot(point.x - held.downPoint.x, point.y - held.downPoint.y) < Self.keySlip { return }
            if held.key.action == .language { menuTimer?.invalidate() }
            // 다른 키로 옮기면 그 키의 글자를 넣는다. 길게 누르기는 처음 누른 키에서만 된다.
            if alternateTouch == id { alternateTimer?.invalidate() }
            release(id, held.key)
            held.key = key
            held.corrected = false
            touches[id] = held
            press(id, key)
        case .delete(let startX, var swiping, let armed):
            let distance = startX - point.x
            if !swiping {
                guard distance >= Self.swipeStart, !isRepeating, canSwipeDelete?() == true else { return }
                swiping = true
                deleteTimer?.invalidate()
            }
            let now = distance >= Self.swipeArm
            held.mode = .delete(startX: startX, swiping: swiping, armed: now)
            touches[id] = held
            if now != armed { onLineArm?(now) }
        case .space(let start, let armed, let wasArmed):
            guard spaceSwipeEnabled else { return }
            let dx = point.x - start.x
            let dy = point.y - start.y
            let now = abs(dx) >= Self.swipeArm && abs(dx) > abs(dy)
            guard now != armed else { return }
            if now { cursorTimer?.invalidate() }
            held.mode = .space(start: start, armed: now, wasArmed: wasArmed || now)
            touches[id] = held
            setSpaceArmed(now)
            onSpaceArm?(now)
        case .done, .slide:
            break
        }
    }

    func touchUp(_ id: TouchID, cancelled: Bool = false) {
        if id == menuTouch {
            menuTouch = nil
            let item = menu?.highlighted
            if !cancelled, item == nil, menuTouchOnKey { return } // 키 위에서 떼면 메뉴를 남긴다.
            closeMenu()
            if !cancelled, let item { onMenu?(item) }
            return
        }
        guard var held = touches[id] else { return }
        switch held.mode {
        case .press:
            if cancelled { break }
            commit(id)
        case .shift:
            // shift를 떼기 전에 누른 글자는 대문자다.
            commitPending()
            // shift에서 글자로 끌어다 떼면 그 글자 하나만 대문자로.
            if !cancelled, case .letter = held.key.action { send(id, held.key.action) }
            onAction?(.shiftRelease)
        case .delete(_, let swiping, let armed):
            deleteTimer?.invalidate()
            if swiping {
                if armed { onLineArm?(false) }
                onAction?(armed && !cancelled ? .deleteLine : .cancelDelete)
            }
        case .space(_, let armed, let wasArmed):
            held.mode = .done
            touches[id] = held
            cursorTimer?.invalidate()
            if armed {
                setSpaceArmed(false)
                onSpaceArm?(false)
                if !cancelled { onAction?(.language) }
            } else if !cancelled, !wasArmed {
                send(id, .space)
            }
        case .cursor:
            keyViews.values.forEach { $0.isFaded = false }
            onCursorEnd?()
        case .peek(let from, let start):
            // 끌어서 글자 위에서 떼면 넣고 원래 판으로 돌아온다.
            if !cancelled, held.key.id != start, held.key.showsPopup {
                send(id, held.key.action)
                onAction?(from == .letters ? .letters : (from == .numbers ? .numbers : .symbols))
            }
        case .slide:
            if cancelled { cancelSlide() } else { finishSlide(id) }
        case .done:
            break
        }
        if slide?.id == id { slide = nil }
        if alternateTouch == id { alternateTimer?.invalidate() }
        cursorTimer?.invalidate()
        release(id, held.key)
        report(id)
        touches[id] = nil
    }

    private func send(_ id: TouchID, _ action: KeyAction) {
        if onTouchRecord != nil {
            touches[id]?.inserted = switch action {
            case .letter(let letter): state.shifted ? letter.uppercased() : String(letter)
            case .symbol(let text): text
            case .space: " "
            case .newline: "\n"
            default: nil
            }
            if touches[id]?.inserted != nil { touches[id]?.insertedTime = CACurrentMediaTime() }
        }
        onAction?(action)
    }

    private func report(_ id: TouchID) {
        guard let onTouchRecord, let held = touches[id] else { return }
        onTouchRecord(TouchRecord(down: held.downPoint, up: held.location, downTime: held.downTime,
                                  upTime: CACurrentMediaTime(), downKey: held.downKey.id,
                                  inserted: held.inserted, insertedTime: held.insertedTime, keyFrame: held.downKey.frame))
    }

    private func commit(_ id: TouchID) {
        guard var held = touches[id] else { return }
        held.mode = .done
        touches[id] = held
        cursorTimer?.invalidate()
        release(id, held.key)
        send(id, held.key.action)
    }

    // MARK: - 길게 눌러 숫자·기호

    private func startAlternateTimer(_ id: TouchID) {
        alternateTouch = id
        alternateTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.showAlternate(id) }
        }
    }

    /// 누르고 있는 글자를 숫자·기호로 바꿔 둔다. 떼면 그것이 들어간다.
    /// 숫자·기호는 낱말로 짐작할 것이 아니어서, 옆 키로 바꿔 골랐어도 누른 점의 키 것을 넣는다.
    private func showAlternate(_ id: TouchID) {
        guard var held = touches[id], case .press = held.mode, case .letter = held.key.action else { return }
        let pointed = held.corrected ? held.nearest : held.key
        guard let alternate = pointed.alternate else { return }
        release(id, held.key)
        if held.corrected {
            held.key = pointed
            held.downKey = pointed
            held.corrected = false
        }
        held.key.action = .symbol(alternate)
        held.key.title = alternate
        touches[id] = held
        press(id, held.key)
        onMenuFeedback?()
    }

    // MARK: - 한/영 키 메뉴

    private func startMenuTimer(_ id: TouchID) {
        menuTimer?.invalidate()
        menuTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.openMenu(id) }
        }
    }

    private func openMenu(_ id: TouchID) {
        // 이미 입력했거나 다른 키로 끌고 갔으면 띄우지 않는다.
        guard let held = touches[id], case .press = held.mode, held.key.action == .language else { return }
        touches[id] = nil
        release(id, held.key)
        let menu = LanguageMenu(above: held.key.frame, in: bounds.width)
        menu.onSelect = { [weak self] item in
            self?.closeMenu()
            self?.onMenu?(item)
        }
        addSubview(menu)
        self.menu = menu
        menuTouch = id
        menuTouchOnKey = true
        updateAccessibility()
        onMenuFeedback?()
        UIAccessibility.post(notification: .screenChanged, argument: menu.accessibilityItems.first)
    }

    func closeMenu() {
        menuTimer?.invalidate()
        menuTouch = nil
        guard let menu else { return }
        menu.removeFromSuperview()
        self.menu = nil
        updateAccessibility()
    }

    private func press(_ id: TouchID, _ key: Key) {
        keyViews[key.id]?.isPressed = true
        if key.showsPopup {
            let popup = PopupView(key: key, in: bounds.width)
            addSubview(popup)
            popups[id] = popup
        }
    }

    private func release(_ id: TouchID, _ key: Key) {
        keyViews[key.id]?.isPressed = false
        popups.removeValue(forKey: id)?.removeFromSuperview()
    }

    /// 패널을 열면 진행 중이던 키 입력과 반복 삭제를 멈춘다.
    private func cancelKeyTouches() {
        closeMenu()
        deleteTimer?.invalidate()
        deleteTimer = nil
        cursorTimer?.invalidate()
        cursorTimer = nil
        alternateTimer?.invalidate()
        isRepeating = false
        endSlide(animated: false)
        let held = touches
        touches = [:]
        for (id, _) in held { popups.removeValue(forKey: id)?.removeFromSuperview() }
        keyViews.values.forEach {
            $0.isPressed = false
            $0.isFaded = false
        }
        var swiped = false
        var armed = false
        var spaceArmed = false
        var heldShift = false
        for touch in held.values {
            switch touch.mode {
            case .delete(_, let isSwiping, let isArmed):
                swiped = swiped || isSwiping
                armed = armed || (isSwiping && isArmed)
            case .space(_, let isArmed, _):
                spaceArmed = spaceArmed || isArmed
            case .shift:
                heldShift = true
            default:
                break
            }
        }
        if armed { onLineArm?(false) }
        if spaceArmed { onSpaceArm?(false) }
        setSpaceArmed(false)
        if swiped { onAction?(.cancelDelete) }
        if heldShift { onAction?(.shiftRelease) }
    }

    private func startDeleting() {
        deleteTimer?.invalidate()
        isRepeating = false
        var count = 0
        // 순정처럼 0.5초 뒤부터 글자를 반복해 지우고, 2.5초부터는 단어째 지운다.
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                count += 1
                if count >= 10 { self?.isRepeating = true }
                if count >= 50 {
                    if count % 6 == 0 { self?.onAction?(.deleteWord) }
                } else if count >= 10, count % (count < 30 ? 2 : 1) == 0 {
                    self?.onAction?(.backspace)
                }
            }
        }
    }

    private func startCursorTimer(_ id: TouchID) {
        cursorTimer?.invalidate()
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, var held = self.touches[id] else { return }
                switch held.mode {
                case .press:
                    break
                case .space(_, let armed, let wasArmed) where !armed && !wasArmed:
                    break
                default:
                    return
                }
                held.mode = .cursor(last: held.location)
                self.touches[id] = held
                self.keyViews.values.forEach { $0.isFaded = true }
            }
        }
    }
}
