import UIKit

/// 자판 자리를 덮는 이모지 판. 목록과 최근 기록은 밖에서 받는다.
final class EmojiPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDelegateFlowLayout {
    typealias Group = (title: String, symbol: String, emoji: [String])

    var onEmoji: ((String) -> Void)?
    var onDelete: (() -> Void)?
    /// 버튼을 누르는 순간(소리·진동).
    var onTouch: (() -> Void)?
    var onClearRecent: (() -> Void)?
    var onClose: (() -> Void)?
    var onSearch: (() -> Void)?

    private var groups: [Group]
    private var hasRecent: Bool
    private let collection: UICollectionView
    private let searchButton = UIButton(type: .system)
    private let backButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private var tabs: [UIButton] = []
    private var deleteTimer: Timer?
    /// 세로는 8칸. 가로는 낮아서 두 줄만 보이므로 한 줄에 더 넣는다.
    static func columns(width: CGFloat) -> Int { width < KeyboardView.splitWidth ? 8 : Int((width - 12) / 48) }
    private static let barHeight: CGFloat = 44

    /// 최근 목록은 여는 순간의 것으로 둔다. 누르는 동안 자리가 바뀌면 잘못 누르기 쉽다.
    init(groups: [Group], recent: [String], returnTitle: String) {
        hasRecent = !recent.isEmpty
        self.groups = (recent.isEmpty ? [] : [("최근 사용", "clock", recent)]) + groups
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = UIEdgeInsets(top: 0, left: 6, bottom: 4, right: 6)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)

        collection.backgroundColor = .clear
        collection.contentInsetAdjustmentBehavior = .never
        // 가장자리 흐림 효과가 첫 제목을 뭉개고 키보드의 둥근 모서리를 덮는다.
        collection.topEdgeEffect.isHidden = true
        collection.bottomEdgeEffect.isHidden = true
        collection.dataSource = self
        collection.delegate = self
        collection.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
        collection.register(EmojiHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                            withReuseIdentifier: "header")
        collection.accessibilityIdentifier = "emoji-list"
        addSubview(collection)

        var search = UIButton.Configuration.plain()
        search.image = UIImage(systemName: "magnifyingglass", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14))
        search.imagePadding = 6
        search.attributedTitle = AttributedString("이모지 검색", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 15)]))
        search.baseForegroundColor = .aiText
        search.background.backgroundColor = .key
        search.background.cornerRadius = 9
        searchButton.configuration = search
        searchButton.contentHorizontalAlignment = .leading
        searchButton.accessibilityIdentifier = "emoji-search"
        searchButton.accessibilityLabel = "이모지 검색"
        searchButton.addAction(UIAction { [unowned self] _ in
            onTouch?()
            onSearch?()
        }, for: .touchUpInside)
        addSubview(searchButton)

        backButton.setTitle(returnTitle, for: .normal)
        backButton.titleLabel?.font = .systemFont(ofSize: 15)
        backButton.tintColor = .themeText
        backButton.accessibilityIdentifier = "emoji-back"
        backButton.accessibilityLabel = "문자"
        backButton.addAction(UIAction { [unowned self] _ in
            onTouch?()
            onClose?()
        }, for: .touchUpInside)
        addSubview(backButton)

        deleteButton.setImage(UIImage(systemName: "delete.left"), for: .normal)
        deleteButton.tintColor = .themeText
        deleteButton.accessibilityIdentifier = "emoji-delete"
        deleteButton.accessibilityLabel = "지우기"
        deleteButton.addAction(UIAction { [unowned self] _ in startDeleting() }, for: .touchDown)
        deleteButton.addAction(UIAction { [unowned self] _ in stopDeleting() },
                               for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        addSubview(deleteButton)
        makeTabs()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func makeTabs() {
        tabs.forEach { $0.removeFromSuperview() }
        tabs = groups.enumerated().map { index, group in
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: group.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15)),
                            for: .normal)
            button.accessibilityLabel = group.title
            button.accessibilityIdentifier = "emoji-tab-\(index)"
            button.addAction(UIAction { [unowned self] _ in scroll(to: index) }, for: .touchUpInside)
            addSubview(button)
            return button
        }
        select(tab: 0)
    }

    private func select(tab index: Int) {
        for (other, button) in tabs.enumerated() {
            button.tintColor = other == index ? .themeAccent : .themeSecondaryText
            button.accessibilityTraits = other == index ? [.button, .selected] : .button
        }
    }

    private func scroll(to section: Int) {
        collection.layoutIfNeeded()
        guard let header = collection.collectionViewLayout.layoutAttributesForSupplementaryView(
            ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section)) else { return }
        let bottom = max(0, collection.contentSize.height - collection.bounds.height)
        collection.setContentOffset(CGPoint(x: 0, y: min(header.frame.minY, bottom)), animated: false)
        select(tab: section)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = bounds.height - Self.barHeight
        let resized = collection.frame.width != bounds.width
        searchButton.frame = CGRect(x: 8, y: 7, width: bounds.width - 16, height: 34)
        collection.frame = CGRect(x: 0, y: 46, width: bounds.width, height: max(0, top - 46))
        if resized { collection.collectionViewLayout.invalidateLayout() }
        backButton.frame = CGRect(x: 0, y: top, width: 52, height: Self.barHeight)
        deleteButton.frame = CGRect(x: bounds.width - 52, y: top, width: 52, height: Self.barHeight)
        let width = (bounds.width - 104) / CGFloat(tabs.count)
        for (index, button) in tabs.enumerated() {
            button.frame = CGRect(x: 52 + CGFloat(index) * width, y: top, width: width, height: Self.barHeight)
        }
    }

    // MARK: - 지우기

    private func startDeleting() {
        onTouch?()
        onDelete?()
        deleteTimer?.invalidate()
        var count = 0
        // 자판의 지우기처럼 0.5초 뒤부터 반복한다.
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                count += 1
                if count >= 5 { self?.onDelete?() }
            }
        }
    }

    private func stopDeleting() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { stopDeleting() }
    }

    // MARK: - 목록

    func numberOfSections(in collectionView: UICollectionView) -> Int { groups.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        groups[section].emoji.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: indexPath) as! EmojiCell
        cell.show(groups[indexPath.section].emoji[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "header",
                                                                     for: indexPath) as! EmojiHeader
        header.title.text = groups[indexPath.section].title
        header.clearButton.isHidden = !(hasRecent && indexPath.section == 0)
        header.onClear = { [weak self] in self?.clearRecent() }
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        onTouch?()
        onEmoji?(groups[indexPath.section].emoji[indexPath.item])
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        CGSize(width: ((collectionView.bounds.width - 12) / CGFloat(Self.columns(width: collectionView.bounds.width))).rounded(.down), height: 44)
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: 28)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.isTracking || scrollView.isDecelerating,
              let first = collection.indexPathsForVisibleItems.min() else { return }
        select(tab: first.section)
    }

    private func clearRecent() {
        guard hasRecent else { return }
        onClearRecent?()
        hasRecent = false
        groups.removeFirst()
        collection.reloadData()
        makeTabs()
        setNeedsLayout()
    }
}

final class EmojiCell: UICollectionViewCell {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 30)
        label.textAlignment = .center
        label.isAccessibilityElement = false
        contentView.addSubview(label)
        let pressed = UIView()
        pressed.backgroundColor = .pressedKey
        pressed.layer.cornerRadius = 8
        selectedBackgroundView = pressed
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ emoji: String) {
        label.text = emoji
        accessibilityLabel = emoji
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds
    }
}

private final class EmojiHeader: UICollectionReusableView {
    let title = UILabel()
    let clearButton = UIButton(type: .system)
    var onClear: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.textColor = .themeSecondaryText
        title.accessibilityTraits = .header
        addSubview(title)
        clearButton.setTitle("기록 지우기", for: .normal)
        clearButton.titleLabel?.font = .systemFont(ofSize: 12)
        clearButton.tintColor = .themeSecondaryText
        clearButton.accessibilityIdentifier = "emoji-clear-recent"
        clearButton.addAction(UIAction { [unowned self] _ in onClear?() }, for: .touchUpInside)
        addSubview(clearButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        title.frame = CGRect(x: 12, y: 0, width: 200, height: bounds.height)
        clearButton.frame = CGRect(x: bounds.width - 92, y: 0, width: 84, height: bounds.height)
    }
}
