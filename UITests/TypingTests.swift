import XCTest

/// 실제 키를 눌러 글 상자의 값을 확인한다. 시뮬레이터에 AI 키보드만 켜진 상태에서 돌린다:
/// xcrun simctl spawn <기기> defaults write -g AppleKeyboards -array com.anpigon.aikeyboard.keyboard
/// 앱의 예외 단어 목록이 비어 있어야 한다(test7이 끝에 비운다). -only-testing:AIKeyboardUITests/TypingTests
@MainActor
final class TypingTests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }

    override func setUp() async throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launch()
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2) // 판별기를 배경에서 읽는 시간
    }

    private var value: String {
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    private func clear() {
        app.buttons["clearSample"].tap()
        usleep(500_000)
    }

    private func tap(_ ids: String...) {
        for id in ids { app.keys[id].tap() }
    }

    /// QWERTY 글자로 적는다. 대문자는 shift를 누른 뒤 친다. 공백은 스페이스.
    private func type(_ keys: String) {
        for key in keys {
            if key == " " { tap("space") }
            else if key.isUppercase { tap("shift", key.lowercased()) }
            else { tap(String(key)) }
        }
    }

    private func korean(_ on: Bool) {
        if (app.keys["q"].label == "ㅂ" || app.keys["q"].label == "ㅃ") != on { tap("language") }
    }

    func test1KoreanComposition() {
        korean(true)
        clear()
        type("dkssudgktpdy")
        XCTAssertEqual(value, "안녕하세요")
        clear()
        type("ekfrdl dnfdjTek")
        XCTAssertEqual(value, "닭이 울었다")
        clear()
        type("ekfr")
        for expected in ["달", "다", "ㄷ", ""] {
            tap("delete")
            XCTAssertEqual(value, expected)
        }
    }

    func test2EnglishToKoreanAndUndo() {
        korean(false)
        clear()
        // 자동 대문자를 끄고 shift를 직접 켠 D는 대문자로 판별에 가고 바뀌지 않는다.
        tap("shift")
        sleep(1)
        tap("shift")
        type("dkssud ")
        XCTAssertEqual(value, "Dkssud ")

        // 빈 칸: 자동 대문자로 보인 G는 판별에 소문자로 간다. 지우면 보였던 그대로 돌아온다.
        clear()
        XCTAssertEqual(app.keys["g"].label, "G")
        type("gksrmf ")
        XCTAssertEqual(value, "한글 ")
        XCTAssertEqual(app.buttons["candidate-0"].label, "↩ Gksrmf")
        screenshot("notice")
        tap("delete")
        XCTAssertEqual(value, "Gksrmf ")

        // shift를 눌러 자동 대문자를 끄면 "dkssud "
        clear()
        tap("shift")
        XCTAssertEqual(app.keys["d"].label, "d")
        type("dkssud ")
        XCTAssertEqual(value, "안녕 ")
        tap("delete")
        XCTAssertEqual(value, "dkssud ")
        // 되돌린 단어는 다시 바꾸지 않는다.
        type("dkssud ")
        XCTAssertEqual(value, "dkssud dkssud ")
    }

    func test3KoreanToEnglishAndNotice() {
        korean(true)
        clear()
        type("hello")
        XCTAssertEqual(value, "ㅗ디ㅣㅐ")
        tap("space")
        XCTAssertEqual(value, "hello ")
        app.buttons["candidate-0"].tap()
        XCTAssertEqual(value, "ㅗ디ㅣㅐ ")
    }

    func test4RepeatDeleteAndShift() {
        korean(false)
        clear()
        type("the quick brown fox")
        XCTAssertEqual(value, "The quick brown fox")
        app.keys["delete"].press(forDuration: 3)
        XCTAssertEqual(value, "")

        clear()
        tap("shift") // 자동 대문자 끄기
        sleep(1)
        tap("shift", "a", "b")
        XCTAssertEqual(value, "Ab")
        sleep(1)
        app.keys["shift"].doubleTap()
        XCTAssertEqual(app.keys["shift"].label, "대문자 고정")
        tap("c", "d")
        XCTAssertEqual(value, "AbCD")
        tap("shift", "e")
        XCTAssertEqual(value, "AbCDe")
    }

    func test5NumbersSymbolsAndPeriod() {
        korean(true)
        clear()
        tap("numbers", "1", "2", "symbols", "#", "symbols", "3", "space")
        XCTAssertEqual(value, "12#3 ")
        XCTAssertEqual(app.keys["q"].label, "ㅂ", "스페이스 뒤에는 글자판으로 돌아온다")
        clear()
        // 123을 누른 채 5까지 끌면 5를 넣고 글자판으로 돌아온다. 5는 t 자리에 있다.
        let five = app.keys["t"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        app.keys["numbers"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: five)
        XCTAssertEqual(value, "5")
        XCTAssertEqual(app.keys["q"].label, "ㅂ")
        clear()
        type("rk  ")
        XCTAssertEqual(value, "가. ")
        clear()
        type("rk")
        tap("return")
        type("sk")
        XCTAssertEqual(value, "가\n나")
    }

    func test6SpaceCursorAndGapTouch() {
        korean(true)
        clear()
        type("rksk")
        XCTAssertEqual(value, "가나")
        let space = app.keys["space"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        space.press(forDuration: 0.8, thenDragTo: space.withOffset(CGVector(dx: -12, dy: 0)))
        type("ek")
        XCTAssertEqual(value, "가다나")
        clear()
        // q와 w 사이 빈틈도 가까운 키가 받는다.
        app.keys["q"].coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: 1, dy: 0)).tap()
        XCTAssertEqual(value, "ㅂ")
    }

    func test7ExceptionsAppearInApp() {
        // test2, test3에서 되돌린 단어가 App Group으로 앱에 보인다.
        app.terminate()
        app.launch()
        app.swipeUp()
        app.swipeUp()
        for word in ["Gksrmf", "dkssud", "ㅗ디ㅣㅐ"] {
            XCTAssertTrue(app.staticTexts[word].exists, "예외 단어 \(word)")
        }
        screenshot("exceptions")
        // 밀어서 지운다(다음 실행에서 다시 바뀌도록 모두 지운다).
        for word in ["Gksrmf", "dkssud", "ㅗ디ㅣㅐ"] {
            app.staticTexts[word].swipeLeft()
            app.buttons.matching(NSPredicate(format: "label IN %@", ["삭제", "Delete"])).firstMatch.tap()
            XCTAssertTrue(app.staticTexts[word].waitForNonExistence(timeout: 3), "삭제 \(word)")
        }
        XCTAssertTrue(app.staticTexts["없음"].exists)
    }

    func test8AutoConvertSetting() {
        let toggle = app.switches["한/영 자동 변환"]
        func flip() {
            app.swipeUp()
            // 설정이 길어 토글을 지나쳤으면 조금 되돌아간다.
            if !toggle.waitForExistence(timeout: 1) || !toggle.isHittable { app.swipeDown(velocity: .slow) }
            toggle.switches.firstMatch.tap()
            app.terminate()
            app.launch()
            field.tap()
            XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
            sleep(2)
        }
        flip()
        korean(true)
        type("hello ")
        XCTAssertEqual(value, "ㅗ디ㅣㅐ ")
        flip()
        clear()
        type("hello ")
        XCTAssertEqual(value, "hello ")
    }

    private func screenshot(_ name: String) {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: root.appending(path: "build/\(name).png"))
    }
}
