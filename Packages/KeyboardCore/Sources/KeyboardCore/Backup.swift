import Foundation

/// 백업 파일을 읽지 못한 이유. 파일에 든 글은 담지 않는다.
public enum BackupError: Error, Equatable, Sendable {
    /// 이 앱의 백업이 아니다.
    case notBackup
    /// 더 새로운 앱에서 만들었다.
    case newer
    /// 백업이지만 값이 빠졌거나 잘못됐다.
    case damaged
}

/// 백업 파일 하나. API 키, 담아 둔 글, 사용량은 넣지 않는다.
public struct Backup: Codable, Equatable, Sendable {
    public static let format = "ai-keyboard-backup"
    public static let version = 1

    /// 설정 값. 어떤 이름과 값을 받을지는 앱이 정한다.
    public enum Value: Codable, Equatable, Sendable {
        case bool(Bool), int(Int), string(String)

        public init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(Bool.self) {
                self = .bool(value)
            } else if let value = try? container.decode(Int.self) {
                self = .int(value)
            } else {
                self = .string(try container.decode(String.self))
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .bool(let value): try container.encode(value)
            case .int(let value): try container.encode(value)
            case .string(let value): try container.encode(value)
            }
        }
    }

    /// 자주 쓰는 단어와 이어 쓴 조합. 쓴 내용을 짐작할 수 있어 사용자가 고른 때만 넣는다.
    public struct Learned: Codable, Equatable, Sendable {
        public var words: [String: Int]
        public var pairs: LearnedPairs

        public init(words: [String: Int], pairs: LearnedPairs) {
            self.words = words
            self.pairs = pairs
        }
    }

    private var format = Self.format
    private var version = Self.version
    public var createdAt: Date
    public var appVersion: String
    public var settings: [String: Value]
    public var dictionary: UserDictionary
    public var exceptions: [String]
    public var phrases: [Phrase]
    public var learned: Learned?

    public init(createdAt: Date, appVersion: String, settings: [String: Value], dictionary: UserDictionary,
                exceptions: [String], phrases: [Phrase], learned: Learned?) {
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.settings = settings
        self.dictionary = dictionary
        self.exceptions = exceptions
        self.phrases = phrases
        self.learned = learned
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// 파일은 다른 곳에서 고쳤을 수 있다. 쓰기 전에 모두 확인한다.
    public static func read(_ data: Data) throws(BackupError) -> Backup {
        struct Header: Decodable {
            var format: String
            var version: Int
        }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == format else { throw .notBackup }
        guard header.version <= version else { throw .newer }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard header.version == version, var backup = try? decoder.decode(Backup.self, from: data) else { throw .damaged }
        guard backup.phrases.count <= PhraseStore.maxCount else { throw .damaged }
        for index in backup.phrases.indices {
            let text = PhraseStore.normalized(backup.phrases[index].text)
            guard text.contains(where: { !$0.isWhitespace }), text.count <= PhraseStore.maxLength else { throw .damaged }
            backup.phrases[index].text = text
        }
        return backup
    }
}

/// 백업을 지금 있는 것에 합친 결과. 지금 있는 것은 지우거나 바꾸지 않으므로 같은 파일을 두 번 가져와도 같다.
public struct BackupMerge: Equatable, Sendable {
    public private(set) var dictionary: UserDictionary
    public private(set) var addedWords = 0
    public private(set) var addedShortcuts = 0
    /// 줄임말은 같은데 풀어 쓴 글이 달라 지금 것을 둔 개수.
    public private(set) var keptShortcuts = 0
    public private(set) var exceptions: [String]
    public private(set) var addedExceptions = 0
    /// 한도를 넘을 수 있다. 그때는 넣지 않는다.
    public private(set) var phrases: [Phrase]
    public private(set) var addedPhrases = 0
    /// 백업한 뒤 고친 문구라 지금 것을 둔 개수.
    public private(set) var keptPhrases = 0
    public private(set) var learned: Backup.Learned
    public private(set) var addedLearned = 0
    public private(set) var addedPairs = 0

    public var phrasesFit: Bool { phrases.count <= PhraseStore.maxCount }

    public init(_ backup: Backup, dictionary: UserDictionary, exceptions: [String], phrases: [Phrase], learned: Backup.Learned) {
        self.dictionary = dictionary
        self.exceptions = exceptions
        self.phrases = phrases
        self.learned = learned

        for word in Self.clean(backup.dictionary.words) where !self.dictionary.words.contains(word) {
            self.dictionary.words.append(word)
            addedWords += 1
        }
        // 앞뒤 빈칸을 떼면 같아지는 줄임말이 있어도 결과가 늘 같도록 차례를 정한다.
        for (raw, long) in backup.dictionary.shortcuts.sorted(by: { $0.key < $1.key }) {
            let short = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !short.isEmpty, !long.isEmpty else { continue }
            if let now = self.dictionary.shortcuts[short] {
                if now != long { keptShortcuts += 1 }
            } else {
                self.dictionary.shortcuts[short] = long
                addedShortcuts += 1
            }
        }
        for word in Self.clean(backup.exceptions) where !self.exceptions.contains(word) {
            self.exceptions.append(word)
            addedExceptions += 1
        }
        for phrase in backup.phrases {
            if self.phrases.contains(where: { $0.title == phrase.title && $0.text == phrase.text }) { continue }
            if self.phrases.contains(where: { $0.id == phrase.id }) {
                keptPhrases += 1
            } else {
                self.phrases.append(phrase)
                addedPhrases += 1
            }
        }
        if let old = backup.learned {
            let (words, pairs) = (learned.words, learned.pairs)
            self.learned.words = UserStore.merged(words, old.words)
            self.learned.pairs.merge(old.pairs)
            addedLearned = self.learned.words.keys.count { words[$0] == nil }
            addedPairs = self.learned.pairs.newPairs(since: pairs)
        }
    }

    private static func clean(_ words: [String]) -> [String] {
        words.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
