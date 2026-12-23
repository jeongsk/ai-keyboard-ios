/// 글 칸. UIKit의 textDocumentProxy를 감싼다.
@MainActor
public protocol TextClient {
    func insertText(_ text: String)
    func deleteBackward()
    var contextBefore: String? { get }
    var contextAfter: String? { get }
}

public enum InputLayout: Sendable { case korean, english }

/// (친 QWERTY 키, 친 자판, 앞 단어의 언어) → 바꿀 글. 그대로 두려면 nil.
public typealias Converter = (_ keys: String, _ typedOn: InputLayout, _ previous: InputLayout?) -> String?

/// 키 입력을 받아 글을 고친다. 친 글은 메모리에만 잠깐 들고 있는다.
@MainActor
public final class InputSession {
    private let client: any TextClient

    public var layout: InputLayout = .korean {
        didSet { if layout != oldValue { breakWord() } }
    }
    public var converter: Converter?
    public var conversionEnabled = true
    /// 되돌린 적이 있어 다시 바꾸지 않는 단어(친 그대로의 글).
    public var exceptions: Set<String> = []
    public var onException: ((String) -> Void)?

    /// 방금 바꾼 것. 지우기나 알림 줄로 되돌릴 수 있는 동안만 값이 있다.
    public private(set) var lastConversion: Conversion?

    public struct Conversion: Equatable, Sendable {
        public let original: String
        public let converted: String
        public let trailing: String
    }

    /// 단어에서 조합이 끝난 글자들.
    private var units: [(keys: String, text: String)] = []
    private var syllable = Syllable()
    /// 숫자·기호가 섞였거나 단어 중간부터 친 경우처럼 바꾸면 안 되는 단어.
    private var tainted = false
    private var previous: InputLayout?
    private var lastWasSpace = false
    /// 커서 앞에 있어야 하는 글. 글 칸의 문맥은 늦거나 없을 수 있어 우리가 넣고 지운 대로 따라간다.
    private var expected = ""
    /// 최근에 만든 상태. 늦게 온 문맥을 알아보는 데 쓴다.
    private var recent: [String] = []
    private var lastKeyTime = -Double.infinity
    /// 마지막 reset 뒤 비어 있지 않은 문맥을 준 적이 있는 칸인지.
    private var fieldReportsText = false
    private let now: () -> Double

    /// 키를 친 뒤 이 시간 안에 온 옛 문맥은 늦게 반영된 값으로 본다.
    private static let staleWindow = 0.3
    private static let recentLimit = 16
    private static let expectedLimit = 300

    private enum Context { case current, stale, unknown, external }

    private static let boundaries: Set<String> = [" ", "\n", ".", ",", "?", "!"]

    public init(client: any TextClient, now: (() -> Double)? = nil) {
        self.client = client
        let start = ContinuousClock.now
        self.now = now ?? {
            let passed = (ContinuousClock.now - start).components
            return Double(passed.seconds) + Double(passed.attoseconds) * 1e-18
        }
        expected = client.contextBefore ?? ""
        fieldReportsText = !expected.isEmpty
    }

    /// 커서 앞의 글(자동 대문자 판단에도 쓴다).
    public var context: String { expected }
    private var wordText: String { units.map(\.text).joined() + syllable.text }
    private var wordKeys: String { units.map(\.keys).joined() + syllable.keys }

    // MARK: - 입력

    /// 글자 키. `key`는 QWERTY 자리의 글자(대문자는 shift).
    /// `autoCapitalized`면 화면에는 대문자로 넣되 판별에는 소문자 키를 넘긴다.
    public func type(letter key: Character, autoCapitalized: Bool = false) {
        prepareForKey()
        if wordText.isEmpty { startWord() }
        switch layout {
        case .english:
            insert(String(key))
            units.append((keys: autoCapitalized ? key.lowercased() : String(key), text: String(key)))
        case .korean:
            guard let jamo = Dubeolsik.normalize(key) else { return }
            if !syllable.isEmpty { delete() }
            if let finished = syllable.input(jamo) {
                units.append((keys: finished.keys, text: finished.text))
                insert(finished.text)
            }
            insert(syllable.text)
        }
        keyDone()
    }

    /// 숫자와 기호. 단어 경계 글자면 변환을 묻는다.
    public func type(symbol text: String) {
        if Self.boundaries.contains(text) { return boundary(text) }
        prepareForKey()
        commit()
        tainted = true
        insert(text)
        keyDone()
    }

    public func space() {
        // 스페이스 두 번이면 마침표
        sync()
        if lastWasSpace, wordText.isEmpty, expected.hasSuffix(" "),
           let last = expected.dropLast().last, last.isLetter || last.isNumber || ")\"'”’".contains(last) {
            lastConversion = nil
            lastWasSpace = false
            delete()
            insert(". ")
            keyDone()
            return
        }
        boundary(" ")
        lastWasSpace = true
    }

    public func newline() { boundary("\n") }

    public func backspace() {
        lastWasSpace = false
        if undo() { return }
        sync()
        if !syllable.isEmpty {
            delete()
            syllable.deleteLast()
            if !syllable.isEmpty { insert(syllable.text) }
        } else {
            delete()
            if !units.isEmpty { units.removeLast() }
        }
        keyDone()
    }

    /// 방금 바꾼 단어를 친 그대로 돌리고 예외로 기억한다.
    @discardableResult
    public func undo() -> Bool {
        let state = sync()
        guard let done = lastConversion else { return false }
        lastConversion = nil
        let inserted = done.converted + done.trailing
        guard canRewrite(inserted, state) else { return false }
        for _ in inserted { delete() }
        insert(done.original)
        insert(done.trailing)
        exceptions.insert(done.original)
        onException?(done.original)
        previous = layout
        lastWasSpace = false
        clearWord()
        keyDone()
        return true
    }

    // MARK: - 바깥 변화

    /// 글 칸이 바뀌었다는 알림. 늦게 오거나 우리 입력 때문에 온 것은 넘어간다.
    public func textDidChange() {
        sync()
    }

    /// 커서 이동, 글 칸 전환 등.
    public func reset() {
        forget()
        expected = client.contextBefore ?? ""
        recent = []
        fieldReportsText = !expected.isEmpty
        lastKeyTime = -.infinity
    }

    // MARK: - 내부

    private func forget() {
        clearWord()
        previous = nil
        lastConversion = nil
        lastWasSpace = false
    }

    /// 글 칸의 문맥을 예상과 견준다. 외부 변경이면 기억을 버리고 글 칸에 맞춘다.
    @discardableResult
    private func sync() -> Context {
        let actual = client.contextBefore ?? ""
        if actual.isEmpty {
            if expected.isEmpty { return .current }
            // 문맥을 주던 칸이 키 입력 뒤 한참 지나 비어 있으면 보내기 등으로 비워진 것이다.
            guard fieldReportsText, now() - lastKeyTime > Self.staleWindow else { return .unknown }
            forget()
            expected = ""
            recent = []
            return .external
        }
        fieldReportsText = true
        if matches(actual, expected) {
            // 글 칸이 더 긴 앞부분을 주기 시작하면 따라간다.
            if actual.count > expected.count { expected = actual }
            return .current
        }
        if now() - lastKeyTime <= Self.staleWindow, recent.contains(where: { matches(actual, $0) }) {
            return .stale
        }
        forget()
        expected = actual
        recent = []
        return .external
    }

    /// 앱에 따라 문맥을 앞이 잘린 채 주므로 뒤쪽이 같으면 같은 상태다. 단, 치는 중인 단어는 다 보여야 한다.
    private func matches(_ actual: String, _ state: String) -> Bool {
        if actual == state { return true }
        if state.isEmpty { return false }
        return actual.hasSuffix(state) || (state.hasSuffix(actual) && actual.count >= max(wordText.count, 1))
    }

    /// 여러 글자를 지워도 되는지. 단어 변환과 되돌리기는 문맥이 없으면 하지 않는다.
    private func canRewrite(_ tail: String, _ state: Context) -> Bool {
        guard let actual = client.contextBefore, !actual.isEmpty, expected.hasSuffix(tail) else { return false }
        return switch state {
        case .current: actual.hasSuffix(tail)
        // 늦은 값이어도 진행: 방금 우리가 거친 상태라 글 칸은 expected에 있고, 거절하면 빠르게 칠 때 변환되지 않는다.
        case .stale: true
        case .unknown, .external: false
        }
    }

    private func insert(_ text: String) {
        recordStart()
        client.insertText(text)
        expected += text
        if expected.count > Self.expectedLimit { expected = String(expected.suffix(Self.expectedLimit)) }
        record()
    }

    private func delete() {
        recordStart()
        client.deleteBackward()
        if !expected.isEmpty { expected.removeLast() }
        record()
    }

    /// 치기 전 상태도 늦게 올 수 있다.
    private func recordStart() {
        if recent.isEmpty { recent.append(expected) }
    }

    private func record() {
        recent.append(expected)
        if recent.count > Self.recentLimit { recent.removeFirst() }
    }

    private func keyDone() { lastKeyTime = now() }

    private func prepareForKey() {
        sync()
        lastConversion = nil
        lastWasSpace = false
    }

    private func startWord() {
        // 글 칸의 단어 중간에서 시작하면 바꾸지 않는다.
        if let last = expected.last, !last.isWhitespace { tainted = true }
    }

    private func commit() {
        if !syllable.isEmpty {
            units.append((keys: syllable.keys, text: syllable.text))
            syllable = Syllable()
        }
    }

    private func breakWord() {
        if !wordText.isEmpty { tainted = true }
        commit()
        lastConversion = nil
        lastWasSpace = false
    }

    private func clearWord() {
        units = []
        syllable = Syllable()
        tainted = false
    }

    private func boundary(_ text: String) {
        lastConversion = nil
        lastWasSpace = false
        let state = sync()
        let word = wordText
        let keys = wordKeys
        var result: String?
        if conversionEnabled, !tainted, !word.isEmpty, !isException(word) {
            result = converter?(keys, layout, previous)
        }
        if let result, result != word, canRewrite(word, state) {
            for _ in word { delete() }
            // 줄바꿈이 전송인 앱을 위해 단어와 경계 글자는 따로 넣는다.
            insert(result)
            insert(text)
            lastConversion = Conversion(original: word, converted: result, trailing: text)
            previous = layout == .korean ? .english : .korean
        } else {
            insert(text)
            if !word.isEmpty { previous = layout }
        }
        clearWord()
        keyDone()
    }

    /// 자동 대문자 때문에 달라진 대소문자는 같은 단어로 본다.
    private func isException(_ word: String) -> Bool {
        exceptions.contains { $0.lowercased() == word.lowercased() }
    }
}
