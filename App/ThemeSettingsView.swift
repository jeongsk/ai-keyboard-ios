import SwiftUI

/// 미리 보기를 보고 키보드 테마를 고른다.
struct ThemeSettingsView: View {
    @AppStorage(SharedSettings.themeKey, store: SharedSettings.defaults) private var selected = KeyboardTheme.standard

    var body: some View {
        Form {
            ForEach(KeyboardTheme.Appearance.allCases, id: \.self) { appearance in
                Section {
                    ForEach(KeyboardTheme.allCases.filter { $0.appearance == appearance }) { row($0) }
                } header: {
                    Text(appearance.title)
                } footer: {
                    if appearance == KeyboardTheme.Appearance.allCases.last {
                        Text("키보드가 다음에 뜰 때 바뀝니다. 마이크가 있는 맨 아랫줄은 iOS가 그려서 테마 색이 들어가지 않습니다.")
                    }
                }
            }
        }
        .navigationTitle("키보드 테마")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ theme: KeyboardTheme) -> some View {
        Button { selected = theme } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(theme.title).foregroundStyle(Color.primary)
                    Spacer()
                    if selected == theme {
                        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                    }
                }
                HStack(spacing: 10) {
                    if theme.appearance != .dark { ThemePreview(theme: theme, dark: false) }
                    if theme.appearance != .light { ThemePreview(theme: theme, dark: true) }
                    // 한쪽뿐인 테마도 미리 보기 크기를 같게 둔다.
                    if theme.appearance != .system { Color.clear.frame(height: 0) }
                }
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(theme.title), \(theme.appearance.title)")
        .accessibilityAddTraits(selected == theme ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("theme-\(theme.rawValue)")
    }
}

/// 테마 색으로 그린 작은 자판. 키보드와 같은 색 표를 쓴다.
private struct ThemePreview: View {
    let theme: KeyboardTheme
    let dark: Bool

    private func color(_ role: KeyPath<ThemeColors, UIColor>) -> Color {
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        return Color(uiColor: theme.colors(dark: dark)[keyPath: role].resolvedColor(with: traits))
    }

    private var background: Color {
        if let own = theme.colors(dark: dark).background { return Color(uiColor: own) }
        // 시스템이 그리는 배경. 화면에서 잰 값이다.
        return dark ? Color(red: 32 / 255, green: 32 / 255, blue: 32 / 255)
            : Color(red: 224 / 255, green: 225 / 255, blue: 232 / 255)
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 0) {
                Text("안녕").foregroundStyle(color(\.barText)).frame(maxWidth: .infinity)
                Text("안녕하세요").foregroundStyle(color(\.barTextHighlighted))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(color(\.barHighlight), in: .capsule)
            }
            .font(.system(size: 10))
            .lineLimit(1)
            row(["ㅂ", "ㅈ", "ㄷ", "ㄱ", "ㅅ"])
            row(["ㅁ", "ㄴ", "ㅇ", "ㄹ", "ㅎ"])
            HStack(spacing: 4) {
                key("123", size: 9).frame(width: 28)
                key("", size: 9)
                Text("검색")
                    .font(.system(size: 9))
                    .foregroundStyle(color(\.accentText))
                    .frame(width: 34, height: 20)
                    .background(color(\.accent), in: .rect(cornerRadius: 4))
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(background, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color(uiColor: .separator), lineWidth: 0.5) }
        .dynamicTypeSize(.large)
    }

    private func row(_ titles: [String]) -> some View {
        HStack(spacing: 4) { ForEach(titles, id: \.self) { key($0, size: 12) } }
    }

    private func key(_ title: String, size: CGFloat) -> some View {
        Text(title)
            .font(.system(size: size))
            .foregroundStyle(color(\.text))
            .frame(maxWidth: .infinity, minHeight: 20, maxHeight: 20)
            .background(color(\.key), in: .rect(cornerRadius: 4))
    }
}
