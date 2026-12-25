import KeyboardCore
import UIKit
import XCTest

/// 담아 둔 글 판.
@MainActor
final class ClipPanelTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: directory) }

    private func find(_ id: String, in root: UIView) -> UIView? {
        if root.accessibilityIdentifier == id { return root }
        for child in root.subviews { if let hit = find(id, in: child) { return hit } }
        return nil
    }

    private func panel(_ content: ClipPanel.Content) -> ClipPanel {
        let panel = ClipPanel(content: content, returnTitle: "한글", remaining: { _ in 60 * 42 })
        panel.frame = CGRect(x: 0, y: 0, width: 375, height: KeyboardView.height)
        panel.layoutIfNeeded()
        return panel
    }

    func testRowShowsFirstLineAndTimeLeft() throws {
        let panel = panel(.clips(try ClipStore(directory: directory).add("\n첫 줄\n둘째 줄")))
        let table = try XCTUnwrap(find("clip-list", in: panel) as? UITableView)
        let cell = panel.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(cell.accessibilityLabel, "첫 줄, 42분 남음")
        XCTAssertEqual(find("clip-clear", in: panel)?.isHidden, false)
    }

    func testPasteButtonIsHiddenWhenItCannotBeUsed() {
        for (content, id) in [(ClipPanel.Content.blocked, "clip-blocked"), (.needsFullAccess, "clip-needs-access")] {
            let panel = panel(content)
            XCTAssertNotNil(find(id, in: panel))
            XCTAssertEqual(find("clip-paste", in: panel)?.isHidden, true)
            XCTAssertEqual(find("clip-list", in: panel)?.isHidden, true)
            XCTAssertFalse(panel.canPaste([NSItemProvider(object: "글" as NSString)]))
        }
        XCTAssertEqual(find("clip-paste", in: panel(.clips([])))?.isHidden, false)
    }

    func testPastedTextIsHandedOverOnlyWhileShown() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let panel = panel(.clips([]))
        window.addSubview(panel)
        window.isHidden = false
        defer { window.isHidden = true }
        let received = expectation(description: "받음")
        panel.onPaste = { XCTAssertEqual($0, "복사한 글"); received.fulfill() }
        panel.paste(itemProviders: [NSItemProvider(object: "복사한 글" as NSString)])
        await fulfillment(of: [received], timeout: 5)

        let ignored = expectation(description: "닫힌 뒤")
        ignored.isInverted = true
        panel.onPaste = { _ in ignored.fulfill() }
        panel.paste(itemProviders: [NSItemProvider(object: "늦은 글" as NSString)])
        panel.removeFromSuperview()
        await fulfillment(of: [ignored], timeout: 1)
    }
}
