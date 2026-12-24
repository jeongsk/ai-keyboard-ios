import UIKit

extension KeyboardView {
    /// 색은 trait으로 전해 이미 만든 뷰도 다시 칠해진다.
    var theme: KeyboardTheme {
        get { traitCollection.keyboardTheme }
        set {
            traitOverrides[KeyboardThemeTrait.self] = newValue
            overrideUserInterfaceStyle = newValue.interfaceStyle
        }
    }
}

/// 테마의 자판 배경. 순정에서는 숨겨 시스템 배경을 그대로 둔다.
/// 키보드 확장은 자기 영역만 칠할 수 있다. 마이크가 있는 아랫줄은 시스템이 그린다.
final class ThemeBackground: UIView {
    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .themeBackground
        // 시스템 배경의 위쪽 둥근 모서리에 맞춘다. 화면에서 잰 값이다.
        layer.cornerRadius = 27
        layer.cornerCurve = .continuous
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        // 키는 나중에 맨 아래로 끼워 넣으므로 그보다 뒤에 둔다.
        layer.zPosition = -1
        isHidden = true
        registerForTraitChanges([KeyboardThemeTrait.self]) { (view: ThemeBackground, _) in
            view.isHidden = view.traitCollection.keyboardTheme == .standard
        }
    }

    required init?(coder: NSCoder) { fatalError() }
}

extension UISegmentedControl {
    /// 순정에서는 시스템 모양을 건드리지 않는다.
    func applyKeyboardTheme() {
        guard traitCollection.keyboardTheme != .standard else { return }
        backgroundColor = .themeBackground
        selectedSegmentTintColor = .themeAccent
        setTitleTextAttributes([.foregroundColor: UIColor.themeText.resolvedColor(with: traitCollection)], for: .normal)
        setTitleTextAttributes([.foregroundColor: UIColor.themeAccentText.resolvedColor(with: traitCollection)], for: .selected)
    }
}
