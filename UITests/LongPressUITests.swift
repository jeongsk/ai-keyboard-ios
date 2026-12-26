import XCTest

/// 실제 칸에서 글자 키를 길게 눌러 숫자·기호가 들어가는지 본다.
@MainActor
final class LongPressUITests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }
    private var value: String { field.value as? String ?? "" }

    private func toggle(_ id: String) {
        let toggle = app.switches[id].firstMatch
        for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
        toggle.switches.firstMatch.tap()
    }

    /// 시험이 바꾼 설정과 테마가 다음 시험에 남지 않게 되돌린다.
    override func tearDown() async throws {
        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    /// 키 오른쪽 위 모서리에 표시가 그려져 있는지 화면의 밝기 차이로 본다.
    private func hasHint(_ id: String) throws -> Bool {
        let key = app.keys[id].frame
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        let corner = CGRect(x: (key.maxX - 13) * scale, y: (key.minY + 4) * scale, width: 9 * scale, height: 9 * scale).integral
        let crop = try XCTUnwrap(image.cropping(to: corner))
        var gray = [UInt8](repeating: 0, count: crop.width * crop.height)
        let context = CGContext(data: &gray, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: crop.width,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        try XCTUnwrap(context).draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        return Int(gray.max()!) - Int(gray.min()!) > 60
    }

    private func shot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func start(_ toggles: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
        for id in toggles { toggle(id) }
        if !toggles.isEmpty { shot("long-press-settings") }
        for _ in 0..<5 where !field.isHittable { app.swipeDown() }
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(3)
        if !["ㅂ", "ㅃ"].contains(app.keys["q"].label) { app.keys["language"].tap() }
    }

    private func type(_ keys: String) {
        for key in keys { app.keys[key == " " ? "space" : String(key)].tap() }
    }

    func testTypesNumberInsideKoreanSentence() {
        start()
        type("dhgn ")
        app.keys["r"].press(forDuration: 0.8)
        type("tl")
        app.keys["c"].press(forDuration: 0.8)
        XCTAssertEqual(value, "오후 4시?")
        XCTAssertTrue(["ㅂ", "ㅃ"].contains(app.keys["q"].label), "한글 자판에 그대로 있어야 한다")
        app.keys["delete"].tap()
        XCTAssertEqual(value, "오후 4시")
        shot("long-press-default")
    }

    /// 자판에 적힌 순서대로 26개 키를 모두 길게 누른다.
    func testEveryKeyInBothLayouts() {
        let expected = "1234567890-/:;()₩&@.,?!'\"~"
        for korean in [true, false] {
            start()
            if !korean { app.keys["language"].tap() }
            for (key, text) in zip("qwertyuiopasdfghjklzxcvbnm", expected) {
                let before = value.hasPrefix("1") ? value : "" // 빈 칸의 value는 안내 문구다.
                app.keys[String(key)].press(forDuration: 0.7)
                XCTAssertEqual(value, before + String(text), "\(korean ? "한글" : "영문") \(key)")
            }
            XCTAssertEqual(value, expected)
        }
    }

    /// 천천히 쳐도 글자가 들어간다.
    func testSlowTypingKeepsLetters() {
        for seconds in [0.2, 0.3] {
            start()
            for key in "dkssud" { app.keys[String(key)].press(forDuration: seconds) }
            XCTAssertEqual(value, "안녕", "\(seconds)초")
        }
    }

    /// 조합 중에 길게 눌러도 앞 글자가 그대로 남고, 이어서 칠 수 있다.
    func testHoldWhileComposing() {
        start()
        type("dks")
        app.keys["c"].press(forDuration: 0.7)
        XCTAssertEqual(value, "안?")
        type("rkqt")
        app.keys["r"].press(forDuration: 0.7)
        XCTAssertEqual(value, "안?값4")
        type("r")
        app.keys["k"].press(forDuration: 0.7)
        type("k")
        XCTAssertEqual(value, "안?값4ㄱ&ㅏ")
    }

    /// 숫자가 뜬 뒤 옆 키로 밀면 그 키의 글자가 들어간다.
    func testDragAfterAlternateTypesOtherLetter() {
        start()
        app.keys["r"].press(forDuration: 0.8, thenDragTo: app.keys["t"])
        XCTAssertEqual(value, "ㅅ")
    }

    /// 두 번 눌러 쌍자음을 켜도 같은 키를 길게 누르면 숫자다.
    func testDoubleTapAndHoldTogether() {
        start("doubleTap")
        app.keys["q"].doubleTap()
        type("k")
        app.keys["q"].tap()
        app.keys["q"].press(forDuration: 0.7)
        XCTAssertEqual(value, "빱1")
    }

    /// 저장된 설정이 없으면("-reset" 직후) 표시가 보인다.
    func testHintsShownByDefault() throws {
        start()
        XCTAssertTrue(try hasHint("r"))
        app.keys["numbers"].tap()
        // 획이 모서리에 닿지 않는 키로 잰다.
        XCTAssertFalse(try hasHint("-"), "123 자판에는 표시가 없다")
    }

    func testHintsCanBeHidden() throws {
        start("longPressHints")
        XCTAssertFalse(try hasHint("r"))
        app.keys["r"].press(forDuration: 0.8)
        XCTAssertEqual(value, "4", "표시만 끄면 길게 누르기는 그대로다")
    }

    /// 길게 누르기를 끄면 표시 설정이 켜져 있어도 보이지 않는다.
    func testOffTypesLetterAndHidesHints() throws {
        start("longPress")
        XCTAssertFalse(app.switches["longPressHints"].exists)
        XCTAssertFalse(try hasHint("r"))
        app.keys["r"].press(forDuration: 0.8)
        XCTAssertEqual(value, "ㄱ")
    }

    /// 다섯 테마의 밝은·어두운 화면에서 한글과 영문 자판을 찍는다.
    func testHintsInEveryTheme() throws {
        let original = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = original }
        for dark in [false, true] {
            XCUIDevice.shared.appearance = dark ? .dark : .light
            for theme in ["standard", "contrast", "sage", "sand", "navy"] {
                app = XCUIApplication()
                app.launchArguments = ["-reset", "-theme", theme]
                app.launch()
                field.tap()
                XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
                sleep(1)
                try checkAppearance(dark: dark)
                let name = "\(theme)-\(dark ? "dark" : "light")"
                if !["ㅂ", "ㅃ"].contains(app.keys["q"].label) { app.keys["language"].tap() }
                usleep(500_000)
                XCTAssertTrue(try hasHint("r"), "\(name) 한글")
                shot("hints-\(name)-korean")
                app.keys["language"].tap()
                usleep(500_000)
                XCTAssertTrue(try hasHint("r"), "\(name) 영문")
                shot("hints-\(name)-english")
                app.keys["shift"].tap()
                usleep(500_000)
                shot("hints-\(name)-lowercase")
            }
        }
    }
}
