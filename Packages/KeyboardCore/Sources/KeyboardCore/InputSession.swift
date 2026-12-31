/// 글 칸. UIKit의 textDocumentProxy를 감싼다.
@MainActor
public protocol TextClient {
    func insertText(_ text: String)
    func deleteBackward()
    var contextBefore: String? { get }
    var contextAfter: String? { get }
    /// 커서를 옮긴다(왼쪽은 음수). 단위는 글 칸마다 달라, 앱의 입력 칸은 UTF-16이고 Safari는 글자다.
    func moveCaret(by offset: Int)
}

extension TextClient {
    public func moveCaret(by offset: Int) {}
}

public enum InputLayout: Sendable { case korean, english }

/// (친 QWERTY 키, 친 자판, 앞 단어의 언어) → 바꿀 글. 그대로 두려면 nil.
public typealias Converter = (_ keys: String, _ typedOn: InputLayout, _ previous: InputLayout?) -> String?

/// 두 번 누르기로 치는 쌍자음·ㅒ·ㅖ의 간격 단계.
public enum DoubleTapInterval: Int, CaseIterable, Sendable {
    case short, medium, long

    /// 첫 번째와 두 번째 누름 사이의 최대 초.
    public var seconds: Double {
        switch self {
        case .short: 0.2
        case .medium: 0.3
        case .long: 0.45
        }
    }
}

/// 키 입력을 받아 글을 고친다. 친 글은 메모리에만 잠깐 들고 있는다.
@MainActor
public final class InputSession {
    private let client: any TextClient

    public var layout: InputLayout = .korean {
        didSet { if layout != oldValue { breakWord() } }
    }
    public var converter: Converter?
    public var conversionEnabled = true
    /// 예사소리 키를 빠르게 두 번 누르면 쌍자음, ㅐ·ㅔ는 ㅒ·ㅖ로 친다.
    public var doubleTapEnabled = false
    /// 두 번 누르기로 보는 최대 간격(초).
    public var doubleTapWindow = DoubleTapInterval.medium.seconds
    /// 두벌식 키로 시작하는 한국어 낱말이 얼마나 흔한지. 같은 자음이 이어질 때 ‘학교’와 ‘오빠’를 가른다.
    public var koreanWeight: ((_ prefix: String) -> Double)?
    /// 되돌린 적이 있어 다시 바꾸지 않는 단어(친 그대로의 글).
    public var exceptions: Set<String> = []
    public var onException: ((String) -> Void)?

    /// 방금 바꾼 것. 지우기나 알림 줄로 되돌릴 수 있는 동안만 값이 있다.
    public private(set) var lastConversion: Conversion?

    /// 치고 있는 단어(추천 계산에 넘긴다). `text`가 비면 단어 사이다.
    public struct Word: Equatable, Sendable {
        public let text: String
        public let keys: String
        public let layout: InputLayout
        public let previous: String?
        /// 첫 글자만 자동 대문자가 된 영어 단어.
        public let autoCapitalized: Bool
        /// 단어 사이일 때 커서 앞의 글(이전 문장 포함). 다음 단어 예측에만 쓰고 저장하지 않는다.
        public let context: String

        /// 추천기에 넘길 글. 대문자로 시작하면 고유명사로 보므로 자동 대문자는 내려서 넘긴다.
        public var query: String { autoCapitalized ? text.lowercased() : text }

        /// 추천기의 결과에 자동 대문자를 다시 입힌다.
        public func restore(_ result: String) -> String {
            autoCapitalized ? result.prefix(1).uppercased() + result.dropFirst() : result
        }
    }

    /// 줄임말 → 풀어 쓴 글.
    public var shortcuts: [String: String] = [:]
    /// 직접 넣은 단어. 한글 단어는 영문 자판에서 같은 자리를 치면 바꾼다.
    public var userWords: [String] = [] {
        didSet {
            userWordKeys = [:]
            for word in userWords {
                if let keys = Dubeolsik.keys(for: word), keys != word { userWordKeys[keys] = word }
            }
        }
    }
    private var userWordKeys: [String: String] = [:]
    public var shortcutsEnabled = true
    public var correctionEnabled = true
    public var suggestionsEnabled = true
    /// 단어가 끝날 때마다. 학습할지는 받는 쪽이 정한다.
    public var onWord: ((String) -> Void)?
    /// 끝난 단어를 되돌렸을 때.
    public var onRetractWord: ((String) -> Void)?
    /// 이 키보드로 한 문장 안에서 이어 쓴 두 단어(앞, 뒤). 글 칸에 원래 있던 글은 넘기지 않는다.
    public var onPair: ((String, String) -> Void)?
    public var onRetractPair: ((String, String) -> Void)?
    /// 이 키보드로 방금 끝낸 단어. 문장이 끝나거나 다른 곳으로 옮기면 nil.
    private var lastTyped: String?
    /// 마지막으로 끝낸 단어의 앞 단어. 되돌릴 때 같은 조합을 뺀다.
    private var pairedWith: String?
    /// 가장 최근에 계산한 교정. 지금 단어와 정확히 같을 때만 쓴다.
    private var correction: (word: Word, replacement: String)?
    /// 후보를 눌러 넣은 띄어쓰기가 바로 앞에 있다.
    private var autoSpace = false

    /// 줄 지우기로 지운 글. 다음 키를 치기 전까지만 메모리에 둔다.
    public private(set) var deletedLine: String?
    /// 되돌리기를 무를 때 예외에서 뺀 단어.
    public var onExceptionRemoved: ((String) -> Void)?
    /// 지우기 키를 누르기 직전 상태. 밀기로 바뀌면 그 한 번의 지우기를 무른다.
    private var press: PressState?
    private struct PressState {
        let expected: String
        let units: [Unit]
        let syllable: Syllable
        let tainted: Bool
        let previous: InputLayout?
        let conversion: Conversion?
        let exceptions: Set<String>
        let slide: Slide?
    }

    /// 슬라이드로 방금 넣은 단어. 다음 키를 치기 전까지만 되돌리거나 다른 후보로 바꿀 수 있다.
    private struct Slide {
        let word: String
        /// 앞에 띄어쓰기를 함께 넣었는지.
        let spaced: Bool
        var inserted: String { (spaced ? " " : "") + word + " " }
    }
    private var slide: Slide?
    /// 되돌리지 않은 것이 분명해진 뒤(다음 입력)에 `onWord`로 알린다.
    private var slideToLearn: String?

    public struct Conversion: Equatable, Sendable {
        public let original: String
        public let converted: String
        public let trailing: String
    }

    /// AI 결과로 바꿀 글과 앞뒤 공백·줄바꿈.
    public struct RewriteTarget: Equatable, Sendable {
        public let text: String
        public let leading: String
        public let trailing: String
        public let isSelection: Bool
        /// 글 칸에 있는 원래 글. 비교·삭제·되돌리기에 쓴다.
        public let source: String

        public init(text: String, leading: String, trailing: String, isSelection: Bool, source: String) {
            self.text = text
            self.leading = leading
            self.trailing = trailing
            self.isSelection = isSelection
            self.source = source
        }

        /// 커서를 한 칸 뺐다 되돌려 읽은 문맥이 원래 선택한 글과 맞는지.
        /// Safari는 마침표로 끝난 글 끝에서 앞글을 nil로 주므로 한 칸 뺀 자리의 문맥도 본다.
        public func isVerified(steppedBefore: String?, steppedAfter: String?, settledBefore: String?) -> Bool {
            guard !source.isEmpty else { return false }
            if (settledBefore ?? "").hasSuffix(source) { return true }
            let before = steppedBefore ?? ""
            let after = steppedAfter ?? ""
            return before.hasSuffix(String(source.dropLast())) && after.first == source.last
        }
    }

    private struct RewriteUndo {
        let source: String
        let inserted: String
        let prefix: String
        /// 바꾸기 전 치던 단어 상태. 되돌릴 때 자판이 같으면 복원한다.
        let word: WordState?
        /// 문구를 넣은 것. 되돌릴 때 잘린 문맥을 받아 준다.
        var isPhrase = false
        /// `inserted` 가운데 커서 뒤에 놓인 끝부분. 커서가 끝에 있으면 비어 있다.
        var tail = ""
        /// 아직 커서를 옮기지 않은 끝부분. `moveToPhraseCaret`이 옮긴다.
        var pendingTail = ""
        /// 커서를 `tail` 앞으로 옮긴 만큼. 되돌릴 때 같은 만큼 돌아간다.
        var steps = 0
        var head: String { String(inserted.dropLast(tail.count)) }
    }
    /// 조합이 끝난 글자. `raw`는 두 번 눌러 만든 쌍자음과 ㅒ·ㅖ를 누른 그대로 적은 키다.
    private struct Unit {
        let keys: String
        let text: String
        let raw: String
        init(keys: String, text: String) { (self.keys, self.text, raw) = (keys, text, keys) }
        init(_ syllable: Syllable) { (keys, text, raw) = (syllable.keys, syllable.text, syllable.raw) }
    }
    private struct WordState {
        let units: [Unit]
        let syllable: Syllable
        let tainted: Bool
        let previous: InputLayout?
        let layout: InputLayout
    }
    /// 마지막 rewrite를 되돌리기 위한 정보. 메모리에만 둔다.
    private var rewriteUndo: RewriteUndo?

    /// 단어에서 조합이 끝난 글자들.
    private var units: [Unit] = []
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
    private var lastTap: (key: Character, time: Double)?
    /// 받침과 같은 자음을 빠르게 이어 쳐 다음 글자로 넘긴 앞 글자. 모음이 오면 쌍자음이었는지 정한다.
    private var beforeDouble: Syllable?
    /// 마지막 reset 뒤 비어 있지 않은 문맥을 준 적이 있는 칸인지.
    private var fieldReportsText = false
    private let now: () -> Double

    /// 키를 친 뒤 이 시간 안에 온 옛 문맥은 늦게 반영된 값으로 본다.
    private static let staleWindow = 0.3
    private static let recentLimit = 80
    private static let expectedLimit = 300
    private static let contextLimit = 1000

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
    private var rawKeys: String { units.map(\.raw).joined() + syllable.raw }

    /// 커서 앞 지금 낱말에 실제로 들어간 글자를 친 키(소문자)로. 낱말 첫머리면 "", 알 수 없으면 nil.
    /// 글 칸에서 읽어, 커서를 옮기거나 지우거나 자동으로 바뀐 뒤에도 맞는다. 두 번 눌러 만든 쌍자음은 키 하나다.
    public var keysBeforeCaret: String? {
        var text = client.contextBefore ?? ""
        // 빠르게 칠 때 글 칸은 방금 넣은 글자가 빠진 옛 값을 줄 수 있다. 그때는 우리가 아는 글을 읽는다.
        let recently = now() - lastKeyTime <= Self.staleWindow
        switch compare(text) {
        case .external:
            break
        case .stale:
            text = expected
        case .current:
            // 지운 직후의 늦은 값은 지금 글보다 길어 expected의 뒤와도 맞는다.
            if recently, text != expected, recent.contains(text) { text = expected }
        case .unknown:
            if recently, fieldReportsText, recent.contains(text) {
                text = expected
            } else if expected.last?.isNewline != true {
                // 친 글이 있는데 글 칸이 아무것도 주지 않으면 모르는 것이다. 줄을 바꾼 뒤에는 비워 주는 칸이 있다.
                return nil
            }
        }
        let word = String(text.reversed().prefix { $0.isLetter || $0.isNumber || $0 == "'" || $0 == "’" }.reversed())
        if word.isEmpty { return "" }
        switch layout {
        case .korean: return Dubeolsik.keys(for: word)?.lowercased()
        case .english: return word.allSatisfy { $0.isASCII && $0.isLetter } ? word.lowercased() : nil
        }
    }

    // MARK: - 입력

    /// 글자 키. `key`는 QWERTY 자리의 글자(대문자는 shift).
    /// `autoCapitalized`면 화면에는 대문자로 넣되 판별에는 소문자 키를 넘긴다.
    public func type(letter key: Character, autoCapitalized: Bool = false) {
        prepareForKey()
        if wordText.isEmpty { startWord() }
        switch layout {
        case .english:
            insert(String(key))
            units.append(Unit(keys: autoCapitalized ? key.lowercased() : String(key), text: String(key)))
        case .korean:
            guard let jamo = Dubeolsik.normalize(key) else { return }
            let waiting = beforeDouble
            beforeDouble = nil
            let fast = doubleTapEnabled && lastTap?.key == jamo && lastTap?.time == lastKeyTime
                && now() - lastKeyTime <= doubleTapWindow
            if !syllable.isEmpty { delete() }
            if Dubeolsik.vowels[jamo] != nil { resolveDouble(before: jamo, waiting: waiting) }
            if fast, syllable.double(jamo) {
                insert(syllable.text)
            } else {
                if let finished = syllable.input(jamo) {
                    units.append(Unit(finished))
                    insert(finished.text)
                    if fast, Syllable.canDouble(jamo), finished.undoubled.jong.last == jamo { beforeDouble = finished }
                }
                insert(syllable.text)
            }
            keyDone()
            lastTap = (jamo, lastKeyTime)
            return
        }
        keyDone()
    }

    /// 받침 자리에서 두 번 누른 자음 뒤에 모음이 왔다. 받침과 첫소리(학교)인지 쌍자음(오빠)인지 정한다.
    /// 조합 중인 글자는 화면에서 이미 지운 상태다.
    private func resolveDouble(before vowel: Character, waiting: Syllable?) {
        // 누른 그대로 나눈 것(split)과 뒤의 둘을 쌍자음 첫소리로 묶은 것(tense).
        let split: Syllable, consonant: Character
        var open: Syllable
        if syllable.doubledFinal {
            split = syllable.undoubled
            consonant = split.jong.last!
            open = split
            open.jong.removeLast()
        } else if let waiting, let last = waiting.undoubled.jong.last, syllable.keys == String(last),
                  units.last?.keys == waiting.keys {
            split = waiting
            consonant = last
            // ‘색깔’처럼 세 번 이어지면 받침 하나를 남긴다.
            open = waiting.undoubled
            if !waiting.doubledFinal { open.jong.removeLast() }
            units.removeLast()
            delete()
        } else {
            return
        }
        var tense = Syllable(cho: consonant)
        _ = tense.double(consonant)
        let isTense = prefersTense(split: split.keys + String(consonant) + String(vowel),
                                   tense: open.keys + tense.keys + String(vowel))
        let finished = isTense ? open : split
        units.append(Unit(finished))
        insert(finished.text)
        syllable = isTense ? tense : Syllable(cho: consonant)
    }

    /// 단어 처음부터 견주고, 모르는 말이면 앞을 한 글자씩 떼고 다시 본다. 그래도 모르면 누른 그대로 둔다.
    private func prefersTense(split: String, tense: String) -> Bool {
        guard let koreanWeight else { return false }
        for start in 0...units.count {
            let head = units[start...].map(\.keys).joined()
            let (a, b) = (koreanWeight(head + split), koreanWeight(head + tense))
            if a != b { return b > a }
        }
        return false
    }

    /// 숫자와 기호. 단어 경계 글자면 변환을 묻는다.
    public func type(symbol text: String) {
        if Self.boundaries.contains(text) {
            // 후보 뒤의 문장부호는 띄어쓰기 없이 붙인다.
            if autoSpace, [".", ",", "?", "!"].contains(text) {
                sync()
                if autoSpace, expected.hasSuffix(" ") { delete() }
            }
            return boundary(text)
        }
        prepareForKey()
        commit()
        tainted = true
        insert(text)
        keyDone()
    }

    public func space() {
        rewriteUndo = nil
        // 스페이스 두 번이면 마침표
        sync()
        deletedLine = nil
        press = nil
        // 후보를 누른 뒤의 첫 스페이스는 이미 넣었다.
        if autoSpace, wordText.isEmpty {
            autoSpace = false
            lastWasSpace = true
            keyDone()
            return
        }
        if lastWasSpace, wordText.isEmpty, expected.hasSuffix(" "),
           let last = expected.dropLast().last, last.isLetter || last.isNumber || ")\"'”’".contains(last) {
            lastConversion = nil
            lastWasSpace = false
            lastTyped = nil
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
        rewriteUndo = nil
        deletedLine = nil
        press = nil
        lastWasSpace = false
        if slide != nil, undoSlide() { return }
        autoSpace = false
        if undo() { return }
        sync()
        beforeDouble = nil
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
        onRetractWord?(done.converted)
        onWord?(done.original)
        replaceTyped(done.converted, with: done.original)
        previous = layout
        lastWasSpace = false
        clearWord()
        keyDone()
        return true
    }

    // MARK: - 슬라이드 입력

    /// 방금 슬라이드로 넣은 단어. 되돌리거나 바꿀 수 없으면 nil.
    public var slideWord: String? { currentSlide?.word }

    /// 슬라이드 단어를 고를 때 참고할 앞 단어.
    public var slidePreviousWord: String? { wordText.isEmpty ? previousWord : wordText }

    /// 넣은 뒤 다른 입력이 있었으면 `autoSpace`가 꺼져 있다.
    private var currentSlide: Slide? {
        guard let slide, autoSpace, expected.hasSuffix(slide.inserted) else { return nil }
        return slide
    }

    /// 슬라이드로 고른 단어를 띄어쓰기와 함께 넣는다. 치던 단어는 스페이스를 친 것처럼 먼저 끝낸다.
    public func insertSlide(_ word: String) {
        guard !word.isEmpty else { return }
        if wordText.isEmpty { prepareForKey() } else { boundary(" ") }
        let spaced = expected.last.map { !$0.isWhitespace && !"([{<\"'“‘".contains($0) } ?? false
        let made = Slide(word: word, spaced: spaced)
        insert(made.inserted)
        finishSlide(made)
    }

    /// 방금 넣은 슬라이드 단어를 다른 후보로 바꾼다.
    @discardableResult
    public func replaceSlide(with word: String) -> Bool {
        let state = sync()
        guard let old = currentSlide, canRewrite(old.inserted, state) else { return false }
        slideToLearn = nil
        for _ in old.word + " " { delete() }
        insert(word + " ")
        finishSlide(Slide(word: word, spaced: old.spaced))
        return true
    }

    private func finishSlide(_ made: Slide) {
        rewriteUndo = nil
        lastConversion = nil
        deletedLine = nil
        press = nil
        lastWasSpace = false
        previous = layout
        // 슬라이드 단어가 낀 자리는 조합으로 배우지 않는다. 되돌리거나 무른 뒤에도 빈 채로 남는다.
        lastTyped = nil
        clearWord()
        keyDone()
        slide = made
        autoSpace = true
        slideToLearn = made.word
    }

    private func undoSlide() -> Bool {
        let state = sync()
        guard let old = currentSlide, canRewrite(old.inserted, state) else { return false }
        slide = nil
        slideToLearn = nil
        for _ in old.inserted { delete() }
        lastWasSpace = false
        autoSpace = false
        clearWord()
        keyDone()
        return true
    }

    // MARK: - AI 결과로 바꾸기

    /// 바꿀 범위를 찾는다. 상태는 바꾸지 않는다.
    public func rewriteTarget(selection: String?) -> RewriteTarget? {
        let isSelection: Bool
        let source: String
        if let selection, !selection.isEmpty {
            isSelection = true
            source = selection
        } else {
            isSelection = false
            guard let context = client.contextBefore, !context.isEmpty else { return nil }
            source = context
        }
        guard let first = source.firstIndex(where: { !$0.isWhitespace }),
              let last = source.lastIndex(where: { !$0.isWhitespace }) else { return nil }
        let leading = String(source[..<first])
        var text = String(source[first...last])
        let trailing = String(source[source.index(after: last)...])
        // 치는 중인 변환 대기 단어는 바뀔 글로 보여준다.
        if !isSelection, let pending = pendingReplacement, !currentWord.isEmpty,
           source.hasSuffix(currentWord), text.hasSuffix(currentWord) {
            text = String(text.dropLast(currentWord.count)) + pending
        }
        return RewriteTarget(text: text, leading: leading, trailing: trailing,
                             isSelection: isSelection, source: source)
    }

    /// 요청 때와 글이 같을 때만 AI 결과로 바꾼다. 선택은 검증된 뒤 커서가 끝에 있을 때만 지운다.
    /// `tail`은 `result` 뒤에 이어 넣는다. 글 칸이 따라온 뒤 `moveToPhraseCaret`을 부르면 커서가 그 앞으로 간다.
    public func rewrite(_ target: RewriteTarget, with result: String, tail: String = "", selection: String?,
                        verified: Bool = false, isPhrase: Bool = false) -> Bool {
        let actual = client.contextBefore ?? ""
        let base: String
        let deleteCount: Int
        if target.isSelection {
            guard verified, (selection ?? "").isEmpty else { return false }
            deleteCount = target.source.count
            base = actual.hasSuffix(target.source)
                ? limited(String(actual.dropLast(target.source.count)))
                : ""
        } else {
            guard (selection ?? "").isEmpty, client.contextBefore == target.source else { return false }
            base = ""
            deleteCount = target.source.count
        }
        let tail = tail.isEmpty ? "" : tail + target.trailing
        let inserted = target.leading + result + (tail.isEmpty ? target.trailing : tail)
        let undo = RewriteUndo(source: target.source, inserted: inserted, prefix: base,
                               word: target.isSelection ? nil : savedWord(source: target.source),
                               isPhrase: isPhrase, pendingTail: tail)
        applyRewrite(delete: deleteCount, insert: inserted, result: base + inserted, before: actual)
        rewriteUndo = undo
        lastTyped = nil
        clearWord()
        lastConversion = nil
        deletedLine = nil
        press = nil
        autoSpace = false
        lastWasSpace = false
        correction = nil
        return true
    }

    // MARK: - 자주 쓰는 문구

    /// 커서 자리에 문구를 그대로 넣는다. 치던 단어는 바꾸지도 배우지도 않는다. 되돌리기는 `undoRewrite`.
    /// `tail`은 이어서 넣는다. 글 칸이 따라온 뒤 `moveToPhraseCaret`을 부르면 커서가 그 앞으로 간다.
    public func insertPhrase(_ head: String, tail: String = "") {
        let text = head + tail
        guard !text.isEmpty else { return }
        prepareForKey()
        let actual = client.contextBefore ?? ""
        let undo = RewriteUndo(source: "", inserted: text, prefix: limited(actual), word: wordState,
                               isPhrase: true, pendingTail: tail)
        applyRewrite(delete: 0, insert: text, result: actual + text, before: actual)
        rewriteUndo = undo
        // 다음 단어가 문구의 단어와 짝이 되지 않게 잊는다.
        lastTyped = nil
        clearWord()
        correction = nil
    }

    /// 넣은 문구의 커서 자리로 옮긴다. 글 칸이 따라온 뒤 부르고, 옮긴 뒤에는 `fixPhraseCaret`을 부른다.
    /// 커서가 넣은 글의 끝에 없으면 옮기지 않는다.
    @discardableResult
    public func moveToPhraseCaret() -> Bool {
        guard var undo = rewriteUndo, !undo.pendingTail.isEmpty,
              undoBase(undo, actual: client.contextBefore ?? "") != nil else { return false }
        undo.tail = undo.pendingTail
        undo.pendingTail = ""
        undo.steps = undo.tail.utf16.count
        rewriteUndo = undo
        client.moveCaret(by: -undo.steps)
        // 옮기기 전의 글도 늦게 올 수 있어 `recent`에 남겨 둔다.
        expected = limited(undo.prefix + undo.head)
        recent.append(expected)
        lastKeyTime = now()
        return true
    }

    /// 글자 단위로 옮기는 글 칸이면 이모지 때문에 지나친 만큼 바로잡는다. 글 칸이 따라온 뒤 부르고, 옮겼으면 true.
    @discardableResult
    public func fixPhraseCaret() -> Bool {
        guard let undo = rewriteUndo, undo.steps != undo.tail.count else { return false }
        let actual = client.contextBefore ?? ""
        guard !isBeforeTail(undo, actual: actual) else { return false }
        let extra = undo.steps - undo.tail.count
        let reached = String((undo.prefix + undo.head).dropLast(extra))
        if !actual.isEmpty, undoBase(undo, actual: actual) != nil {
            // 글의 처음을 넘는 이동은 통째로 무시된다.
            client.moveCaret(by: -undo.tail.count)
        } else if actual == reached || (!actual.isEmpty && !reached.isEmpty && (actual.hasSuffix(reached) || reached.hasSuffix(actual))) {
            client.moveCaret(by: extra)
        } else {
            return false
        }
        rewriteUndo?.steps = undo.tail.count
        lastKeyTime = now()
        return true
    }

    /// 마지막 rewrite를 되돌릴 수 있는지.
    public var canUndoRewrite: Bool {
        guard let undo = rewriteUndo else { return false }
        let actual = client.contextBefore ?? ""
        if !actual.isEmpty, undoBase(undo, actual: actual) != nil { return true }
        return isBeforeTail(undo, actual: actual)
    }

    /// 커서가 문구의 커서 자리에 그대로 있는지. 앞뒤 글을 함께 본다.
    private func isBeforeTail(_ undo: RewriteUndo, actual: String) -> Bool {
        guard !undo.tail.isEmpty, actual.hasSuffix(undo.head),
              limited(String(actual.dropLast(undo.head.count))) == undo.prefix else { return false }
        // 커서 뒤는 그 문단의 끝까지만 오고, 긴 줄은 잘려 온다(Safari는 100자).
        let line = undo.tail.prefix { !$0.isNewline }
        let after = (client.contextAfter ?? "").prefix { !$0.isNewline }
        if after.count >= 50, line.hasPrefix(after) { return true }
        // 문구에 줄바꿈이 더 있으면 이 줄은 문구의 글로 끝나야 한다.
        return line.count < undo.tail.count ? after == line : after.hasPrefix(line)
    }

    /// 되돌리기 전에 커서를 넣은 글의 끝으로 옮긴다. 옮겼으면 true. 글 칸이 따라온 뒤 `undoRewrite`를 부른다.
    @discardableResult
    public func moveToEndForUndo() -> Bool {
        guard let undo = rewriteUndo, isBeforeTail(undo, actual: client.contextBefore ?? "") else { return false }
        client.moveCaret(by: undo.steps)
        rewriteUndo?.tail = ""
        rewriteUndo?.steps = 0
        lastKeyTime = now()
        expected = limited(undo.prefix + undo.inserted)
        recent.append(expected)
        return true
    }

    /// 마지막 rewrite를 원래 글로 되돌린다. 선택은 다시 만들지 않는다.
    /// `verifiedBefore`는 커서를 뺐다 되돌리기 전에 `canUndoRewrite`였는지. 커서를 옮기면 마지막 문단만
    /// 주는 칸이 있어, 문구는 그때 확인했고 지금 문맥이 그 글의 끝부분이면 되돌린다.
    @discardableResult
    public func undoRewrite(verifiedBefore: Bool = false) -> Bool {
        guard let undo = rewriteUndo,
              let actual = client.contextBefore, !actual.isEmpty,
              undoBase(undo, actual: actual) != nil
                || (verifiedBefore && undo.isPhrase && (undo.prefix + undo.inserted).hasSuffix(actual))
        else { return false }
        applyRewrite(delete: undo.inserted.count, insert: undo.source,
                     result: undo.prefix + undo.source, before: actual)
        rewriteUndo = nil
        clearWord()
        lastConversion = nil
        deletedLine = nil
        press = nil
        autoSpace = false
        lastWasSpace = false
        correction = nil
        if let saved = undo.word, saved.layout == layout {
            units = saved.units
            syllable = saved.syllable
            tainted = saved.tainted
            previous = saved.previous
        }
        return true
    }

    /// 지금 문맥이 되돌리기 직전 앞부분과 맞으면 그 앞부분을, 아니면 nil.
    private func undoBase(_ undo: RewriteUndo, actual: String) -> String? {
        if actual.hasSuffix(undo.inserted) {
            let base = limited(String(actual.dropLast(undo.inserted.count)))
            return base == undo.prefix ? base : nil
        }
        // 문구는 보이는 끝부분만 같아서는 되돌리지 않는다. 문구 안으로 커서를 옮기면 남의 글자를 지운다.
        return !undo.isPhrase && undo.inserted.hasSuffix(actual) && undo.prefix.isEmpty ? "" : nil
    }

    /// 바꾸기 직전 단어 상태. 원문이 치던 단어로 끝나지 않으면 복원하지 않는다.
    private func savedWord(source: String) -> WordState? {
        let word = wordText
        if !word.isEmpty, !source.hasSuffix(word) { return nil }
        return wordState
    }

    private var wordState: WordState {
        WordState(units: units, syllable: syllable, tainted: tainted, previous: previous, layout: layout)
    }

    // MARK: - 추천

    /// 추천을 계산할 단어. 커서가 단어 중간이거나 추천할 수 없는 곳이면 nil.
    public var suggestionWord: Word? {
        let text = wordText
        guard suggestionsEnabled || correctionEnabled, !tainted, !isInsideWord else { return nil }
        if text.isEmpty, let last = expected.last, !last.isWhitespace { return nil }
        let first = units.first
        let automatic = layout == .english && first.map { $0.keys != $0.text && $0.keys == $0.text.lowercased() } ?? false
        return Word(text: text, keys: wordKeys, layout: layout, previous: previousWord, autoCapitalized: automatic,
                    context: text.isEmpty ? predictionContext : "")
    }

    /// 글 칸이 우리가 아는 것보다 긴 앞글을 주면 그만큼 더 본다.
    private var predictionContext: String {
        guard let actual = client.contextBefore, actual.count > expected.count, actual.hasSuffix(expected) else { return expected }
        return String(actual.suffix(Self.contextLimit))
    }

    /// 배경에서 계산한 교정을 받는다.
    public func setCorrection(_ replacement: String?, for word: Word) {
        correction = replacement.map { (word, $0) }
    }

    /// 지금 스페이스를 치면 단어가 바뀔 글.
    public var pendingReplacement: String? { replacement()?.text }

    /// 치고 있는 단어(화면에 보이는 그대로).
    public var currentWord: String { wordText }

    /// 친 그대로 확정하고 이번에는 바꾸지 않는다.
    public func keepTyped() {
        rewriteUndo = nil
        guard !wordText.isEmpty else { return }
        boundary(" ", replacing: false)
        autoSpace = true
    }

    /// 후보를 눌렀다. 치던 단어를 바꾸고(없으면 넣고) 띄어쓴다.
    public func accept(_ candidate: String) {
        rewriteUndo = nil
        let state = sync()
        deletedLine = nil
        press = nil
        let word = wordText
        if word.isEmpty {
            if let last = expected.last, !last.isWhitespace { return }
        } else {
            guard canRewrite(word, state) else { return }
            for _ in word { delete() }
        }
        let before = typedBefore(expected[...])
        insert(candidate)
        insert(" ")
        slide = nil
        lastConversion = nil
        lastWasSpace = false
        previous = layout
        clearWord()
        autoSpace = true
        onWord?(candidate)
        finishTyped(candidate, after: before)
        keyDone()
    }

    // MARK: - 지우기 키를 누른 채 밀기

    /// 지우기 키를 누른 순간의 지우기. 문맥이 있고 선택된 글이 없으면 무를 수 있게 기억한다.
    public func pressDelete(hasSelection: Bool = false) {
        rewriteUndo = nil
        // 고른 글이 있으면 그 글을 지우는 것이지 슬라이드 되돌리기가 아니다.
        if hasSelection { slide = nil }
        sync()
        let readable = !(client.contextBefore ?? "").isEmpty
        let snapshot = PressState(expected: expected, units: units, syllable: syllable, tainted: tainted,
                                  previous: previous, conversion: lastConversion, exceptions: exceptions, slide: currentSlide)
        backspace()
        press = readable && !hasSelection ? snapshot : nil
    }

    /// 누를 때의 지우기를 무를 수 있는지. 아니면 밀기를 하지 않는다.
    public var canSwipeDelete: Bool { press != nil }

    public func revertPressDelete() {
        guard let old = press else { return }
        press = nil
        var shared = 0
        for (mine, theirs) in zip(expected, old.expected) {
            if mine != theirs { break }
            shared += 1
        }
        for _ in 0..<(expected.count - shared) { delete() }
        if old.expected.count > shared { insert(String(old.expected.dropFirst(shared))) }
        units = old.units
        syllable = old.syllable
        tainted = old.tainted
        previous = old.previous
        lastConversion = old.conversion
        // 그 지우기가 변환 되돌리기였다면 예외와 학습도 돌려놓는다.
        if let done = old.conversion, exceptions != old.exceptions {
            exceptions = old.exceptions
            onExceptionRemoved?(done.original)
            onRetractWord?(done.original)
            onWord?(done.converted)
            replaceTyped(done.original, with: done.converted)
        }
        keyDone()
        if let word = old.slide {
            slide = word
            autoSpace = true
            slideToLearn = word.word
        }
    }

    /// 커서 앞에서 바로 앞 줄바꿈까지 지운다(줄바꿈은 남긴다). 줄 맨 앞이면 그 줄바꿈 하나만.
    /// 문맥이 없으면 하지 않고, 잘려 오면 읽힌 만큼만 지운다.
    public func deleteLine() {
        rewriteUndo = nil
        press = nil
        let state = sync()
        guard let actual = client.contextBefore, !actual.isEmpty else { return }
        let source: String
        switch state {
        case .current, .external: source = actual
        case .stale: source = expected
        case .unknown: return
        }
        let line = source.reversed().prefix { !$0.isNewline }.count
        let count = max(line, 1)
        let removed = String(source.suffix(count))
        for _ in 0..<count { delete() }
        clearWord()
        lastConversion = nil
        lastWasSpace = false
        autoSpace = false
        deletedLine = removed
        keyDone()
    }

    public func restoreDeletedLine() {
        sync()
        guard let removed = deletedLine else { return }
        deletedLine = nil
        insert(removed)
        clearWord()
        // 줄 중간처럼 다룬다.
        tainted = false
        keyDone()
    }

    /// 지우기를 오래 눌렀을 때: 뒤 공백과 앞 단어를 함께 지운다. 문맥이 없으면 한 글자만.
    public func deleteWord() {
        rewriteUndo = nil
        let state = sync()
        lastConversion = nil
        lastWasSpace = false
        autoSpace = false
        let spaces = expected.reversed().prefix { $0.isWhitespace }.count
        let letters = expected.dropLast(spaces).reversed().prefix { !$0.isWhitespace }.count
        let count = max(spaces + letters, 1)
        if count > 1, canRewrite(String(expected.suffix(count)), state) {
            for _ in 0..<count { delete() }
        } else {
            delete()
        }
        clearWord()
        keyDone()
    }

    private var isInsideWord: Bool {
        guard let next = client.contextAfter?.first else { return false }
        return next.isLetter || next.isNumber
    }

    private var previousWord: String? {
        let head = expected.dropLast(wordText.count)
        guard head.last?.isWhitespace == true else { return nil }
        let trimmed = head.reversed().drop { $0 == " " }
        guard let last = trimmed.first, !".?!\n".contains(last) else { return nil }
        let word = trimmed.prefix { !$0.isWhitespace }.reversed().filter { $0.isLetter || $0 == "'" }
        return word.isEmpty ? nil : String(word)
    }

    /// 스페이스를 치면 무엇으로 바뀌는가. 줄임말 > 사용자 단어 > 한/영 변환 > 교정.
    private func replacement() -> (text: String, converted: Bool)? {
        let word = wordText
        guard !word.isEmpty, !tainted, !isInsideWord, !isException(word) else { return nil }
        if shortcutsEnabled, let long = shortcuts[word], long != word { return (long, false) }
        if conversionEnabled {
            if layout == .english, let korean = userWordKeys[wordKeys] { return (korean, true) }
            if let converted = converter?(rawKeys, layout, previous), converted != word { return (converted, true) }
        }
        if correctionEnabled, let correction, correction.word.text == word, correction.word.layout == layout,
           correction.replacement != word {
            return (correction.replacement, false)
        }
        return nil
    }

    // MARK: - 바깥 변화

    /// 글 칸이 바뀌었다는 알림. 늦게 오거나 우리 입력 때문에 온 것은 넘어간다.
    public func textDidChange() {
        sync()
    }

    /// 커서 이동, 글 칸 전환 등.
    public func reset() {
        rewriteUndo = nil
        forget()
        expected = client.contextBefore ?? ""
        recent = []
        fieldReportsText = !expected.isEmpty
        lastKeyTime = -.infinity
    }

    // MARK: - 내부

    private func forget() {
        clearWord()
        lastTyped = nil
        previous = nil
        lastConversion = nil
        lastWasSpace = false
        autoSpace = false
        correction = nil
        deletedLine = nil
        press = nil
        slide = nil
        slideToLearn = nil
    }

    /// 글 칸의 문맥을 예상과 견준다. 외부 변경이면 기억을 버리고 글 칸에 맞춘다.
    @discardableResult
    private func sync() -> Context {
        let actual = client.contextBefore ?? ""
        let state = compare(actual)
        if !actual.isEmpty { fieldReportsText = true }
        switch state {
        case .external:
            forget()
            expected = actual
            recent = []
        case .current:
            // 글 칸이 더 긴 앞부분을 주기 시작하면 따라간다.
            if actual.count > expected.count { expected = actual }
        case .stale, .unknown:
            break
        }
        return state
    }

    /// 글 칸이 준 앞글이 우리가 아는 것과 어떤 사이인지. 아무것도 바꾸지 않는다.
    private func compare(_ actual: String) -> Context {
        if actual.isEmpty {
            if expected.isEmpty { return .current }
            // 줄을 지운 직후의 빈 문맥은 우리가 한 일이다.
            if deletedLine != nil { return .unknown }
            // 문맥을 주던 칸이 키 입력 뒤 한참 지나 비어 있으면 보내기 등으로 비워진 것이다.
            guard fieldReportsText, now() - lastKeyTime > Self.staleWindow else { return .unknown }
            return .external
        }
        if matches(actual, expected) { return .current }
        if now() - lastKeyTime <= Self.staleWindow, recent.contains(where: { matches(actual, $0) }) {
            return .stale
        }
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

    private func limited(_ text: String) -> String {
        text.count > Self.expectedLimit ? String(text.suffix(Self.expectedLimit)) : text
    }

    /// 여러 글자를 한꺼번에 바꿀 때 문맥과 늦게 온 문맥 목록을 맞춘다.
    private func applyRewrite(delete count: Int, insert text: String, result: String, before: String) {
        if count > 0 {
            for _ in 0..<count { client.deleteBackward() }
        }
        if !text.isEmpty { client.insertText(text) }
        let after = limited(result)
        let prior = limited(before)
        expected = after
        recent = prior == after ? [after] : [prior, after]
        keyDone()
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

    private func keyDone() {
        lastKeyTime = now()
        if let word = slideToLearn {
            slideToLearn = nil
            onWord?(word)
        }
    }

    private func prepareForKey() {
        rewriteUndo = nil
        sync()
        lastConversion = nil
        lastWasSpace = false
        autoSpace = false
        slide = nil
        deletedLine = nil
        press = nil
    }

    private func startWord() {
        // 글 칸의 단어 중간에서 시작하면 바꾸지 않는다.
        if let last = expected.last, !last.isWhitespace { tainted = true }
    }

    private func commit() {
        if !syllable.isEmpty {
            units.append(Unit(syllable))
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

    private func boundary(_ text: String, replacing: Bool = true) {
        rewriteUndo = nil
        lastConversion = nil
        lastWasSpace = false
        let state = sync()
        deletedLine = nil
        press = nil
        autoSpace = false
        slide = nil
        let word = wordText
        let learnable = !word.isEmpty && !tainted
        let before = typedBefore(expected.dropLast(word.count))
        var final = word
        if replacing, let result = replacement(), canRewrite(word, state) {
            for _ in word { delete() }
            // 줄바꿈이 전송인 앱을 위해 단어와 경계 글자는 따로 넣는다.
            insert(result.text)
            insert(text)
            lastConversion = Conversion(original: word, converted: result.text, trailing: text)
            previous = result.converted == (layout == .korean) ? .english : .korean
            final = result.text
        } else {
            insert(text)
            if !word.isEmpty { previous = layout }
        }
        clearWord()
        correction = nil
        if learnable {
            onWord?(final)
            finishTyped(final, after: before)
        } else if !word.isEmpty {
            lastTyped = nil
        }
        if ![" ", ","].contains(text) { lastTyped = nil }
        keyDone()
    }

    /// `head` 바로 앞이 이 키보드로 끝낸 단어면 그 단어. 사이에는 띄어쓰기와 쉼표만 있을 수 있다.
    private func typedBefore(_ head: Substring) -> String? {
        guard let lastTyped, head.last == " " else { return nil }
        let end = head.lastIndex { $0 != " " && $0 != "," }
        return end.map { head[...$0].hasSuffix(lastTyped) } == true ? lastTyped : nil
    }

    private func finishTyped(_ word: String, after before: String?) {
        if let before { onPair?(before, word) }
        pairedWith = before
        lastTyped = word
    }

    /// 되돌리기로 단어가 바뀌면 조합도 바꾼다.
    private func replaceTyped(_ old: String, with new: String) {
        if let pairedWith {
            onRetractPair?(pairedWith, old)
            onPair?(pairedWith, new)
        }
        if lastTyped != nil { lastTyped = new }
    }

    /// 자동 대문자 때문에 달라진 대소문자는 같은 단어로 본다.
    private func isException(_ word: String) -> Bool {
        exceptions.contains { $0.lowercased() == word.lowercased() }
    }
}

public typealias RewriteTarget = InputSession.RewriteTarget
