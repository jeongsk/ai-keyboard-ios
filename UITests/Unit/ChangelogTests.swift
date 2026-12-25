import XCTest

final class ChangelogTests: XCTestCase {
    private let published = Changelog.parse("# 달라진 점\n\n- 머리말\n\n## 1.10.0\n\n- 하나\n- 둘\n\n## 1.9.0\n\n설명\n\n- 셋\n")

    func testParsesVersionsAndNotes() {
        XCTAssertEqual(published, [Release(version: "1.10.0", notes: ["하나", "둘"]), Release(version: "1.9.0", notes: ["셋"])])
    }

    func testComparesVersionsAsNumbers() {
        XCTAssertEqual(UpdateCheck(installed: "1.10.0", published: published), .current)
        XCTAssertEqual(UpdateCheck(installed: "1.9.0", published: published), .available([published[0]]))
        XCTAssertEqual(UpdateCheck(installed: "1.11.0", published: published), .ahead("1.10.0"))
        XCTAssertEqual(UpdateCheck(installed: "1.9.0", published: []), .failed)
    }
}
