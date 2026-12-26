import Foundation

/// 직접 넣은 단어와 줄임말.
public struct UserDictionary: Codable, Equatable, Sendable {
    public var words: [String] = []
    public var shortcuts: [String: String] = [:]
    public init(words: [String] = [], shortcuts: [String: String] = [:]) {
        self.words = words
        self.shortcuts = shortcuts
    }
}

/// App Group 안의 파일 셋. 학습 단어와 단어 조합은 따로 두며, 학습을 켜고 단어를 치기 전에는 파일이 없다.
/// 저장하는 것은 단어와 횟수, 이어 쓴 두 단어와 횟수뿐이다. 쓸 때마다 다시 읽어, 앱에서 지운 것이 되살아나지 않게 한다.
public struct UserStore: Sendable {
    public static let learnedLimit = 5000

    private let dictionaryURL: URL
    private let learnedURL: URL
    private let pairsURL: URL
    /// 저장하는 순간의 스위치 값.
    private let isLearningEnabled: @Sendable () -> Bool

    public init(directory: URL, isLearningEnabled: @escaping @Sendable () -> Bool) {
        dictionaryURL = directory.appending(path: "user-dictionary.json")
        learnedURL = directory.appending(path: "learned-words.json")
        pairsURL = directory.appending(path: "learned-pairs.json")
        self.isLearningEnabled = isLearningEnabled
    }

    public var dictionary: UserDictionary { read(dictionaryURL) ?? UserDictionary() }

    public func save(_ dictionary: UserDictionary) { write(dictionary, to: dictionaryURL) }

    public var learned: [String: Int] { read(learnedURL) ?? [:] }

    /// 글자만으로 된 2~30글자. 숫자·기호·@가 섞이면 저장하지 않는다.
    public static func isLearnable(_ word: String) -> Bool {
        (2...30).contains(word.count) && word.allSatisfy(\.isLetter)
    }

    public func record(_ word: String) {
        guard isLearningEnabled(), Self.isLearnable(word) else { return }
        var learned = learned
        learned[word, default: 0] += 1
        while learned.count > Self.learnedLimit,
              let least = learned.filter({ $0.key != word }).min(by: { $0.value < $1.value })?.key {
            learned[least] = nil
        }
        write(learned, to: learnedURL)
    }

    /// 되돌린 단어의 횟수를 하나 뺀다.
    public func retract(_ word: String) {
        guard isLearningEnabled() else { return }
        var learned = learned
        guard let count = learned[word] else { return }
        learned[word] = count > 1 ? count - 1 : nil
        write(learned, to: learnedURL)
    }

    public func removeLearned(_ word: String) {
        var learned = learned
        learned[word] = nil
        write(learned, to: learnedURL)
        var pairs = pairs
        pairs.remove(containing: word)
        write(pairs, to: pairsURL)
    }

    public func removeAllLearned() {
        try? FileManager.default.removeItem(at: learnedURL)
        try? FileManager.default.removeItem(at: pairsURL)
    }

    // MARK: 이어 쓴 단어 조합

    public var pairs: LearnedPairs { read(pairsURL) ?? LearnedPairs() }

    public func recordPair(_ previous: String, _ word: String) {
        guard isLearningEnabled(), Self.isLearnable(previous), Self.isLearnable(word) else { return }
        var pairs = pairs
        pairs.record(previous, word)
        write(pairs, to: pairsURL)
    }

    public func retractPair(_ previous: String, _ word: String) {
        guard isLearningEnabled() else { return }
        var pairs = pairs
        pairs.retract(previous, word)
        write(pairs, to: pairsURL)
    }

    // MARK: 백업

    /// 파일이 없으면 빈 값. 있는데 읽지 못하면 던져, 비어 있는 것으로 잘못 알고 백업하거나 덮어쓰지 않게 한다.
    public func loadForBackup() throws -> (dictionary: UserDictionary, learned: Backup.Learned) {
        (try strict(dictionaryURL) ?? UserDictionary(),
         Backup.Learned(words: try strict(learnedURL) ?? [:], pairs: try strict(pairsURL) ?? LearnedPairs()))
    }

    public func restore(_ dictionary: UserDictionary) throws {
        try JSONEncoder().encode(dictionary).write(to: dictionaryURL, options: .atomic)
    }

    public func restore(_ learned: Backup.Learned) throws {
        try JSONEncoder().encode(learned.words).write(to: learnedURL, options: .atomic)
        try JSONEncoder().encode(learned.pairs).write(to: pairsURL, options: .atomic)
    }

    /// 횟수는 더하지 않고 큰 쪽을 쓴다. 한도를 넘으면 자주 쓴 것을 남긴다.
    static func merged(_ now: [String: Int], _ old: [String: Int]) -> [String: Int] {
        let valid = old.filter { isLearnable($0.key) && $0.value > 0 }.mapValues { min($0, countLimit) }
        let all = now.merging(valid, uniquingKeysWith: max)
        guard all.count > learnedLimit else { return all }
        let order = all.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        return Dictionary(uniqueKeysWithValues: order.prefix(learnedLimit).map { ($0.key, $0.value) })
    }

    /// 백업 파일의 횟수가 너무 커서 더하다 넘치지 않게 한다.
    static let countLimit = 1_000_000

    private func strict<T: Decodable>(_ url: URL) throws -> T? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func read<T: Decodable>(_ url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func write(_ value: some Encodable, to url: URL) {
        try? JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
