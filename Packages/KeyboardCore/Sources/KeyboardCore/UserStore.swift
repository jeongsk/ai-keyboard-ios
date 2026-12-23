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

/// App Group 안의 파일 두 개. 학습 단어는 따로 두며, 학습을 켜고 단어를 치기 전에는 파일이 없다.
/// 저장하는 것은 단어와 횟수뿐이다. 쓸 때마다 다시 읽어, 앱에서 지운 것이 되살아나지 않게 한다.
public struct UserStore: Sendable {
    public static let learnedLimit = 5000

    private let dictionaryURL: URL
    private let learnedURL: URL
    /// 저장하는 순간의 스위치 값.
    private let isLearningEnabled: @Sendable () -> Bool

    public init(directory: URL, isLearningEnabled: @escaping @Sendable () -> Bool) {
        dictionaryURL = directory.appending(path: "user-dictionary.json")
        learnedURL = directory.appending(path: "learned-words.json")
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
    }

    public func removeAllLearned() {
        try? FileManager.default.removeItem(at: learnedURL)
    }

    private func read<T: Decodable>(_ url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func write(_ value: some Encodable, to url: URL) {
        try? JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
