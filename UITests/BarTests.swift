import XCTest

/// 2단계: 추천 줄, 교정, 사용자 사전, 학습, 줄 지우기. 시뮬레이터에 AI 키보드만 켠 상태에서 돌린다.
@MainActor
final class BarTests: XCTestCase {
    private var app: XCUIApplication!
    private var field: XCUIElement { app.descendants(matching: .any)["sample"].firstMatch }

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

    // MARK: - 도구

    private var value: String {
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    private func focus() {
        field.tap()
        XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
        sleep(2) // 판별기와 추천기를 배경에서 읽는 시간
    }

    private func relaunch() {
        app.terminate()
        app.launch()
    }

    private func tap(_ ids: String...) {
        for id in ids { app.keys[id].tap() }
    }

    private func type(_ keys: String) {
        for key in keys {
            if key == " " { tap("space") }
            else if key == "\n" { tap("return") }
            else if key.isUppercase { tap("shift", key.lowercased()) }
            else { tap(String(key)) }
        }
    }

    private func korean(_ on: Bool) {
        if (app.keys["q"].label == "ㅂ" || app.keys["q"].label == "ㅃ") != on { tap("language") }
    }

    /// 영문 소문자 상태로.
    private func english() {
        korean(false)
        if app.keys["q"].label == "Q" { tap("shift") }
    }

    private func candidate(_ index: Int) -> XCUIElement { app.buttons["candidate-\(index)"] }

    private var candidates: [String] {
        (0..<3).compactMap { candidate($0).exists ? candidate($0).label : nil }
    }

    private func openDictionary() {
        // 설정 줄이 늘어도 키보드에 가리지 않는 곳까지 올린다. 키보드 위에서 끌면 스크롤되지 않는다.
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

    private func screenshot(_ name: String) {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: root.appending(path: "build/\(name).png"))
    }

    // MARK: - 추천 줄

    func testConversionPreviewKeepTypedAndAccept() {
        focus()
        english()
        type("dkssud")
        XCTAssertEqual(candidate(0).label, "“dkssud”")
        XCTAssertEqual(candidate(1).label, "안녕")
        screenshot("bar-conversion")
        candidate(0).tap()
        XCTAssertEqual(value, "dkssud ")
        // 이번만 그대로였고 다음에는 다시 바꾼다.
        type("dkssud")
        candidate(1).tap()
        XCTAssertEqual(value, "dkssud 안녕 ")
        type(" ")
        XCTAssertEqual(value, "dkssud 안녕 ", "후보 뒤 첫 스페이스는 이미 넣었다")
        tap("numbers", ".")
        XCTAssertEqual(value, "dkssud 안녕 .", "직접 친 띄어쓰기는 그대로")
    }

    func testCandidateTap() {
        focus()
        english()
        type("hel")
        XCTAssertTrue(candidate(0).waitForExistence(timeout: 3), "후보 없음")
        screenshot("bar-candidates")
        let word = candidate(0).label
        XCTAssertTrue(word.hasPrefix("hel"), word)
        candidate(0).tap()
        XCTAssertEqual(value, word + " ")
        tap("numbers", ",")
        XCTAssertEqual(value, word + ",")
    }

    /// 자동 대문자 단어의 교정, 되돌리기, 그리고 띄어쓰기가 든 한국어 교정.
    func testCorrectionAndUndo() {
        focus()
        korean(false)
        type("recieve") // 빈 칸이라 첫 글자가 자동 대문자
        sleep(1)
        XCTAssertEqual(candidates.prefix(2), ["“Recieve”", "Receive"])
        screenshot("bar-correction")
        type(" ")
        XCTAssertEqual(value, "Receive ")
        XCTAssertEqual(candidate(0).label, "↩ Recieve")
        tap("delete")
        XCTAssertEqual(value, "Recieve ")
        type("recieve ")
        XCTAssertEqual(value, "Recieve recieve ", "되돌린 단어는 다시 고치지 않는다")
        app.buttons["clearSample"].tap()
        korean(true)
        type("dksehldy") // 안되요
        sleep(1)
        type(" ")
        XCTAssertEqual(value, "안 돼요 ")
        tap("delete")
        XCTAssertEqual(value, "안되요 ")
    }

    // MARK: - 사용자 사전

    func testShortcutAndUserWord() {
        openDictionary()
        app.textFields["newWord"].tap()
        app.textFields["newWord"].typeText("zorbling\n")
        app.textFields["newWord"].tap()
        app.textFields["newWord"].typeText("또박\n")
        app.textFields["shortcut"].tap()
        app.textFields["shortcut"].typeText("omw")
        app.textFields["phrase"].tap()
        app.textFields["phrase"].typeText("on my way")
        let save = app.buttons["saveShortcut"]
        let header = app.staticTexts["줄임말"]
        let top = app.keys["q"].frame.minY - 60
        var pulls = 0
        while save.frame.maxY > top && pulls < 4 && header.frame.minY >= 0 {
            // 머리글을 잡아 키보드에 가린 버튼을 위로 끌어 올린다.
            let start = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -200)))
            pulls += 1
        }
        XCTAssertLessThanOrEqual(save.frame.maxY, top)
        save.tap()
        XCTAssertTrue(app.staticTexts["omw"].waitForExistence(timeout: 3))
        screenshot("dictionary")
        relaunch()
        focus()
        english()
        type("omw")
        XCTAssertEqual(candidate(1).label, "on my way")
        type(" ")
        XCTAssertEqual(value, "on my way ")
        tap("delete")
        XCTAssertEqual(value, "omw ")
        app.buttons["clearSample"].tap()
        // 직접 넣은 한글 단어는 영문 자판에서 같은 자리를 치면 바뀐다.
        english()
        type("EhqkR ")
        app.buttons["clearSample"].tap()
        english()
        type("Ehqkr ")
        XCTAssertEqual(value, "또박 ")
        app.buttons["clearSample"].tap()
        english()
        type("zorb")
        XCTAssertTrue(candidate(0).waitForExistence(timeout: 3), "후보 없음")
        XCTAssertTrue(candidates.contains("zorbling"), "\(candidates)")
    }

    // MARK: - 학습

    /// 시뮬레이터의 모든 앱·확장·App Group 컨테이너에서 글을 찾는다(UTF-8, 이진 plist의 UTF-16).
    private func files(containing word: String) throws -> [String] {
        let root = URL(filePath: try XCTUnwrap(ProcessInfo.processInfo.environment["SIMULATOR_SHARED_RESOURCES_DIRECTORY"]))
            .appending(path: "Containers")
        // Bundle에는 이 시험의 실행 파일(표식 문자열 포함)이 있어 데이터 컨테이너만 본다.
        let needles = [String.Encoding.utf8, .utf16BigEndian, .utf16LittleEndian].map { word.data(using: $0)! }
        var found: [String] = []
        let all = ["Data", "Shared"].flatMap { kind -> [URL] in
            (FileManager.default.enumerator(at: root.appending(path: kind), includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])?.allObjects as? [URL]) ?? []
        }
        XCTAssertFalse(all.isEmpty)
        for url in all {
            let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard info?.isRegularFile == true, (info?.fileSize ?? 0) < 20_000_000,
                  let data = try? Data(contentsOf: url) else { continue }
            if needles.contains(where: { data.range(of: $0) != nil }) {
                found.append(String(url.path.dropFirst(root.path.count)))
            }
        }
        return found
    }

    private func typeMarkers(_ latin: String, _ hangulKeys: String) {
        focus()
        english()
        type(latin + " ")
        korean(true)
        type(hangulKeys + " ")
        sleep(1)
        app.buttons["clearSample"].tap()
        // 설정 파일은 조금 뒤에 디스크로 내려간다.
        sleep(8)
    }

    func testNothingIsStoredWhileLearningIsOff() throws {
        openDictionary()
        let learning = app.switches["learning"]
        learning.switches.firstMatch.tap()
        XCTAssertEqual(learning.value as? String, "0")
        relaunch()
        typeMarkers("qzxvkw", "zyzyzy")
        XCTAssertEqual(try files(containing: "qzxvkw"), [])
        XCTAssertEqual(try files(containing: "쿄쿄쿄"), [])
        openDictionary()
        XCTAssertFalse(app.staticTexts["qzxvkw"].exists)
        XCTAssertFalse(app.buttons["clearLearned"].exists)
    }

    /// 양성 대조: 기본값(켜짐)이면 같은 검색이 찾아낸다. 끄면 키보드를 다시 띄우지 않아도 더 저장하지 않는다.
    func testLearningStoresOnlyWhenOn() throws {
        openDictionary()
        XCTAssertEqual(app.switches["learning"].value as? String, "1", "기본 켜짐")
        relaunch()
        typeMarkers("wqzkvx", "zbzbzb")
        XCTAssertFalse(try files(containing: "wqzkvx").isEmpty)
        XCTAssertFalse(try files(containing: "큐큐큐").isEmpty)
        openDictionary()
        XCTAssertTrue(app.staticTexts["wqzkvx"].waitForExistence(timeout: 3))
        screenshot("learned")
        app.switches["learning"].switches.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        // 설정 줄이 늘어 한 번으로는 맨 위까지 돌아오지 않는다.
        for _ in 0..<5 where !field.isHittable { app.swipeDown() }
        focus()
        english()
        type("kvwqzx ")
        sleep(8)
        XCTAssertEqual(try files(containing: "kvwqzx"), [])
        app.buttons["clearSample"].tap()
        openDictionary()
        app.buttons["clearLearned"].tap()
        app.buttons["confirmClearLearned"].firstMatch.tap()
        sleep(2)
        XCTAssertEqual(try files(containing: "wqzkvx"), [])
    }

    // MARK: - 빠르게 치기

    /// 좌표를 먼저 구해 두고 쉬지 않고 누른다. 키가 빠지거나 순서가 바뀌면 안 된다.
    func testFastTyping() {
        openDictionary()
        app.textFields["shortcut"].tap()
        app.textFields["shortcut"].typeText("omw")
        app.textFields["phrase"].tap()
        app.textFields["phrase"].typeText("on my way")
        app.buttons["saveShortcut"].tap()
        XCTAssertTrue(app.staticTexts["omw"].waitForExistence(timeout: 3))
        relaunch()
        focus()
        korean(true)
        let ids = Set("rkskekdkssudgktpdyrecieveomw".map(String.init)).union(["space", "language"])
        let frames = Dictionary(uniqueKeysWithValues: ids.map { ($0, app.keys[$0].frame) })
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let fixed = frames.mapValues { origin.withOffset(CGVector(dx: $0.midX, dy: $0.midY)) }
        var taps = 0
        func run(_ text: String) {
            for key in text {
                fixed[key == " " ? "space" : String(key)]!.tap()
                taps += 1
            }
        }
        let began = Date()
        run("rk sk ek dkssudgktpdy ")
        fixed["language"]!.tap()
        run("recieve recieve recieve omw omw ")
        let interval = Date().timeIntervalSince(began) / Double(taps + 1)
        print("FASTTYPING interval \(Int(interval * 1000))ms taps \(taps + 1)")
        sleep(2)
        let expected = "^가 나 다 안녕하세요 ([Rr]ec(ei|ie)ve ){3}(on my way ){2}$"
        XCTAssertNotNil(value.range(of: expected, options: .regularExpression), "[\(value)]")
    }

    /// 민감한 칸(자동 교정 끔, 전화번호 내용 유형)에서는 학습도 예외 저장도 하지 않는다. 보통 칸은 양성 대조.
    func testSensitiveFieldsStoreNothing() throws {
        app.terminate()
        app.launchArguments = ["-fields"]
        app.launch()
        func enter(_ id: String, _ text: String) {
            let box = app.textFields[id]
            box.tap()
            XCTAssertTrue(app.keys["space"].waitForExistence(timeout: 10))
            sleep(2)
            english()
            type(text)
        }
        // 시뮬레이터의 다른 앱 파일에 우연히 있는 글은 뺀다.
        let before = try files(containing: "dkssudgktpdy")
        enter("noCorrection", "qzxvkw ")
        XCTAssertEqual(app.textFields["noCorrection"].value as? String, "qzxvkw ")
        enter("phone", "kvwqzx ")
        XCTAssertEqual(app.textFields["phone"].value as? String, "kvwqzx ")
        type("dkssudgktpdy ")
        XCTAssertEqual(app.textFields["phone"].value as? String, "kvwqzx 안녕하세요 ", "변환은 그대로 한다")
        english()
        tap("delete")
        XCTAssertEqual(app.textFields["phone"].value as? String, "kvwqzx dkssudgktpdy ")
        sleep(8)
        XCTAssertEqual(try files(containing: "qzxvkw"), [])
        XCTAssertEqual(try files(containing: "kvwqzx"), [])
        XCTAssertEqual(Set(try files(containing: "dkssudgktpdy")).subtracting(before), [], "예외 목록에도 남지 않는다")

        enter("send", "wqzkvx gksrmf ")
        english()
        tap("delete")
        sleep(8)
        let learned = try files(containing: "wqzkvx")
        XCTAssertTrue(learned.contains { $0.hasSuffix("learned-words.json") }, "\(learned)")
        XCTAssertTrue(try files(containing: "gksrmf").contains { $0.hasPrefix("/Shared/") }, "보통 칸의 예외는 저장한다")
    }

    // MARK: - 지우기

    private func swipeDelete() {
        let delete = app.keys["delete"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        delete.press(forDuration: 0.05, thenDragTo: delete.withOffset(CGVector(dx: -80, dy: 0)),
                     withVelocity: .fast, thenHoldForDuration: 0.3)
    }

    func testSwipeDeletesLineAndRestores() {
        focus()
        korean(true)
        type("rk\nsk ek")
        XCTAssertEqual(value, "가\n나 다")
        swipeDelete()
        XCTAssertEqual(value, "가\n")
        XCTAssertEqual(candidate(0).label, "↩ 되돌리기")
        screenshot("line-deleted")
        candidate(0).tap()
        XCTAssertEqual(value, "가\n나 다")
        swipeDelete()
        swipeDelete()
        XCTAssertEqual(value, "가", "줄 맨 앞에서는 줄바꿈 하나만")
        type("s")
        XCTAssertFalse(app.buttons["↩ 되돌리기"].exists, "다음 키를 치면 사라진다")
    }

    /// 오래 누르면 글자에서 단어로 넘어간다.
    func testHoldDeletesWords() {
        focus()
        english()
        type("aaaa bbbb cccc dddd eeee ffff gggg hhhh")
        app.keys["delete"].press(forDuration: 3.2)
        XCTAssertTrue(value.isEmpty || value.hasSuffix(" "), "단어 경계에서 멈춘다: [\(value)]")
        XCTAssertLessThan(value.count, 15)
    }
}
