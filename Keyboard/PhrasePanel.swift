import KeyboardCore
import UIKit

/// 자판 자리를 덮는 문구 판. 목록은 밖에서 받는다.
final class PhrasePanel: UIView, UITableViewDataSource, UITableViewDelegate {
    enum Content {
        case phrases([Phrase])
        case unreadable
    }

    var onPick: ((String) -> Void)?
    /// 버튼을 누르는 순간(소리·진동).
    var onTouch: (() -> Void)?
    var onClose: (() -> Void)?
    /// 있으면 ‘담아 둔 글’로 가는 단추를 보인다.
    var onShowClips: (() -> Void)? { didSet { clipsButton.isHidden = onShowClips == nil } }

    /// 날짜와 시각 자리를 채울 때. 시험에서 바꿔 끼운다.
    var now: () -> Date = { .now }

    private let phrases: [Phrase]
    private let table = UITableView(frame: .zero, style: .plain)
    private let messageLabel = UILabel()
    private let backButton = UIButton(type: .system)
    private let clipsButton = UIButton(type: .system)
    /// 연달아 눌러도 한 번만 넣는다.
    private var picked = false
    private static let barHeight: CGFloat = 44

    init(content: Content, returnTitle: String) {
        let message: (text: String, identifier: String)?
        switch content {
        case .phrases(let list):
            phrases = list
            message = list.isEmpty ? ("앱의 ‘자주 쓰는 문구’에서 추가하세요", "phrase-empty") : nil
        case .unreadable:
            phrases = []
            message = ("문구를 읽지 못했어요. AI 키보드 앱에서 확인해 주세요.", "phrase-unreadable")
        }
        super.init(frame: .zero)

        if let message {
            messageLabel.text = message.text
            messageLabel.font = .preferredFont(forTextStyle: .subheadline)
            messageLabel.adjustsFontForContentSizeCategory = true
            messageLabel.adjustsFontSizeToFitWidth = true
            messageLabel.textColor = .themeText
            messageLabel.textAlignment = .center
            messageLabel.numberOfLines = 0
            messageLabel.accessibilityIdentifier = message.identifier
            addSubview(messageLabel)
        } else {
            table.backgroundColor = .clear
            table.separatorColor = .themeSeparator
            table.contentInsetAdjustmentBehavior = .never
            // 가장자리 흐림 효과가 첫 줄을 뭉개고 키보드의 둥근 모서리를 덮는다.
            table.topEdgeEffect.isHidden = true
            table.bottomEdgeEffect.isHidden = true
            table.dataSource = self
            table.delegate = self
            table.accessibilityIdentifier = "phrase-list"
            addSubview(table)
        }

        backButton.setTitle(returnTitle, for: .normal)
        backButton.titleLabel?.font = .systemFont(ofSize: 15)
        backButton.tintColor = .themeText
        backButton.accessibilityIdentifier = "phrase-back"
        backButton.accessibilityLabel = "문자"
        backButton.addAction(UIAction { [unowned self] _ in
            onTouch?()
            onClose?()
        }, for: .touchUpInside)
        addSubview(backButton)

        clipsButton.setTitle("담아 둔 글", for: .normal)
        clipsButton.titleLabel?.font = .systemFont(ofSize: 15)
        clipsButton.tintColor = .themeText
        clipsButton.accessibilityIdentifier = "phrase-clips"
        clipsButton.isHidden = true
        clipsButton.addAction(UIAction { [unowned self] _ in
            onTouch?()
            onShowClips?()
        }, for: .touchUpInside)
        addSubview(clipsButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = bounds.height - Self.barHeight
        let wasWide = isWide
        table.frame = CGRect(x: 0, y: 4, width: bounds.width, height: max(0, top - 4))
        if isWide != wasWide { table.reloadData() }
        messageLabel.frame = CGRect(x: 16, y: 4, width: max(0, bounds.width - 32), height: max(0, top - 4))
        backButton.frame = CGRect(x: 0, y: top, width: 52, height: Self.barHeight)
        clipsButton.frame = CGRect(x: 60, y: top, width: 90, height: Self.barHeight)
    }

    // MARK: - 목록

    /// 가로 화면. 낮아서 제목과 내용을 한 줄에 둔다.
    private var isWide: Bool { table.bounds.width >= KeyboardView.splitWidth }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { phrases.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        // 들어갈 글 그대로 보인다.
        let phrase = phrases[indexPath.row].shown(at: now())
        let cell = UITableViewCell()
        let titled = phrase.title.contains { !$0.isWhitespace }
        var content = UIListContentConfiguration.subtitleCell()
        content.text = titled ? phrase.title : phrase.firstLine
        content.secondaryText = titled ? phrase.firstLine : nil
        content.textProperties.font = .preferredFont(forTextStyle: titled ? .headline : .body)
        content.textProperties.color = .themeText
        content.textProperties.numberOfLines = 1
        content.textProperties.lineBreakMode = .byTruncatingTail
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.secondaryTextProperties.color = .barTextHighlighted
        content.secondaryTextProperties.numberOfLines = 1
        content.secondaryTextProperties.lineBreakMode = .byTruncatingTail
        if titled, isWide {
            let line = NSMutableAttributedString(string: phrase.title, attributes: [
                .font: content.textProperties.font, .foregroundColor: UIColor.themeText])
            line.append(NSAttributedString(string: "   " + phrase.firstLine, attributes: [
                .font: content.secondaryTextProperties.font, .foregroundColor: UIColor.barTextHighlighted]))
            content.attributedText = line
            content.secondaryText = nil
        }
        cell.contentConfiguration = content
        cell.backgroundColor = .clear
        let selected = UIView()
        selected.backgroundColor = .pressedKey
        cell.selectedBackgroundView = selected
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = titled ? "\(phrase.title), \(phrase.firstLine)" : phrase.firstLine
        cell.accessibilityTraits = .button
        cell.accessibilityIdentifier = "phrase-\(indexPath.row)"
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard !picked else { return }
        picked = true
        onTouch?()
        // 판을 연 때가 아니라 누른 때의 시각이다.
        onPick?(phrases[indexPath.row].filled(at: now()).text)
    }
}
