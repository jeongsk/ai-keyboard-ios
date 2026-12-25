import Foundation

/// 자주 쓰는 문구 하나. 배열 차례가 목록 차례다.
public struct Phrase: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    /// 비어 있을 수 있다.
    public var title: String
    public var text: String

    public init(id: UUID = UUID(), title: String = "", text: String) {
        self.id = id
        self.title = title
        self.text = text
    }

    /// 목록에 보이는 내용 첫 줄. 앞의 빈 줄은 건너뛴다.
    public var firstLine: String {
        text.split(whereSeparator: \.isNewline)
            .first { $0.contains { !$0.isWhitespace } }
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    }
}

/// 문구를 다루지 못한 이유. 사용자가 쓴 글은 담지 않는다.
public enum PhraseError: Error, Equatable, Sendable {
    /// 잠김, 권한, 공유 폴더 없음처럼 지금은 읽을 수 없다. 파일은 멀쩡할 수 있다.
    case unreadable
    /// 읽었지만 해석하지 못했다.
    case damaged
    case tooMany
    case tooLong
    case blank
    case writeFailed
}

/// 문구를 파일 하나에 둔다. 쓰는 쪽은 앱뿐이고 키보드는 읽기만 한다.
public struct PhraseStore: Sendable {
    public static let maxCount = 50
    public static let maxLength = 1000

    private static let fileName = "phrases.json"
    private static let damagedPrefix = "phrases-damaged-"

    private let directory: URL?
    private let read: @Sendable (URL) throws -> Data

    /// `directory`가 nil이면(공유 폴더 없음) 읽지 못한다. `read`는 시험에서 바꿔 끼운다.
    public init(directory: URL?, read: @escaping @Sendable (URL) throws -> Data = { try Data(contentsOf: $0) }) {
        self.directory = directory
        self.read = read
    }

    /// 파일이 없으면 빈 목록. 읽지 못하면 `.unreadable`이나 `.damaged`를 던진다.
    public func load() throws(PhraseError) -> [Phrase] {
        guard let directory else { throw .unreadable }
        let data: Data
        do {
            data = try read(directory.appending(path: Self.fileName))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        } catch {
            throw .unreadable
        }
        do {
            return try JSONDecoder().decode([Phrase].self, from: data)
        } catch {
            throw .damaged
        }
    }

    /// 지금 파일을 읽을 수 있을 때만 쓴다. 한도를 넘으면 자르지 않고 던진다. 저장한 목록을 돌려준다.
    @discardableResult
    public func save(_ phrases: [Phrase]) throws(PhraseError) -> [Phrase] {
        _ = try load()
        guard let directory else { throw .unreadable }
        guard phrases.count <= Self.maxCount else { throw .tooMany }
        // 넣은 글을 Character 수로 지우므로 줄바꿈을 한 가지로 맞춘다.
        let normalized = phrases.map {
            Phrase(id: $0.id, title: $0.title, text: Self.normalized($0.text))
        }
        for phrase in normalized {
            guard phrase.text.contains(where: { !$0.isWhitespace }) else { throw .blank }
            guard phrase.text.count <= Self.maxLength else { throw .tooLong }
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // atomic은 새 파일을 만들므로 보호 수준을 매번 정한다.
            try JSONEncoder().encode(normalized)
                .write(to: directory.appending(path: Self.fileName), options: Self.writeOptions)
        } catch {
            throw .writeFailed
        }
        return normalized
    }

    /// macOS(`swift test`)는 파일 보호를 지원하지 않아 쓰기가 실패한다.
    private static var writeOptions: Data.WritingOptions {
        #if os(iOS)
        [.atomic, .completeFileProtection]
        #else
        [.atomic]
        #endif
    }

    public static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
    }

    /// 깨진 파일을 다른 이름으로 남기고 빈 목록으로 다시 시작한다.
    public func startOver() throws(PhraseError) {
        do {
            _ = try load()
            return
        } catch {
            guard error == .damaged else { throw error }
        }
        guard let directory else { throw .unreadable }
        let file = directory.appending(path: Self.fileName)
        do {
            // 옮기기 전에 보호를 건다. 어느 쪽이 실패해도 원래 파일은 그 자리에 남는다.
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: file.path)
            #endif
            try FileManager.default.moveItem(at: file, to: directory.appending(path: "\(Self.damagedPrefix)\(UUID().uuidString).json"))
        } catch {
            throw .writeFailed
        }
    }

    /// 다시 시작하며 남긴 파일이 있는지.
    public var hasDamagedFiles: Bool { !damagedFiles.isEmpty }

    private var damagedFiles: [URL] {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.lastPathComponent.hasPrefix(Self.damagedPrefix) }
    }

    #if DEBUG
    /// 시험용: 문구와 남은 파일을 모두 지운다.
    public func removeAll() {
        guard let directory else { return }
        for file in damagedFiles + [directory.appending(path: Self.fileName)] {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// 시험용: 해석할 수 없는 파일을 만든다.
    public func writeDamaged() {
        guard let directory else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data("{".utf8).write(to: directory.appending(path: Self.fileName), options: Self.writeOptions)
    }
    #endif
}
