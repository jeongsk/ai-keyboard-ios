import KeyboardCore
import UIKit
import XCTest

/// 타자 연습: 문장을 키 순서로 풀기, 틀린 종류 나누기, 누른 자리 계산, 저장.
@MainActor
final class TypingPracticeTests: XCTestCase {
    // MARK: 문장 → 키 순서

    private func keys(_ text: String, korean: Bool = true) -> [String] {
        TypingSentence(text: text, korean: korean).keys
    }

    func testSentenceBecomesKeySequence() {
        XCTAssertEqual(keys("값 꽃"), ["r", "k", "q", "t", " ", "R", "h", "c"])
        // 겹모음은 낱자 둘, ㅒ·ㅖ는 shift.
        XCTAssertEqual(keys("왜 얘 예"), ["d", "h", "o", " ", "d", "O", " ", "d", "P"])
        XCTAssertEqual(keys("big box", korean: false), ["b", "i", "g", " ", "b", "o", "x"])
    }

    func testSentencesCoverEveryKeyMoreThanOnce() {
        XCTAssertEqual(TypingSentence.all.filter(\.korean).count, 12)
        XCTAssertEqual(TypingSentence.all.filter { !$0.korean }.count, 4)
        let korean = TypingSentence.all.filter(\.korean).flatMap(\.keys)
        let all = TypingSentence.all.flatMap(\.keys)
        for key in "qwertyuiopasdfghjklzxcvbnm".map(String.init) {
            XCTAssertGreaterThanOrEqual(korean.filter { $0 == key }.count, 3, "한글 \(key)")
        }
        for key in ["Q", "W", "E", "R", "T", "O", "P"] {
            XCTAssertGreaterThanOrEqual(all.filter { $0 == key }.count, 2, "shift \(key)")
        }
        // 한글 문장은 모두 두벌식으로 풀리고, 문장 부호가 없어 숫자·기호판이 필요 없다.
        for sentence in TypingSentence.all {
            XCTAssertTrue(sentence.text.allSatisfy { $0.isLetter || $0 == " " }, sentence.text)
            XCTAssertEqual(sentence.keys.filter { $0 == " " }.count, sentence.text.filter { $0 == " " }.count)
        }
    }

    // MARK: 종류별 분류

    private func touch(_ inserted: String?, down: String? = nil, at time: Double = 0, hold: Double = 0.1,
                       point: CGPoint = .zero, frame: CGRect = .zero, insertedAt: Double? = nil) -> TouchRecord {
        let id = down ?? (inserted == " " ? "space" : inserted!.lowercased())
        return TouchRecord(down: point, up: point, downTime: time, upTime: time + hold, downKey: id, inserted: inserted,
                           insertedTime: inserted == nil ? nil : insertedAt ?? time + hold, keyFrame: frame)
    }

    private func typed(_ list: [String]) -> [TouchRecord] {
        list.enumerated().map { touch($1, at: Double($0)) }
    }

    private func report(_ expected: String, _ touches: [TouchRecord], korean: Bool = false, window: Double? = nil) -> TypingReport {
        let session = PracticeSession(date: Date(), doubleTapWindow: window, sentences: [SentenceLog(sentence: 0, touches: touches)])
        return TypingAnalysis.report([session], sentences: [TypingSentence(text: expected, korean: korean)])
    }

    func testAllCorrect() {
        let result = report("ab cd", typed(["a", "b", " ", "c", "d"]))
        XCTAssertEqual(result.typed, 5)
        XCTAssertEqual(result.correct, 5)
        XCTAssertEqual(result.mistakes, [:])
        XCTAssertEqual(result.accuracy, 1)
        XCTAssertTrue(result.isEarly)
    }

    func testNeighborKey() {
        XCTAssertEqual(report("asd", typed(["a", "d", "d"])).mistakes, [.neighbor: 1])
        XCTAssertEqual(report("ab c", typed(["a", "b", "n", "c"])).mistakes, [.neighbor: 1], "스페이스 대신 아랫줄 글자")
    }

    func testSlip() {
        var touches = typed(["a", "d", "d"])
        touches[1].downKey = "s"
        XCTAssertEqual(report("asd", touches).mistakes, [.slip: 1])
        // 옆 키를 눌렀다가 맞는 키로 밀어 넣으면 맞은 것이다.
        var rescued = typed(["a", "s"])
        rescued[1].downKey = "d"
        XCTAssertEqual(report("as", rescued).correct, 2)
    }

    func testOmittedSwappedExtra() {
        XCTAssertEqual(report("abc", typed(["a", "c"])).mistakes, [.omitted: 1])
        XCTAssertEqual(report("abcd", typed(["a", "c", "b", "d"])).mistakes, [.swapped: 1])
        XCTAssertEqual(report("ab", typed(["a", "p", "b"])).mistakes, [.extra: 1])
    }

    func testLongPressSymbols() {
        let replaced = [touch("a", at: 0), touch("/", down: "s", at: 1, hold: 0.5)]
        XCTAssertEqual(report("as", replaced).mistakes, [.symbol: 1])
        let added = [touch("a", at: 0), touch("4", down: "r", at: 1, hold: 0.5), touch("s", at: 2)]
        XCTAssertEqual(report("as", added).mistakes, [.symbol: 1])
    }

    func testShiftMistakes() {
        XCTAssertEqual(report("까", typed(["r", "k"]), korean: true).mistakes, [.shift: 1])
        XCTAssertEqual(report("가", typed(["R", "k"]), korean: true).mistakes, [.shift: 1])
        // shift를 누른 채 친 ㅁ은 ㅁ 그대로다.
        XCTAssertEqual(report("마", typed(["A", "k"]), korean: true).correct, 2)
    }

    func testOtherKey() {
        XCTAssertEqual(report("abc", typed(["a", "p", "c"])).mistakes, [.other: 1])
    }

    func testDoubleTapCountsAsOneConsonant() {
        let quick = [touch("r", at: 0), touch("r", at: 0.2), touch("k", at: 1)]
        let result = report("까", quick, korean: true, window: 0.3)
        XCTAssertEqual(result.mistakes, [:])
        XCTAssertEqual(result.correct, 3)
        XCTAssertFalse(report("까", quick, korean: true).mistakes.isEmpty, "두 번 누르기를 끄면 틀린 것이다")
        let slow = [touch("r", at: 0), touch("r", at: 1), touch("k", at: 2)]
        XCTAssertEqual(report("까", slow, korean: true, window: 0.3).mistakes, [.shift: 1, .extra: 1])
    }

    /// 키보드는 누른 때가 아니라 글자가 들어간 때의 간격으로 두 번 누름을 정한다.
    func testDoubleTapUsesTheTimeTheLetterWentIn() {
        // 누른 간격 0.2초는 창 안이지만, 뒤 키를 오래 눌러 들어간 간격은 0.5초다.
        let late = [touch("r", at: 0, insertedAt: 0.1), touch("r", at: 0.2, insertedAt: 0.6), touch("k", at: 1)]
        XCTAssertEqual(report("까", late, korean: true, window: 0.3).mistakes, [.shift: 1, .extra: 1])
        // 누른 간격 0.5초는 창 밖이지만, 앞 키를 오래 눌러 들어간 간격은 0.2초다.
        let early = [touch("r", at: 0, insertedAt: 0.4), touch("r", at: 0.5, insertedAt: 0.6), touch("k", at: 1)]
        XCTAssertEqual(report("까", early, korean: true, window: 0.3).mistakes, [:])
    }

    func testStrokesFollowThePressOrder() {
        // 뒤 손가락이 먼저 떨어져도 누른 순서로 본다.
        let result = report("ab", [touch("b", at: 1), touch("a", at: 0), touch(nil, down: "delete", at: 2)])
        XCTAssertEqual(result.correct, 2)
        XCTAssertEqual(result.typed, 2)
    }

    func testMostMissedKeysAndReplacements() {
        let result = report("ssssaq", typed(["a", "a", "d", "s", "s", "w"]))
        XCTAssertEqual(result.missed.first, MissedKey(expected: "s", count: 3, typed: ["a", "d"]))
        XCTAssertEqual(result.missed.map(\.expected), ["s", "a", "q"])
    }

    func testRankingPutsTheMostFrequentFirst() {
        var result = TypingReport()
        result.mistakes = [.extra: 1, .neighbor: 3, .omitted: 1]
        XCTAssertEqual(result.ranked.map(\.kind), [.neighbor, .omitted, .extra])
    }

    // MARK: 누른 자리

    func testSpread() {
        XCTAssertNil(Spread([]))
        XCTAssertEqual(Spread([2, 4, 4, 4, 5, 5, 7, 9]), Spread([9, 7, 5, 5, 4, 4, 4, 2]))
        XCTAssertEqual(Spread([2, 4, 4, 4, 5, 5, 7, 9])?.mean, 5)
        XCTAssertEqual(Spread([2, 4, 4, 4, 5, 5, 7, 9])?.deviation, 2)
    }

    func testOffsetsAreMeasuredFromTheExpectedKey() {
        let a = CGRect(x: 0, y: 0, width: 30, height: 40), s = CGRect(x: 36, y: 0, width: 30, height: 40)
        let touches = [
            touch("a", at: 0, point: CGPoint(x: 18, y: 24), frame: a),   // +3, +4
            touch("s", at: 1, point: CGPoint(x: 51, y: 20), frame: s),   // 0, 0
            touch("s", at: 2, point: CGPoint(x: 37, y: 20), frame: s),   // a를 치려다 옆 s: a에서 +22, 0
        ]
        let result = report("asa", touches)
        XCTAssertEqual(result.horizontal?.mean ?? 0, (3.0 + 0 + 22) / 3, accuracy: 0.001)
        XCTAssertEqual(result.vertical?.mean ?? 0, 4.0 / 3, accuracy: 0.001)
    }

    func testLongHoldRatio() {
        let touches = [touch("a", at: 0, hold: 0.3), touch("b", at: 1, hold: 0.29), touch("c", at: 2, hold: 0.5),
                       touch("d", at: 3), touch(" ", at: 4, hold: 1)]
        XCTAssertEqual(report("abcd ", touches).longHoldRatio, 0.5, "글자 키만 센다")
    }

    func testEnoughKeys() {
        var result = TypingReport()
        result.correct = 99
        XCTAssertTrue(result.isEarly)
        result.correct = 100
        XCTAssertFalse(result.isEarly)
    }

    // MARK: 저장

    private func temporaryStore() -> TypingStore {
        let store = TypingStore(directory: URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        addTeardownBlock { store.removeAll() }
        return store
    }

    func testSaveLoadAndRemove() {
        let store = temporaryStore()
        XCTAssertEqual(store.sessions, [])
        var session = PracticeSession(date: Date(), sentences: [SentenceLog(sentence: 2, touches: typed(["a"]))])
        XCTAssertTrue(store.save(session))
        XCTAssertEqual(store.sessions, [session])
        session.sentences.append(SentenceLog(sentence: 3, touches: typed(["b"])))
        store.save(session)
        XCTAssertEqual(store.sessions, [session], "같은 연습은 바꿔 넣는다")
        store.removeAll()
        XCTAssertEqual(store.sessions, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path))
    }

    func testKeepsTheLatestTenSessions() {
        let store = temporaryStore()
        let sessions = (0..<12).map { PracticeSession(date: Date(timeIntervalSince1970: Double($0))) }
        for session in sessions { store.save(session) }
        XCTAssertEqual(store.sessions, Array(sessions.suffix(10)))
    }

    func testFilesAreExcludedFromBackup() throws {
        let store = temporaryStore()
        store.save(PracticeSession(date: Date()))
        store.save(PracticeSession(date: Date()))
        for url in [store.directory, store.file] {
            var fresh = URL(filePath: url.path)
            fresh.removeAllCachedResourceValues()
            XCTAssertEqual(try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true, url.lastPathComponent)
        }
    }

    /// 방식 번호를 남기기 전의 기록도 그대로 읽힌다.
    func testOldRecordsWithoutAMethodAreRead() throws {
        let store = temporaryStore()
        let json = #"[{"id":"00000000-0000-0000-0000-000000000001","date":0,"sentences":[{"sentence":0,"touches":[]}]}]"#
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: store.file)
        XCTAssertEqual(store.sessions.map(\.method), [nil])
        XCTAssertTrue(store.save(PracticeSession(date: Date(), method: TypingAnalysis.method)))
        XCTAssertEqual(store.sessions.map(\.method), [nil, TypingAnalysis.method])
    }

    /// 새 기록이 쌓여도 옛 방식의 기록은 밀려나지 않는다.
    func testEachMethodKeepsItsOwnTenSessions() {
        let store = temporaryStore()
        let old = (0..<12).map { PracticeSession(date: Date(timeIntervalSince1970: Double($0))) }
        let new = (0..<12).map { PracticeSession(date: Date(timeIntervalSince1970: Double(100 + $0)), method: 2) }
        for session in old + new { store.save(session) }
        XCTAssertEqual(store.sessions, Array(old.suffix(10)) + Array(new.suffix(10)))
    }

    func testReportsAreCountedByMethod() {
        func session(_ keys: [String], method: Int?) -> PracticeSession {
            PracticeSession(date: Date(), method: method, sentences: [SentenceLog(sentence: 0, touches: typed(keys))])
        }
        let sentences = [TypingSentence(text: "asd", korean: false)]
        let (current, old) = TypingAnalysis.split([session(["a", "d", "d"], method: nil), session(["a", "s", "d"], method: 2)])
        XCTAssertEqual(TypingAnalysis.report(current, sentences: sentences).accuracy, 1)
        let before = TypingAnalysis.report(old, sentences: sentences)
        XCTAssertEqual(before.correct, 2)
        XCTAssertEqual(before.neighborPerHundred ?? 0, 100.0 / 3, accuracy: 0.001)
        XCTAssertNil(TypingReport().neighborPerHundred)
    }

    /// 키보드와 함께 쓰는 App Group이 아니라 앱의 저장 공간이다.
    func testDefaultLocationIsInsideTheAppContainer() {
        XCTAssertTrue(TypingStore().directory.path.hasPrefix(URL.applicationSupportDirectory.path))
        XCTAssertFalse(TypingStore().directory.path.contains("/Shared/AppGroup/"))
    }

    // MARK: 키보드 뷰의 기록 통로

    private final class Finger {}

    private func keyboard() -> KeyboardView {
        let view = KeyboardView()
        view.isVoiceOverRunning = { true }
        view.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        view.layoutIfNeeded()
        return view
    }

    private func frame(_ view: KeyboardView, _ id: String) -> CGRect {
        view.subviews.first { $0.accessibilityIdentifier == id && !$0.isHidden }!.frame
    }

    private func center(_ view: KeyboardView, _ id: String) -> CGPoint {
        CGPoint(x: frame(view, id).midX, y: frame(view, id).midY)
    }

    func testKeyboardReportsWhereTheFingerWas() throws {
        let view = keyboard()
        var records: [TouchRecord] = []
        view.onTouchRecord = { records.append($0) }
        let finger = Finger()
        let point = CGPoint(x: center(view, "q").x + 3, y: center(view, "q").y - 2)
        view.touchDown(ObjectIdentifier(finger), at: point)
        view.touchUp(ObjectIdentifier(finger))
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].down, point)
        XCTAssertEqual(records[0].up, point)
        XCTAssertEqual(records[0].downKey, "q")
        XCTAssertEqual(records[0].inserted, "q")
        let insertedTime = try XCTUnwrap(records[0].insertedTime)
        XCTAssertGreaterThanOrEqual(insertedTime, records[0].downTime)
        XCTAssertLessThanOrEqual(insertedTime, records[0].upTime)
        XCTAssertEqual(records[0].keyFrame, frame(view, "q"))
        XCTAssertGreaterThanOrEqual(records[0].upTime, records[0].downTime)
    }

    /// 앞 손가락을 떼기 전에 다음 키를 눌러도 손가락마다 하나씩, 들어간 글자와 함께 남는다.
    func testRolloverAndSlipAndShift() {
        let view = keyboard()
        var records: [TouchRecord] = []
        var actions: [KeyAction] = []
        view.onTouchRecord = { records.append($0) }
        view.onAction = { actions.append($0); if $0 == .shift { view.state.shifted = true } }
        let first = Finger(), second = Finger(), shift = Finger(), third = Finger()
        view.touchDown(ObjectIdentifier(first), at: center(view, "a"))
        view.touchDown(ObjectIdentifier(second), at: center(view, "s"))
        view.touchMove(ObjectIdentifier(second), to: center(view, "d"))
        view.touchUp(ObjectIdentifier(second))
        view.touchUp(ObjectIdentifier(first))
        view.touchDown(ObjectIdentifier(shift), at: center(view, "shift"))
        view.touchUp(ObjectIdentifier(shift))
        view.touchDown(ObjectIdentifier(third), at: center(view, "r"))
        view.touchUp(ObjectIdentifier(third))
        XCTAssertEqual(records.map(\.downKey), ["s", "a", "shift", "r"])
        XCTAssertEqual(records.map(\.inserted), ["d", "a", nil, "R"])
        XCTAssertEqual(actions, [.letter("a"), .letter("d"), .shift, .shiftRelease, .letter("r")])
    }

    func testSpaceLongPressAndCancel() async throws {
        let view = keyboard()
        view.longPressEnabled = true
        var records: [TouchRecord] = []
        view.onTouchRecord = { records.append($0) }
        let space = Finger(), held = Finger(), cancelled = Finger()
        view.touchDown(ObjectIdentifier(space), at: center(view, "space"))
        view.touchUp(ObjectIdentifier(space))
        view.touchDown(ObjectIdentifier(held), at: center(view, "q"))
        try await Task.sleep(for: .milliseconds(600))
        view.touchUp(ObjectIdentifier(held))
        view.touchDown(ObjectIdentifier(cancelled), at: center(view, "w"))
        view.touchUp(ObjectIdentifier(cancelled), cancelled: true)
        XCTAssertEqual(records.map(\.inserted), [" ", "1", nil])
        XCTAssertEqual(records.map(\.downKey), ["space", "q", "w"])
        XCTAssertGreaterThanOrEqual(records[1].upTime - records[1].downTime, 0.5)
    }

    func testDisconnectDropsTheCallback() {
        let view = keyboard()
        view.onTouchRecord = { _ in XCTFail("끊은 뒤에는 부르지 않는다") }
        view.disconnect()
        XCTAssertNil(view.onTouchRecord)
    }
}
