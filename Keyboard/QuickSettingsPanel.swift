import UIKit

/// 키보드 안에서 바꾸는 설정. 저장은 컨트롤러가 한다.
struct QuickSettings: Equatable {
    var autoConvert = true
    var spaceSwipe = true
    var autoCorrect = true
    var suggestions = true
    var haptics = true
    /// 0 약하게, 1 보통, 2 강하게.
    var hapticStrength = 1
}

/// 자판 자리를 덮는 빠른 설정.
final class QuickSettingsPanel: UIView {
    var onChange: ((QuickSettings) -> Void)?
    var onClose: (() -> Void)?

    private(set) var settings: QuickSettings
    private let fullAccess: Bool
    private let closeButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let notice = UILabel()
    private let strengthTile = UIView()
    private let strengthLabel = UILabel()
    private let strength = UISegmentedControl(items: ["약", "중", "강"])
    private var tiles: [(path: WritableKeyPath<QuickSettings, Bool>, button: UIButton)] = []

    /// 전체 접근이 꺼져 있으면 저장할 수 없어 안내만 보여 준다.
    init(settings: QuickSettings, fullAccess: Bool) {
        self.settings = settings
        self.fullAccess = fullAccess
        super.init(frame: .zero)

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.tintColor = .themeText
        closeButton.accessibilityIdentifier = "quick-close"
        closeButton.accessibilityLabel = "닫기"
        closeButton.addAction(UIAction { [unowned self] _ in onClose?() }, for: .touchUpInside)
        addSubview(closeButton)

        titleLabel.text = "빠른 설정"
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = .themeText
        titleLabel.textAlignment = .center
        titleLabel.accessibilityTraits = .header
        addSubview(titleLabel)

        notice.text = "설정 › 일반 › 키보드 › 키보드 › AI 키보드에서 ‘전체 접근 허용’을 켜면 진동이 울리고 여기서 설정을 바꿀 수 있습니다."
        notice.font = .systemFont(ofSize: 13)
        notice.textColor = .themeText
        notice.numberOfLines = 0
        notice.isHidden = fullAccess
        notice.accessibilityIdentifier = "quick-notice"
        addSubview(notice)

        addTile("한/영 자동 변환", "quick-autoConvert", \.autoConvert)
        addTile("스페이스 밀어 전환", "quick-spaceSwipe", \.spaceSwipe)
        addTile("자동 교정", "quick-autoCorrect", \.autoCorrect)
        addTile("추천 단어", "quick-suggestions", \.suggestions)
        addTile("키 진동", "quick-haptics", \.haptics)

        strengthTile.backgroundColor = .key
        strengthTile.layer.cornerRadius = 9
        strengthTile.layer.cornerCurve = .continuous
        addSubview(strengthTile)
        strengthLabel.text = "세기"
        strengthLabel.font = .systemFont(ofSize: 14)
        strengthLabel.isAccessibilityElement = false
        strengthTile.addSubview(strengthLabel)
        strength.accessibilityIdentifier = "quick-hapticStrength"
        strength.addAction(UIAction { [unowned self] _ in
            self.settings.hapticStrength = strength.selectedSegmentIndex
            onChange?(self.settings)
        }, for: .valueChanged)
        strengthTile.addSubview(strength)
        strength.registerForTraitChanges([KeyboardThemeTrait.self, UITraitUserInterfaceStyle.self]) { (view: UISegmentedControl, _) in
            view.applyKeyboardTheme()
        }
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func addTile(_ title: String, _ identifier: String, _ path: WritableKeyPath<QuickSettings, Bool>) {
        var configuration = UIButton.Configuration.plain()
        configuration.attributedTitle = AttributedString(title, attributes: .init([.font: UIFont.systemFont(ofSize: 14)]))
        configuration.titleLineBreakMode = .byTruncatingTail
        let titleColor: UIColor = fullAccess ? .themeText : .themeHint
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            $0.merging(.init([.foregroundColor: titleColor]))
        }
        configuration.imagePadding = 8
        configuration.contentInsets = .init(top: 0, leading: 12, bottom: 0, trailing: 6)
        configuration.baseForegroundColor = .themeText
        configuration.background.backgroundColor = .key
        configuration.background.cornerRadius = 9
        let button = UIButton(configuration: configuration)
        button.contentHorizontalAlignment = .leading
        button.accessibilityIdentifier = identifier
        button.accessibilityTraits = [.button, .toggleButton]
        button.addAction(UIAction { [unowned self] _ in
            settings[keyPath: path].toggle()
            refresh()
            onChange?(settings)
        }, for: .touchUpInside)
        addSubview(button)
        tiles.append((path, button))
    }

    private func refresh() {
        for (path, button) in tiles {
            let on = settings[keyPath: path]
            // 켜짐은 색만이 아니라 모양으로도 구분한다.
            button.configuration?.image = UIImage(systemName: on ? "checkmark.circle.fill" : "circle")
            let color: UIColor = !fullAccess ? .themeHint : on ? .themeAccent : .themeSecondaryText
            button.configuration?.imageColorTransformer = UIConfigurationColorTransformer { _ in color }
            button.accessibilityValue = on ? "켬" : "끔"
            button.isEnabled = fullAccess
        }
        strength.selectedSegmentIndex = settings.hapticStrength
        strength.isEnabled = fullAccess && settings.haptics
        strengthLabel.textColor = strength.isEnabled ? .themeText : .themeHint
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let margin: CGFloat = 6.67, gap: CGFloat = 6
        closeButton.frame = CGRect(x: 0, y: 0, width: 48, height: 44)
        titleLabel.frame = CGRect(x: 48, y: 0, width: max(0, bounds.width - 96), height: 44)
        var top: CGFloat = 48
        if !fullAccess {
            let width = bounds.width - 32
            let height = ceil(notice.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
            notice.frame = CGRect(x: 16, y: top, width: width, height: height)
            top += height + 8
        }
        let width = (bounds.width - margin * 2 - gap) / 2
        let height = min(56, (bounds.height - top - 6 - gap * 2) / 3)
        for (index, view) in (tiles.map(\.button) + [strengthTile]).enumerated() {
            view.frame = CGRect(x: margin + CGFloat(index % 2) * (width + gap),
                                y: top + CGFloat(index / 2) * (height + gap), width: width, height: height)
        }
        strengthLabel.frame = CGRect(x: 12, y: 0, width: 32, height: height)
        strength.frame = CGRect(x: 48, y: (height - 32) / 2, width: width - 56, height: 32)
    }
}
