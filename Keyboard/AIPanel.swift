import KeyboardCore
import UIKit
import UniformTypeIdentifiers

// AI 줄의 상태와 누른 동작. 화면은 상태만 그리고 요청·글 처리는 컨트롤러가 한다.
enum AIBarState: Equatable {
    case hidden
    case button
    case menu
    case tones
    case loading(title: String)
    /// `original`이 있으면 원문과 달라진 낱말을 표시한다(다듬기). 말투·번역은 거의 다 바뀌어 표시하지 않는다.
    case preview(title: String, text: String, original: String? = nil)
    case failed(title: String, message: String)
    /// 답장: 받은 메시지를 iOS ‘붙여넣기’ 단추로 받기를 기다린다. `notice`는 못 받은 이유.
    case paste(notice: String? = nil)
    /// 답장 후보. 누르면 커서 자리에 넣는다.
    case replies([String])
}

enum AIBarAction: Equatable {
    case open, close, refine, tones, tone(Int), translate, retry, apply
    /// 답장을 고름, 붙여넣기 단추로 받은 메시지(글이 아니면 nil), 고른 후보.
    case reply, pasted(String?), pick(Int)
}

extension AIBarState {
    /// 자판 자리를 패널로 덮는 상태인지.
    var coversKeyboard: Bool {
        switch self {
        case .loading, .preview, .failed, .paste, .replies: true
        default: false
        }
    }

    /// 추천 줄 대신 AI 줄을 보여 주는 상태인지.
    var hidesSuggestionBar: Bool {
        switch self {
        case .menu, .tones, .loading, .preview, .failed, .paste, .replies: true
        default: false
        }
    }
}

/// 추천 줄 왼쪽의 AI 버튼, 메뉴 줄, 결과 패널을 그린다.
final class AIPanel: UIView {
    var onAction: ((AIBarAction) -> Void)?
    var state: AIBarState = .hidden {
        didSet {
            guard state != oldValue else { return }
            applyState()
            setNeedsLayout()
            if bounds.width > 0 { layoutIfNeeded() }
        }
    }

    private let openButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private var choiceButtons: [UIButton] = []
    private var choiceActions: [AIBarAction] = []
    private var dividers: [UIView] = []
    private let titleLabel = UILabel()
    private let retryButton = UIButton(type: .system)
    private let coverView = UIView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let loadingLabel = UILabel()
    private let resultCard = UIView()
    /// TextKit 2는 줄바꿈 없는 긴 글을 밀 때마다 통째로 다시 그려 버벅인다(4,000자에서 한 걸음에 수십 ms).
    private let resultView = UITextView(usingTextLayoutManager: false)
    private let applyButton = UIButton(type: .system)
    private let errorLabel = UILabel()
    /// 답장을 처음 쓸 때 만든다.
    private var pasteControl: UIPasteControl?
    private let replyScroll = UIScrollView()
    private let replyStack = UIStackView()

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = true

        openButton.setImage(UIImage(systemName: "sparkles",
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)), for: .normal)
        openButton.tintColor = .barText
        openButton.accessibilityIdentifier = "ai-open"
        openButton.accessibilityLabel = "AI"
        openButton.addAction(UIAction { [weak self] _ in self?.onAction?(.open) }, for: .touchUpInside)
        addSubview(openButton)

        closeButton.setImage(UIImage(systemName: "xmark",
                                     withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)), for: .normal)
        closeButton.tintColor = .barText
        closeButton.accessibilityIdentifier = "ai-close"
        closeButton.accessibilityLabel = "닫기"
        closeButton.addAction(UIAction { [weak self] _ in self?.onAction?(.close) }, for: .touchUpInside)
        addSubview(closeButton)

        for index in 0..<4 {
            let button = UIButton(type: .system)
            button.titleLabel?.font = .systemFont(ofSize: 17)
            button.titleLabel?.lineBreakMode = .byTruncatingMiddle
            button.tintColor = .barText
            button.addAction(UIAction { [weak self] _ in
                guard let self, index < choiceActions.count else { return }
                onAction?(choiceActions[index])
            }, for: .touchUpInside)
            addSubview(button)
            choiceButtons.append(button)
        }
        for _ in 0..<4 {
            let line = UIView()
            line.backgroundColor = .themeSeparator
            addSubview(line)
            dividers.append(line)
        }

        titleLabel.font = .systemFont(ofSize: 17)
        titleLabel.textColor = .barText
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isAccessibilityElement = true
        addSubview(titleLabel)

        retryButton.setTitle("다시", for: .normal)
        retryButton.titleLabel?.font = .systemFont(ofSize: 17)
        retryButton.tintColor = .barText
        retryButton.accessibilityIdentifier = "ai-retry"
        retryButton.accessibilityLabel = "다시"
        retryButton.addAction(UIAction { [weak self] _ in self?.onAction?(.retry) }, for: .touchUpInside)
        addSubview(retryButton)

        // 완전히 투명하면 확장에서 터치를 못 받아 자판처럼 아주 옅은 배경색을 쓴다.
        coverView.backgroundColor = UIColor(white: 0.5, alpha: 0.001)
        addSubview(coverView)

        spinner.color = .themeSecondaryText
        spinner.hidesWhenStopped = true
        coverView.addSubview(spinner)

        loadingLabel.text = "만드는 중…"
        loadingLabel.font = .systemFont(ofSize: 17)
        loadingLabel.textColor = .aiText
        loadingLabel.textAlignment = .center
        loadingLabel.isAccessibilityElement = true
        coverView.addSubview(loadingLabel)

        resultCard.backgroundColor = .key
        resultCard.layer.cornerRadius = 9
        resultCard.layer.cornerCurve = .continuous
        coverView.addSubview(resultCard)

        resultView.backgroundColor = .clear
        resultView.isEditable = false
        resultView.isSelectable = false
        resultView.isScrollEnabled = true
        resultView.font = .systemFont(ofSize: 17)
        resultView.textColor = .aiText
        resultView.textContainerInset = .zero
        resultView.textContainer.lineFragmentPadding = 0
        resultView.topEdgeEffect.isHidden = true
        resultView.bottomEdgeEffect.isHidden = true
        resultView.accessibilityIdentifier = "ai-result"
        resultView.accessibilityLabel = "AI 결과"
        resultView.isAccessibilityElement = true
        resultCard.addSubview(resultView)

        applyButton.setTitle("바꾸기", for: .normal)
        applyButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        applyButton.setTitleColor(.themeAccentText, for: .normal)
        applyButton.backgroundColor = .themeAccent
        applyButton.layer.cornerRadius = 9
        applyButton.layer.cornerCurve = .continuous
        applyButton.accessibilityIdentifier = "ai-apply"
        applyButton.accessibilityLabel = "바꾸기"
        applyButton.addAction(UIAction { [weak self] _ in self?.onAction?(.apply) }, for: .touchUpInside)
        coverView.addSubview(applyButton)

        errorLabel.font = .systemFont(ofSize: 17)
        errorLabel.textColor = .aiText
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        errorLabel.accessibilityIdentifier = "ai-error"
        errorLabel.isAccessibilityElement = true
        coverView.addSubview(errorLabel)

        replyScroll.topEdgeEffect.isHidden = true
        replyScroll.bottomEdgeEffect.isHidden = true
        replyScroll.accessibilityIdentifier = "ai-replies"
        replyStack.axis = .vertical
        replyStack.spacing = 6
        replyStack.translatesAutoresizingMaskIntoConstraints = false
        replyScroll.addSubview(replyStack)
        let content = replyScroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            replyStack.topAnchor.constraint(equalTo: content.topAnchor),
            replyStack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            replyStack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            replyStack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            replyStack.widthAnchor.constraint(equalTo: replyScroll.frameLayoutGuide.widthAnchor),
        ])
        coverView.addSubview(replyScroll)

        applyState()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// 지금 상태에서 접근성으로 읽을 요소들.
    var accessibilityItems: [Any] {
        switch state {
        case .hidden:
            []
        case .button:
            [openButton]
        case .menu, .tones:
            [closeButton] + choiceButtons.filter { !$0.isHidden }
        case .loading:
            [closeButton, titleLabel, loadingLabel]
        case .preview:
            [closeButton, titleLabel, retryButton, resultView, applyButton]
        case .failed:
            [closeButton, titleLabel, retryButton, errorLabel]
        case .paste:
            [closeButton, titleLabel, errorLabel] + (pasteControl.map { [$0] } ?? [])
        case .replies:
            [closeButton, titleLabel, retryButton] + replyStack.arrangedSubviews
        }
    }

    private func configureChoices(_ items: [(id: String, title: String, action: AIBarAction)]) {
        choiceActions = items.map(\.action)
        for (index, button) in choiceButtons.enumerated() {
            button.isHidden = index >= items.count
            dividers[index].isHidden = button.isHidden
            guard index < items.count else { continue }
            let item = items[index]
            button.setTitle(item.title, for: .normal)
            button.accessibilityIdentifier = item.id
            button.accessibilityLabel = item.title
        }
    }

    private func applyState() {
        // 이전 상태의 결과 글은 메모리와 화면에서 지운다.
        resultView.text = ""
        resultView.accessibilityValue = nil
        errorLabel.text = nil
        errorLabel.accessibilityLabel = nil
        titleLabel.text = nil
        titleLabel.accessibilityLabel = nil
        spinner.stopAnimating()
        spinner.isHidden = true
        loadingLabel.isHidden = true
        resultCard.isHidden = true
        resultView.isHidden = true
        applyButton.isHidden = true
        errorLabel.isHidden = true
        retryButton.isHidden = true
        pasteControl?.isHidden = true
        replyScroll.isHidden = true
        for view in replyStack.arrangedSubviews { view.removeFromSuperview() }

        openButton.isHidden = state != .button
        let showsChoices = state == .menu || state == .tones
        closeButton.isHidden = !(showsChoices || state.coversKeyboard)
        for button in choiceButtons { button.isHidden = !showsChoices }
        for line in dividers { line.isHidden = !showsChoices }
        titleLabel.isHidden = !state.coversKeyboard
        coverView.isHidden = !state.coversKeyboard

        switch state {
        case .hidden, .button:
            break
        case .menu:
            configureChoices([("ai-refine", "다듬기", .refine),
                              ("ai-tones", "말투", .tones),
                              ("ai-translate", "번역", .translate),
                              ("ai-reply", "답장", .reply)])
        case .tones:
            configureChoices([("ai-tone-0", "정중하게", .tone(0)),
                              ("ai-tone-1", "친근하게", .tone(1)),
                              ("ai-tone-2", "짧게", .tone(2))])
        case .loading(let title):
            titleLabel.text = title
            titleLabel.accessibilityLabel = title
            loadingLabel.isHidden = false
            spinner.isHidden = false
            spinner.startAnimating()
        case .preview(let title, let text, let original):
            titleLabel.text = title
            titleLabel.accessibilityLabel = title
            retryButton.isHidden = false
            resultCard.isHidden = false
            resultView.isHidden = false
            resultView.attributedText = Self.resultText(text, comparedTo: original)
            // 표시와 상관없이 VoiceOver는 결과 글만 읽는다.
            resultView.accessibilityValue = text
            // UITextView는 글을 바꿔도 내려 둔 자리를 지킨다. 새 결과는 처음부터 보여 준다.
            resultView.setContentOffset(CGPoint(x: 0, y: -resultView.adjustedContentInset.top), animated: false)
            applyButton.isHidden = false
        case .failed(let title, let message):
            titleLabel.text = title
            titleLabel.accessibilityLabel = title
            retryButton.isHidden = false
            errorLabel.text = message
            errorLabel.accessibilityLabel = message
            errorLabel.isHidden = false
        case .paste(let notice):
            titleLabel.text = "답장"
            titleLabel.accessibilityLabel = "답장"
            let message = notice ?? "받은 메시지를 복사한 뒤 ‘붙여넣기’를 누르면 답장을 제안해요."
            errorLabel.text = message
            errorLabel.accessibilityLabel = message
            errorLabel.isHidden = false
            showPasteControl()
            if let notice { UIAccessibility.post(notification: .announcement, argument: notice) }
        case .replies(let replies):
            titleLabel.text = "답장"
            titleLabel.accessibilityLabel = "답장"
            retryButton.isHidden = false
            for (index, reply) in replies.enumerated() { replyStack.addArrangedSubview(replyButton(reply, index)) }
            replyScroll.isHidden = false
            replyScroll.setContentOffset(.zero, animated: false)
        }
    }

    /// iOS가 그리는 단추라 허용할지 묻지 않고, 누를 때만 복사한 글이 온다.
    private func showPasteControl() {
        if pasteControl == nil {
            let configuration = UIPasteControl.Configuration()
            configuration.displayMode = .iconAndLabel
            configuration.cornerStyle = .capsule
            let control = UIPasteControl(configuration: configuration)
            pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [UTType.text.identifier])
            control.target = self
            control.accessibilityIdentifier = "ai-paste"
            coverView.addSubview(control)
            pasteControl = control
        }
        pasteControl?.isHidden = false
    }

    /// 넣기 전에 다 읽을 수 있게 줄이지 않고 전부 보인다.
    private func replyButton(_ text: String, _ index: Int) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.attributedTitle = AttributedString(text, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 17)]))
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.baseForegroundColor = .aiText
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 13, leading: 12, bottom: 13, trailing: 12)
        configuration.background.backgroundColor = .key
        configuration.background.cornerRadius = 9
        let button = UIButton(configuration: configuration)
        button.contentHorizontalAlignment = .leading
        button.accessibilityIdentifier = "ai-reply-\(index)"
        button.accessibilityLabel = text
        button.addAction(UIAction { [weak self] _ in self?.onAction?(.pick(index)) }, for: .touchUpInside)
        return button
    }

    override func canPaste(_ itemProviders: [NSItemProvider]) -> Bool {
        if case .paste = state { true } else { false }
    }

    override func paste(itemProviders: [NSItemProvider]) {
        guard case .paste = state else { return }
        // 암호 관리 앱이 숨기라고 한 글은 읽지 않는다.
        guard let item = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) }),
              !item.registeredTypeIdentifiers.contains("org.nspasteboard.ConcealedType") else {
            onAction?(.pasted(nil))
            return
        }
        _ = item.loadObject(ofClass: String.self) { [weak self] text, _ in
            Task { @MainActor in
                // 그 사이 닫았으면 보내지 않는다.
                guard let self, self.window != nil, case .paste = self.state else { return }
                self.onAction?(.pasted(text))
            }
        }
    }

    /// 바뀐 낱말은 색만으로 구별하지 않게 굵기와 밑줄도 함께 쓴다.
    private static func resultText(_ text: String, comparedTo original: String?) -> NSAttributedString {
        let string = NSMutableAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 17), .foregroundColor: UIColor.aiText,
        ])
        guard let original else { return string }
        for range in WordDiff.added(from: original, to: text) {
            string.addAttributes([.font: UIFont.systemFont(ofSize: 17, weight: .bold),
                                  .foregroundColor: UIColor.themeMark,
                                  .underlineStyle: NSUnderlineStyle.single.rawValue],
                                 range: NSRange(range, in: text))
        }
        return string
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let height = bounds.height
        let bar = KeyboardView.barHeight
        openButton.frame = CGRect(x: 0, y: 0, width: 40, height: bar)
        coverView.frame = CGRect(x: 0, y: bar, width: width, height: max(0, height - bar))

        let showsChoices = state == .menu || state == .tones
        if showsChoices {
            let cell = width / CGFloat(choiceActions.count + 1)
            closeButton.frame = CGRect(x: 4, y: 6, width: cell - 8, height: 38)
            for (index, button) in choiceButtons.enumerated() {
                button.frame = CGRect(x: CGFloat(index + 1) * cell + 4, y: 6, width: cell - 8, height: 38)
            }
            for (index, line) in dividers.enumerated() {
                line.frame = CGRect(x: CGFloat(index + 1) * cell - 0.5, y: 13, width: 1, height: 24)
            }
        } else {
            closeButton.frame = CGRect(x: 0, y: 0, width: 44, height: bar)
            retryButton.frame = CGRect(x: width - 68, y: 0, width: 64, height: bar)
            let right = retryButton.isHidden ? width - 44 : width - 68
            titleLabel.frame = CGRect(x: 44, y: 0, width: max(0, right - 44), height: bar)
        }

        let cw = coverView.bounds.width
        let ch = coverView.bounds.height
        guard cw > 0, ch > 0 else { return }
        spinner.center = CGPoint(x: cw / 2, y: ch / 2 - 18)
        loadingLabel.frame = CGRect(x: 16, y: spinner.frame.maxY + 10, width: cw - 32, height: 24)
        let margin: CGFloat = 6.67
        let applyHeight: CGFloat = 43
        applyButton.frame = CGRect(x: margin, y: ch - applyHeight - 10, width: cw - margin * 2, height: applyHeight)
        resultCard.frame = CGRect(x: margin, y: 4, width: cw - margin * 2, height: max(40, applyButton.frame.minY - 8))
        resultView.frame = resultCard.bounds.insetBy(dx: 10, dy: 10)
        errorLabel.frame = CGRect(x: 20, y: 20, width: cw - 40, height: max(0, ch - 40))
        if case .paste = state, let pasteControl {
            let size = CGSize(width: max(140, pasteControl.intrinsicContentSize.width), height: 44)
            pasteControl.frame = CGRect(x: (cw - size.width) / 2, y: ch / 2 + 8, width: size.width, height: size.height)
            errorLabel.frame = CGRect(x: 20, y: 8, width: cw - 40, height: max(0, pasteControl.frame.minY - 16))
        }
        replyScroll.frame = CGRect(x: margin, y: 4, width: cw - margin * 2, height: max(0, ch - 14))
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled else { return nil }
        if state.coversKeyboard {
            // 패널이 떠 있으면 아래 자판 대신 패널이 터치를 받는다.
            return super.hitTest(point, with: event) ?? self
        }
        // AI 버튼과 메뉴 줄만 받고 나머지 터치는 추천 줄·자판에 넘긴다.
        for subview in subviews.reversed() where !subview.isHidden {
            let converted = subview.convert(point, from: self)
            if let hit = subview.hitTest(converted, with: event) { return hit }
        }
        return nil
    }
}
