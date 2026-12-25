import UIKit

/// 한/영 키를 길게 누르면 뜨는 메뉴의 항목.
enum KeyboardMenuItem: CaseIterable {
    case emoji, phrases, settings

    var title: String {
        switch self {
        case .emoji: "이모지"
        case .phrases: "문구"
        case .settings: "설정"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .emoji: "face.smiling"
        case .phrases: "text.quote"
        case .settings: "gearshape"
        }
    }

    fileprivate var identifier: String {
        switch self {
        case .emoji: "menu-emoji"
        case .phrases: "menu-phrases"
        case .settings: "menu-settings"
        }
    }
}

/// 한/영 키 위에 뜨는 메뉴. 터치는 KeyboardView가 처리하고 여기서는 그리기만 한다.
final class LanguageMenu: UIView {
    var onSelect: ((KeyboardMenuItem) -> Void)?
    private(set) var highlighted: KeyboardMenuItem?

    private final class ItemView: UIView {
        let item: KeyboardMenuItem
        var activate: (() -> Void)?

        init(_ item: KeyboardMenuItem) {
            self.item = item
            super.init(frame: CGRect(origin: .zero, size: LanguageMenu.itemSize))
            layer.cornerRadius = 10
            layer.cornerCurve = .continuous
            let icon = UIImageView(image: UIImage(systemName: item.symbol))
            icon.tintColor = .themeText
            icon.contentMode = .scaleAspectFit
            icon.frame = CGRect(x: 10, y: 13, width: 22, height: 22)
            addSubview(icon)
            let label = UILabel(frame: CGRect(x: 38, y: 0, width: bounds.width - 42, height: bounds.height))
            label.text = item.title
            label.font = .systemFont(ofSize: 16)
            label.textColor = .themeText
            addSubview(label)
            isAccessibilityElement = true
            accessibilityLabel = item.title
            accessibilityIdentifier = item.identifier
            accessibilityTraits = .button
        }

        required init?(coder: NSCoder) { fatalError() }

        override func accessibilityActivate() -> Bool {
            activate?()
            return true
        }
    }

    private static let itemSize = CGSize(width: 92, height: 48)
    private static let inset: CGFloat = 4
    private var items: [ItemView] = []

    /// `key` 위에, `width` 안에 들어가게 놓는다.
    init(above key: CGRect, in width: CGFloat) {
        let size = CGSize(width: Self.itemSize.width * CGFloat(KeyboardMenuItem.allCases.count) + Self.inset * 2,
                          height: Self.itemSize.height + Self.inset * 2)
        let x = min(max(key.midX - size.width / 2, 4), width - size.width - 4)
        super.init(frame: CGRect(origin: CGPoint(x: x, y: key.minY - size.height - 6), size: size))
        isUserInteractionEnabled = false
        backgroundColor = .popup
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 2)
        for (index, item) in KeyboardMenuItem.allCases.enumerated() {
            let view = ItemView(item)
            view.frame.origin = CGPoint(x: Self.inset + CGFloat(index) * Self.itemSize.width, y: Self.inset)
            view.activate = { [weak self] in self?.onSelect?(item) }
            addSubview(view)
            items.append(view)
        }
        accessibilityViewIsModal = true
    }

    required init?(coder: NSCoder) { fatalError() }

    var accessibilityItems: [Any] { items }

    /// 부모 좌표의 점에 있는 항목을 강조한다. 새 항목으로 바뀌었으면 true.
    @discardableResult
    func highlight(at point: CGPoint) -> Bool {
        let local = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
        let found = items.first { $0.frame.insetBy(dx: 0, dy: -Self.inset).contains(local) }?.item
        guard found != highlighted else { return false }
        highlighted = found
        for view in items { view.backgroundColor = view.item == found ? .menuHighlight : .clear }
        return found != nil
    }
}
