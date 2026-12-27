import UIKit
import XCTest

/// 한/영 키 길게 누르기 메뉴와 자판을 덮는 화면(빠른 설정, 이모지).
@MainActor
final class LanguageMenuTests: XCTestCase {
    private var view: KeyboardView!
    private var actions: [KeyAction] = []
    private var chosen: [KeyboardMenuItem] = []
    private final class Finger {}

    override func setUp() async throws {
        view = KeyboardView()
        view.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        view.layoutIfNeeded()
        actions = []
        chosen = []
        view.onAction = { [unowned self] in actions.append($0) }
        view.onMenu = { [unowned self] in chosen.append($0) }
    }

    private func find(_ id: String, in root: UIView? = nil) -> UIView? {
        let root = root ?? view!
        if root.accessibilityIdentifier == id { return root }
        for child in root.subviews { if let hit = find(id, in: child) { return hit } }
        return nil
    }

    private func center(_ id: String) -> CGPoint {
        let target = find(id)!
        return target.convert(CGPoint(x: target.bounds.midX, y: target.bounds.midY), to: view)
    }

    private func down(_ finger: Finger, _ id: String) { view.touchDown(ObjectIdentifier(finger), at: center(id)) }
    private func move(_ finger: Finger, _ point: CGPoint) { view.touchMove(ObjectIdentifier(finger), to: point) }
    private func up(_ finger: Finger, cancelled: Bool = false) {
        view.touchUp(ObjectIdentifier(finger), cancelled: cancelled)
    }
    private func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
    private var menuIsOpen: Bool { find("menu-settings") != nil }

    private func openMenu() -> Finger {
        let finger = Finger()
        down(finger, "language")
        wait(0.5)
        XCTAssertTrue(menuIsOpen)
        return finger
    }

    func testShortPressSwitchesLanguage() {
        let finger = Finger()
        down(finger, "language")
        up(finger)
        wait(0.5)
        XCTAssertEqual(actions, [.language])
        XCTAssertFalse(menuIsOpen)
    }

    func testHoldAndSlideSelects() {
        let finger = openMenu()
        move(finger, center("menu-settings"))
        up(finger)
        XCTAssertEqual(chosen, [.settings])
        XCTAssertEqual(actions, [])
        XCTAssertFalse(menuIsOpen)
    }

    func testReleaseOnKeyKeepsMenuThenTapSelects() {
        up(openMenu())
        XCTAssertTrue(menuIsOpen)
        XCTAssertEqual(actions, [])
        let tap = Finger()
        down(tap, "menu-emoji")
        up(tap)
        XCTAssertEqual(chosen, [.emoji])
        XCTAssertFalse(menuIsOpen)
    }

    func testTapOutsideOnlyCloses() {
        up(openMenu())
        let tap = Finger()
        down(tap, "p")
        up(tap)
        XCTAssertFalse(menuIsOpen)
        XCTAssertEqual(actions, [])
        XCTAssertEqual(chosen, [])
        // 다음 키부터는 그대로 입력된다.
        down(tap, "p")
        up(tap)
        XCTAssertEqual(actions, [.letter("p")])
    }

    func testReleaseElsewhereAndCancelClose() {
        var finger = openMenu()
        move(finger, CGPoint(x: 380, y: 60))
        up(finger)
        XCTAssertFalse(menuIsOpen)
        finger = openMenu()
        move(finger, center("menu-emoji"))
        up(finger, cancelled: true)
        XCTAssertFalse(menuIsOpen)
        XCTAssertEqual(chosen, [])
        XCTAssertEqual(actions, [])
    }

    func testSecondFingerBeforeMenuStillTypes() {
        let first = Finger(), second = Finger()
        down(first, "language")
        down(second, "a")
        wait(0.5)
        XCTAssertFalse(menuIsOpen)
        up(first)
        up(second)
        XCTAssertEqual(actions, [.language, .letter("a")])
    }

    func testSlideAwayBeforeMenuDoesNotOpen() {
        let finger = Finger()
        down(finger, "language")
        move(finger, center("numbers"))
        wait(0.5)
        XCTAssertFalse(menuIsOpen)
        up(finger)
        XCTAssertEqual(actions, [.numbers])
    }

    func testMenuSurvivesRebuildAndBlocksBar() {
        up(openMenu())
        view.state.shifted.toggle()
        XCTAssertTrue(menuIsOpen)
        view.ai = .button
        XCTAssertTrue(view.hitTest(CGPoint(x: 20, y: 20), with: nil) === view)
    }

    func testCoverHidesKeysAndBar() {
        view.showBar([BarItem(text: "안녕")])
        let cover = UIView()
        view.cover = cover
        view.showBar([BarItem(text: "안녕")])
        view.ai = .button
        view.layoutIfNeeded()
        XCTAssertTrue(find("candidate-0")!.superview!.isHidden)
        XCTAssertTrue(find("space")!.isHidden)
        view.touchDown(ObjectIdentifier(cover), at: CGPoint(x: 200, y: 230))
        view.touchUp(ObjectIdentifier(cover))
        XCTAssertEqual(actions, [])
        view.cover = nil
        XCTAssertFalse(find("space")!.isHidden)
        XCTAssertFalse(find("candidate-0")!.superview!.isHidden)
    }

    // MARK: - 빠른 설정

    private func show(_ panel: UIView) {
        view.cover = panel
        view.layoutIfNeeded()
        panel.layoutIfNeeded()
    }

    func testQuickSettingsToggleReportsChange() {
        let panel = QuickSettingsPanel(settings: QuickSettings(), fullAccess: true)
        var changes: [QuickSettings] = []
        panel.onChange = { changes.append($0) }
        show(panel)
        (find("quick-haptics", in: panel) as! UIButton).sendActions(for: .touchUpInside)
        XCTAssertEqual(changes.last?.haptics, false)
        let strength = find("quick-hapticStrength", in: panel) as! UISegmentedControl
        XCTAssertFalse(strength.isEnabled)
        (find("quick-haptics", in: panel) as! UIButton).sendActions(for: .touchUpInside)
        XCTAssertTrue(strength.isEnabled)
        strength.selectedSegmentIndex = 2
        strength.sendActions(for: .valueChanged)
        XCTAssertEqual(changes.last?.hapticStrength, 2)
        XCTAssertEqual(changes.count, 3)
    }

    func testQuickSettingsWithoutFullAccessIsReadOnly() {
        let panel = QuickSettingsPanel(settings: QuickSettings(), fullAccess: false)
        show(panel)
        XCTAssertFalse((find("quick-autoConvert", in: panel) as! UIButton).isEnabled)
        XCTAssertFalse((find("quick-hapticStrength", in: panel) as! UISegmentedControl).isEnabled)
        XCTAssertFalse(find("quick-notice", in: panel)!.isHidden)
    }

    // MARK: - 이모지

    func testEmojiPanelShowsMorePerRowInLandscape() {
        for width: CGFloat in [375, 402, 440] { XCTAssertEqual(EmojiPanel.columns(width: width), 8) }
        for width: CGFloat in [568, 667, 724, 932] {
            let columns = EmojiPanel.columns(width: width)
            XCTAssertGreaterThan(columns, 8)
            XCTAssertGreaterThanOrEqual((width - 12) / CGFloat(columns), 48)
        }
    }

    func testEmojiPanelInsertsDeletesAndClearsRecent() {
        let panel = EmojiPanel(groups: [("표정", "face.smiling", ["😀", "👍"]), ("깃발", "flag", ["🇰🇷"])],
                               recent: ["❤️"], returnTitle: "한글")
        var typed: [String] = [], deletes = 0, cleared = 0
        panel.onEmoji = { typed.append($0) }
        panel.onDelete = { deletes += 1 }
        panel.onClearRecent = { cleared += 1 }
        show(panel)
        let list = find("emoji-list", in: panel) as! UICollectionView
        XCTAssertEqual(list.numberOfSections, 3)
        panel.collectionView(list, didSelectItemAt: IndexPath(item: 1, section: 1))
        XCTAssertEqual(typed, ["👍"])
        let delete = find("emoji-delete", in: panel) as! UIButton
        delete.sendActions(for: .touchDown)
        delete.sendActions(for: .touchUpInside)
        wait(0.7)
        XCTAssertEqual(deletes, 1)
        (find("emoji-clear-recent", in: panel) as! UIButton).sendActions(for: .touchUpInside)
        XCTAssertEqual(cleared, 1)
        XCTAssertEqual(list.numberOfSections, 2)
    }
}
