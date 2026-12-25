import XCTest

/// 다음 단어 예측: 이어서 고르기, 이전 문장, 이어 쓴 조합 학습과 지우기. 시뮬레이터에 AI 키보드만 켠 상태에서 돌린다.
@MainActor
final class NextWordUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }
    private var value: String {
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    override func setUp() async throws {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        app.launchArguments = []
    }

    override func tearDown() async throws {
        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    private func focus() {
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2)
    }

    private func english() {
        if app.keys["q"].label == "ㅂ" || app.keys["q"].label == "ㅃ" { app.keys["language"].tap() }
        if app.keys["q"].label == "Q" { app.keys["shift"].tap() }
    }

    private func type(_ keys: String) {
        for key in keys { app.keys[key == " " ? "space" : String(key)].tap() }
    }

    private var candidates: [String] {
        (0..<3).compactMap { app.buttons["candidate-\($0)"].exists ? app.buttons["candidate-\($0)"].label : nil }
    }

    private func openDictionary() {
        let link = app.buttons["userDictionary"].firstMatch
        for _ in 0..<6 {
            let bottom = app.keys["q"].exists ? app.keys["q"].frame.minY - 60 : app.frame.maxY - 60
            if link.exists, link.frame.maxY < bottom { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)))
        }
        link.tap()
        XCTAssertTrue(app.textFields["newWord"].waitForExistence(timeout: 5))
    }

    /// 빈 영어 칸에서 후보만 눌러 세 단어를 잇는다.
    func testPicksWordsOneAfterAnother() {
        focus()
        if app.keys["q"].label == "ㅂ" { app.keys["language"].tap() }
        var expected = ""
        for step in 1...3 {
            XCTAssertTrue(app.buttons["candidate-0"].waitForExistence(timeout: 3), "\(step)번째 추천 없음")
            expected += app.buttons["candidate-0"].label + " "
            app.buttons["candidate-0"].tap()
            XCTAssertEqual(value, expected)
            sleep(1)
        }
    }

    /// 앞 문장에 나온 말이 다음 문장의 추천에 나온다.
    func testEarlierSentenceIsUsed() {
        focus()
        english()
        type("wqzk kvwq")
        app.keys["numbers"].tap()
        app.keys["."].tap()
        app.keys["space"].tap()
        if app.keys["letters"].exists { app.keys["letters"].tap() }
        english()
        type("wqzk ")
        sleep(1)
        XCTAssertTrue(candidates.contains("kvwq"), "\(candidates)")
    }

    /// 한 번으로는 달라지지 않고, 두 번 이어 쓰면 새 글에서 추천한다. 단어를 지우면 조합도 사라진다.
    func testRepeatedPairIsLearnedAndDeleted() {
        // 앞 문장의 영향이 없도록 매번 글을 비운다.
        func offered() -> Bool {
            type("wqzk ")
            sleep(1)
            let found = candidates.contains("kvwq")
            app.buttons["clearSample"].tap()
            return found
        }
        focus()
        english()
        type("wqzk kvwq ")
        app.buttons["clearSample"].tap()
        english()
        XCTAssertFalse(offered(), "한 번 쓴 조합은 쓰지 않는다")
        english()
        type("wqzk kvwq ")
        app.buttons["clearSample"].tap()
        english()
        XCTAssertTrue(offered(), "두 번 쓴 조합은 추천한다")

        sleep(1)
        openDictionary()
        let pairs = app.descendants(matching: .any)["learnedPairs"].firstMatch
        XCTAssertTrue(pairs.waitForExistence(timeout: 3), "이어 쓴 단어 조합 수")
        // 줄을 왼쪽으로 밀어 지운다.
        let y = app.staticTexts["kvwq"].firstMatch.frame.midY
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: app.frame.width * 0.8, dy: y))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: app.frame.width * 0.45, dy: y)))
        let delete = app.buttons.matching(NSPredicate(format: "label IN {'삭제', 'Delete'}")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3), "삭제 버튼")
        delete.tap()
        XCTAssertTrue(app.staticTexts["kvwq"].waitForNonExistence(timeout: 3))
        XCTAssertFalse(pairs.exists, "단어를 지우면 조합도 지운다")
        app.terminate()
        app.launch()
        focus()
        english()
        XCTAssertFalse(offered())
    }

    /// 한국어는 한 번 이어 쓴 말도 새 글에서 추천한다.
    func testKoreanPairIsOfferedAfterOneUse() {
        focus()
        if app.keys["q"].label != "ㅂ" { app.keys["language"].tap() }
        type("zyzyfkd ")  // 쿄쿄랑
        sleep(1)
        XCTAssertFalse(candidates.contains("쿠쿠를"), "\(candidates)")
        type("znznfmf ")  // 쿠쿠를
        XCTAssertEqual(value, "쿄쿄랑 쿠쿠를 ")
        app.buttons["clearSample"].tap()
        if app.keys["q"].label != "ㅂ" { app.keys["language"].tap() }
        type("zyzyfkd ")
        sleep(1)
        XCTAssertTrue(candidates.contains("쿠쿠를"), "\(candidates)")
    }
}
