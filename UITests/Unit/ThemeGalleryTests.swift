import UIKit
import XCTest

/// 화면 시험으로 찍기 어려운 상태(글자 확대, 눌린 키, 켜진 빠른 설정, AI 진행·실패, 강조한 메뉴)를 그려
/// build/gallery/ 에 저장한다. 고치기 전 그림과 픽셀로 비교하는 데 쓴다.
@MainActor
final class ThemeGalleryTests: XCTestCase {
    func testGallery() throws {
        for theme in KeyboardTheme.allCases {
            for dark in [false, true] { try draw(theme, dark) }
        }
    }

    private func draw(_ theme: KeyboardTheme, _ dark: Bool) throws {
        try draw("popup", theme, dark) { $0.touchDown(ObjectIdentifier(self), at: CGPoint(x: 200, y: 125)) }
        try draw("pressed", theme, dark) { $0.touchDown(ObjectIdentifier(self), at: CGPoint(x: 380, y: 230)) }
        try draw("quick-on", theme, dark) {
            var settings = QuickSettings()
            settings.autoCorrect = false
            $0.cover = QuickSettingsPanel(settings: settings, fullAccess: true)
        }
        try draw("ai-loading", theme, dark) { $0.ai = .loading(title: "다듬기") }
        try draw("ai-failed", theme, dark) { $0.ai = .failed(title: "다듬기", message: "글을 고치지 못했습니다.") }
        try draw("menu-highlight", theme, dark) {
            let menu = LanguageMenu(above: CGRect(x: 60, y: 214, width: 43, height: 43), in: 402)
            $0.addSubview(menu)
            menu.highlight(at: CGPoint(x: menu.frame.minX + 20, y: menu.frame.minY + 20))
        }
        try draw("globe", theme, dark) { $0.state.needsGlobe = true }
    }

    private func draw(_ name: String, _ theme: KeyboardTheme, _ dark: Bool, _ prepare: (KeyboardView) -> Void) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        // 실제 화면에서 잰 시스템 키보드 배경.
        window.backgroundColor = dark ? UIColor(red: 32 / 255, green: 32 / 255, blue: 32 / 255, alpha: 1)
            : UIColor(red: 224 / 255, green: 225 / 255, blue: 232 / 255, alpha: 1)
        let keyboard = KeyboardView()
        keyboard.theme = theme
        window.addSubview(keyboard)
        window.isHidden = false
        window.layoutIfNeeded()
        prepare(keyboard)
        window.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        let dir = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "build/gallery/\(theme.rawValue)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try XCTUnwrap(image.pngData()).write(to: dir.appending(path: "\(name)-\(dark ? "dark" : "light").png"))
    }
}
