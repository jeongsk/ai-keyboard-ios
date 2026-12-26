import UIKit

/// 이모지를 찾는 동안 추천 줄 자리에 뜨는 줄. 왼쪽에 친 검색어, 오른쪽에 옆으로 미는 결과를 보인다.
/// 자판은 그대로 쓰고, 친 글자는 글 칸이 아니라 검색어로 들어간다.
final class EmojiSearchBar: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    var onEmoji: ((String) -> Void)?
    var onTouch: (() -> Void)?
    var onClose: (() -> Void)?
    /// 결과와 ‘없어요’ 안내가 서로 바뀌었다. 접근성 목록을 다시 만들어야 한다.
    var onSwitch: (() -> Void)?

    private let closeButton = UIButton(type: .system)
    private let queryLabel = UILabel()
    private let emptyLabel = UILabel()
    private let collection: UICollectionView
    private(set) var emoji: [String] = []

    init() {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 44, height: 44)
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)

        closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)),
                             for: .normal)
        closeButton.tintColor = .barText
        closeButton.accessibilityIdentifier = "emoji-search-close"
        closeButton.accessibilityLabel = "검색 닫기"
        closeButton.addAction(UIAction { [unowned self] _ in
            onTouch?()
            onClose?()
        }, for: .touchUpInside)
        addSubview(closeButton)

        queryLabel.font = .systemFont(ofSize: 17)
        queryLabel.lineBreakMode = .byTruncatingHead
        queryLabel.adjustsFontSizeToFitWidth = true
        queryLabel.minimumScaleFactor = 0.8
        queryLabel.accessibilityIdentifier = "emoji-query"
        addSubview(queryLabel)

        emptyLabel.text = "찾은 이모지가 없어요"
        emptyLabel.font = .systemFont(ofSize: 15)
        emptyLabel.textColor = .barText
        emptyLabel.adjustsFontSizeToFitWidth = true
        emptyLabel.accessibilityIdentifier = "emoji-no-result"
        addSubview(emptyLabel)

        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.contentInsetAdjustmentBehavior = .never
        // 줄이 낮아 가장자리 흐림이 이모지를 덮는다.
        for edge in [collection.topEdgeEffect, collection.bottomEdgeEffect, collection.leftEdgeEffect, collection.rightEdgeEffect] {
            edge.isHidden = true
        }
        collection.dataSource = self
        collection.delegate = self
        collection.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
        collection.accessibilityIdentifier = "emoji-results"
        addSubview(collection)
        show(query: "", emoji: [])
    }

    required init?(coder: NSCoder) { fatalError() }

    var accessibilityItems: [Any] { [closeButton, queryLabel] + (emptyLabel.isHidden ? [collection] : [emptyLabel]) }

    /// 검색어가 비었으면 `emoji`는 최근 쓴 것이다.
    func show(query: String, emoji: [String], ready: Bool = true) {
        queryLabel.text = query.isEmpty ? "이모지 검색" : query
        queryLabel.textColor = query.isEmpty ? .barText : .aiText
        let hadResults = emptyLabel.isHidden
        emptyLabel.isHidden = query.isEmpty || !emoji.isEmpty || !ready
        collection.isHidden = !emptyLabel.isHidden
        if hadResults != emptyLabel.isHidden { onSwitch?() }
        guard emoji != self.emoji else { return }
        self.emoji = emoji
        collection.reloadData()
        collection.setContentOffset(.zero, animated: false)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        closeButton.frame = CGRect(x: 0, y: 0, width: 40, height: bounds.height)
        queryLabel.frame = CGRect(x: 42, y: 0, width: 92, height: bounds.height)
        let results = CGRect(x: 140, y: (bounds.height - 44) / 2, width: max(0, bounds.width - 140), height: 44)
        collection.frame = results
        emptyLabel.frame = results.insetBy(dx: 6, dy: 0)
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { emoji.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: indexPath) as! EmojiCell
        cell.show(emoji[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        onTouch?()
        onEmoji?(emoji[indexPath.item])
    }
}
