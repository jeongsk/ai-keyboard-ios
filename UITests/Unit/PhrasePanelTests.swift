import KeyboardCore
import UIKit
import XCTest

/// 문구 판과 메뉴의 문구 항목.
@MainActor
final class PhrasePanelTests: XCTestCase {
    private let phrases = [Phrase(title: "주소", text: "가짜시 시험구 1\n2층"), Phrase(text: "\n안녕하세요\n반갑습니다")]

    private func find(_ id: String, in root: UIView) -> UIView? {
        if root.accessibilityIdentifier == id { return root }
        for child in root.subviews { if let hit = find(id, in: child) { return hit } }
        return nil
    }

    private func show(_ panel: PhrasePanel, size: UIContentSizeCategory = .large, width: CGFloat = 375) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: width < KeyboardView.splitWidth ? KeyboardView.height : KeyboardView.splitHeight)
        window.traitOverrides.preferredContentSizeCategory = size
        panel.frame = window.bounds
        window.addSubview(panel)
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    private func cell(_ row: Int, _ panel: PhrasePanel) throws -> UITableViewCell {
        let table = try XCTUnwrap(find("phrase-list", in: panel) as? UITableView)
        return try XCTUnwrap(table.cellForRow(at: IndexPath(row: row, section: 0)))
    }

    func testMenuHasThreeItemsAndFitsNarrowPhone() throws {
        XCTAssertEqual(KeyboardMenuItem.allCases, [.emoji, .phrases, .settings])
        for x in [CGFloat(60), 320] {
            let menu = LanguageMenu(above: CGRect(x: x, y: 214, width: 40, height: 43), in: 375)
            XCTAssertGreaterThanOrEqual(menu.frame.minX, 0)
            XCTAssertLessThanOrEqual(menu.frame.maxX, 375)
            XCTAssertNotNil(find("menu-phrases", in: menu))
        }
    }

    func testRowsShowTitleAndFirstLine() throws {
        let panel = PhrasePanel(content: .phrases(phrases), returnTitle: "한글")
        let window = try show(panel)
        defer { window.isHidden = true }
        let first = try cell(0, panel)
        XCTAssertEqual(first.accessibilityIdentifier, "phrase-0")
        XCTAssertEqual(first.accessibilityLabel, "주소, 가짜시 시험구 1")
        XCTAssertEqual(first.accessibilityTraits, .button)
        XCTAssertEqual(try cell(1, panel).accessibilityLabel, "안녕하세요")
        XCTAssertNotNil(find("phrase-back", in: panel))
        XCTAssertNil(find("phrase-empty", in: panel))
    }

    func testEmptyAndUnreadableDiffer() throws {
        let empty = PhrasePanel(content: .phrases([]), returnTitle: "한글")
        let unreadable = PhrasePanel(content: .unreadable, returnTitle: "한글")
        let a = try XCTUnwrap(find("phrase-empty", in: empty) as? UILabel)
        let b = try XCTUnwrap(find("phrase-unreadable", in: unreadable) as? UILabel)
        XCTAssertNotEqual(a.text, b.text)
        XCTAssertNil(find("phrase-list", in: unreadable))
        XCTAssertNotNil(find("phrase-back", in: unreadable))
    }

    func testDoubleTapPicksOnce() throws {
        let panel = PhrasePanel(content: .phrases(phrases), returnTitle: "한글")
        var picked: [String] = []
        panel.onPick = { picked.append($0) }
        let table = try XCTUnwrap(find("phrase-list", in: panel) as? UITableView)
        panel.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        panel.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        panel.tableView(table, didSelectRowAt: IndexPath(row: 1, section: 0))
        XCTAssertEqual(picked, [phrases[0].text])
    }

    func testFillsDateWhenPicked() throws {
        let panel = PhrasePanel(content: .phrases([Phrase(title: "{오늘}", text: "{오늘} {지금}")]), returnTitle: "한글")
        let calendar = Calendar(identifier: .gregorian)
        panel.now = { calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 23, minute: 59))! }
        let window = try show(panel)
        defer { window.isHidden = true }
        XCTAssertEqual(try cell(0, panel).accessibilityLabel, "{오늘}, 12월 26일 오후 11:59")
        var picked: [String] = []
        panel.onPick = { picked.append($0) }
        // 판을 열어 둔 사이 날이 바뀌면 누른 때를 쓴다.
        panel.now = { calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 0, minute: 1))! }
        panel.tableView(try XCTUnwrap(find("phrase-list", in: panel) as? UITableView), didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(picked, ["12월 27일 오전 12:01"])
    }

    /// 가로 화면은 낮아서 제목과 내용을 한 줄에 둔다. 커서 자리는 목록에 보이지 않는다.
    func testRowsAreShorterInLandscape() throws {
        let panel = PhrasePanel(content: .phrases([Phrase(text: "첫 줄"), Phrase(title: "인사", text: "안녕하세요, {커서}님")]), returnTitle: "한글")
        let window = try show(panel, width: 724)
        defer { window.isHidden = true }
        // 첫 줄에는 노치 여백이 더해질 수 있어 둘째 줄을 잰다.
        let wide = try cell(1, panel).frame.height
        XCTAssertEqual(try cell(1, panel).accessibilityLabel, "인사, 안녕하세요, 님")
        // 세로로 돌리면 두 줄로 돌아온다.
        window.frame.size.width = 375
        panel.frame = window.bounds
        panel.layoutIfNeeded()
        XCTAssertGreaterThan(try cell(1, panel).frame.height, wide + 10)
    }

    func testRowsGrowWithLargeText() throws {
        func height(_ size: UIContentSizeCategory) throws -> CGFloat {
            let panel = PhrasePanel(content: .phrases(phrases), returnTitle: "한글")
            let window = try show(panel, size: size)
            defer { window.isHidden = true }
            return try cell(0, panel).frame.height
        }
        XCTAssertGreaterThan(try height(.accessibilityExtraLarge), try height(.large) * 1.3)
    }
}
