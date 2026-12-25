import KeyboardCore
import UIKit
import UniformTypeIdentifiers

/// 자판 자리를 덮는 ‘담아 둔 글’ 판. 글은 사용자가 iOS의 붙여넣기 단추를 눌렀을 때만 받는다.
final class ClipPanel: UIView, UITableViewDataSource, UITableViewDelegate {
    enum Content: Equatable {
        case clips([Clip])
        case unreadable
        case needsFullAccess
        /// 비밀번호·인증번호·카드 같은 칸.
        case blocked
    }

    var onPick: ((Clip) -> Void)?
    /// 붙여넣기 단추로 받은 글. 글이 아니면 nil.
    var onPaste: ((String?) -> Void)?
    var onRemove: ((Clip) -> Void)?
    var onRemoveAll: (() -> Void)?
    /// 있으면 저절로 담는 중이라는 표시와 멈추는 단추를 보인다.
    var onStopAuto: (() -> Void)? { didSet { stopButton.isHidden = onStopAuto == nil } }
    /// 남은 시간을 다시 그릴 때. 새 내용은 `content`에 넣는다.
    var onRefresh: (() -> Void)?
    var onTouch: (() -> Void)?
    var onShowPhrases: (() -> Void)?
    var onClose: (() -> Void)?

    var content: Content { didSet { if content != oldValue { apply() } else { table.reloadData() } } }
    /// 담지 못한 이유처럼 잠깐 알릴 말. 위 단추 옆에 보인다.
    var notice: String? {
        didSet {
            noticeLabel.text = notice
            if let notice { UIAccessibility.post(notification: .announcement, argument: notice) }
        }
    }

    private let remaining: (Clip) -> TimeInterval
    private let table = UITableView(frame: .zero, style: .plain)
    private let messageLabel = UILabel()
    private let noticeLabel = UILabel()
    private let pasteControl: UIPasteControl
    private let backButton = UIButton(type: .system)
    private let phrasesButton = UIButton(type: .system)
    private let clearButton = UIButton(type: .system)
    private let stopButton = UIButton(type: .system)
    private var ticking: Task<Void, Never>?
    private var clips: [Clip] = []
    private static let barHeight: CGFloat = 44
    private static let topHeight: CGFloat = 48

    init(content: Content, returnTitle: String, remaining: @escaping (Clip) -> TimeInterval) {
        self.content = content
        self.remaining = remaining
        let configuration = UIPasteControl.Configuration()
        configuration.displayMode = .iconAndLabel
        configuration.cornerStyle = .capsule
        pasteControl = UIPasteControl(configuration: configuration)
        super.init(frame: .zero)

        pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [UTType.text.identifier])
        pasteControl.target = self
        pasteControl.accessibilityIdentifier = "clip-paste"
        addSubview(pasteControl)

        noticeLabel.font = .preferredFont(forTextStyle: .footnote)
        noticeLabel.adjustsFontSizeToFitWidth = true
        noticeLabel.minimumScaleFactor = 0.7
        noticeLabel.numberOfLines = 2
        noticeLabel.textColor = .themeText
        noticeLabel.accessibilityIdentifier = "clip-notice"
        addSubview(noticeLabel)

        messageLabel.font = .preferredFont(forTextStyle: .subheadline)
        messageLabel.adjustsFontSizeToFitWidth = true
        messageLabel.minimumScaleFactor = 0.6
        messageLabel.textColor = .themeText
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        addSubview(messageLabel)

        table.backgroundColor = .clear
        table.separatorColor = .themeSeparator
        table.contentInsetAdjustmentBehavior = .never
        table.topEdgeEffect.isHidden = true
        table.bottomEdgeEffect.isHidden = true
        table.dataSource = self
        table.delegate = self
        table.accessibilityIdentifier = "clip-list"
        addSubview(table)

        setUp(backButton, returnTitle, "clip-back") { $0.onClose?() }
        backButton.accessibilityLabel = "문자"
        setUp(phrasesButton, "문구", "clip-phrases") { $0.onShowPhrases?() }
        setUp(clearButton, "모두 지우기", "clip-clear") { $0.onRemoveAll?() }
        setUp(stopButton, "저절로 담기 멈추기", "clip-stop-auto") { $0.onStopAuto?() }
        stopButton.titleLabel?.font = .systemFont(ofSize: 14)
        stopButton.titleLabel?.adjustsFontSizeToFitWidth = true
        stopButton.isHidden = true
        apply()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setUp(_ button: UIButton, _ title: String, _ identifier: String, action: @escaping (ClipPanel) -> Void) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15)
        button.tintColor = .themeText
        button.accessibilityIdentifier = identifier
        button.addAction(UIAction { [unowned self] _ in
            onTouch?()
            action(self)
        }, for: .touchUpInside)
        addSubview(button)
    }

    private func apply() {
        let message: (text: String, identifier: String)?
        var canPaste = true
        clips = []
        switch content {
        case .clips(let list):
            clips = list
            message = list.isEmpty
                ? ("다른 앱에서 복사한 뒤 위의 ‘붙여넣기’를 누르면 여기에 1시간 동안 담깁니다.", "clip-empty") : nil
        case .unreadable:
            message = ("지금은 담아 둔 글을 읽을 수 없어요. 잠시 뒤 다시 열어 주세요.", "clip-unreadable")
        case .needsFullAccess:
            message = ("‘전체 접근’이 꺼져 있어 붙여넣기를 받을 수 없어요.\n설정 › 일반 › 키보드 › 키보드 › AI 키보드에서 ‘전체 접근 허용’을 켜 주세요.",
                       "clip-needs-access")
            canPaste = false
        case .blocked:
            message = ("비밀번호나 인증번호처럼 민감한 칸에서는 담아 둔 글을 열지 않아요.", "clip-blocked")
            canPaste = false
        }
        messageLabel.text = message?.text
        messageLabel.accessibilityIdentifier = message?.identifier
        messageLabel.isHidden = message == nil
        table.isHidden = message != nil
        pasteControl.isHidden = !canPaste
        noticeLabel.isHidden = !canPaste
        clearButton.isHidden = clips.isEmpty
        table.reloadData()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bottom = bounds.height - Self.barHeight
        let top = pasteControl.isHidden ? 4 : Self.topHeight
        let paste = pasteControl.intrinsicContentSize
        pasteControl.frame = CGRect(x: 12, y: 6, width: max(110, paste.width), height: 36)
        noticeLabel.frame = CGRect(x: pasteControl.frame.maxX + 10, y: 4,
                                   width: max(0, bounds.width - pasteControl.frame.maxX - 22), height: 40)
        table.frame = CGRect(x: 0, y: top, width: bounds.width, height: max(0, bottom - top))
        messageLabel.frame = CGRect(x: 16, y: top, width: max(0, bounds.width - 32), height: max(0, bottom - top))
        backButton.frame = CGRect(x: 0, y: bottom, width: 52, height: Self.barHeight)
        phrasesButton.frame = CGRect(x: 60, y: bottom, width: 60, height: Self.barHeight)
        stopButton.frame = CGRect(x: 124, y: bottom, width: max(0, bounds.width - 232), height: Self.barHeight)
        clearButton.frame = CGRect(x: bounds.width - 104, y: bottom, width: 96, height: Self.barHeight)
    }

    /// 열어 둔 채 시간이 지나도 끝난 글이 남아 보이지 않게 한다.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        ticking?.cancel()
        ticking = nil
        guard window != nil else { return }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled, let self else { return }
                // 밀어서 지우는 중에 줄을 다시 그리면 그 동작이 닫힌다.
                if !self.table.isEditing { self.onRefresh?() }
            }
        }
    }

    // MARK: - 붙여넣기 단추

    override func canPaste(_ itemProviders: [NSItemProvider]) -> Bool { !pasteControl.isHidden }

    override func paste(itemProviders: [NSItemProvider]) {
        onTouch?()
        guard let item = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else {
            onPaste?(nil)
            return
        }
        _ = item.loadObject(ofClass: String.self) { [weak self] text, _ in
            Task { @MainActor in
                // 그 사이 판이 닫혔으면 담지 않는다.
                guard let self, self.window != nil else { return }
                self.onPaste?(text)
            }
        }
    }

    // MARK: - 목록

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { clips.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let clip = clips[indexPath.row]
        let line = Phrase(text: clip.text).firstLine
        let left = "\(max(1, Int((remaining(clip) / 60).rounded(.up))))분 남음"
        let cell = UITableViewCell()
        var content = UIListContentConfiguration.valueCell()
        content.text = line
        content.secondaryText = left
        content.prefersSideBySideTextAndSecondaryText = true
        content.textProperties.font = .preferredFont(forTextStyle: .body)
        content.textProperties.color = .themeText
        content.textProperties.numberOfLines = 1
        content.textProperties.lineBreakMode = .byTruncatingTail
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .footnote)
        content.secondaryTextProperties.color = .barTextHighlighted
        cell.contentConfiguration = content
        cell.backgroundColor = .clear
        let selected = UIView()
        selected.backgroundColor = .pressedKey
        cell.selectedBackgroundView = selected
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = "\(line), \(left)"
        cell.accessibilityTraits = .button
        cell.accessibilityIdentifier = "clip-\(indexPath.row)"
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        onTouch?()
        onPick?(clips[indexPath.row])
    }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let clip = clips[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: "지우기") { [weak self] _, _, done in
            done(true)
            self?.onRemove?(clip)
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }
}
