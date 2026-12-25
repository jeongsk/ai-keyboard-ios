import Foundation

/// 담아 둔 글 하나.
public struct Clip: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let savedAt: Date
}

/// 담거나 읽지 못한 이유. 글은 담지 않는다.
public enum ClipError: Error, Equatable, Sendable {
    /// 잠김, 권한처럼 지금은 읽을 수 없다. 파일은 그대로 둔다.
    case unreadable
    case writeFailed
    case blank
    case tooLong
    /// 숫자만 4~8자리라 인증번호일 수 있다.
    case looksLikeCode
}

/// 사용자가 담은 글을 키보드 안의 파일에 잠깐 둔다. 앱과 나누지 않는다.
public struct ClipStore: Sendable {
    public static let maxCount = 10
    public static let maxLength = 2000
    public static let lifetime: TimeInterval = 60 * 60

    /// 이 폴더째 백업에서 뺀다. 파일은 쓸 때마다 새로 생겨 표시가 사라지기 때문이다.
    private let directory: URL
    private let now: @Sendable () -> Date
    private let read: @Sendable (URL) throws -> Data
    private var file: URL { directory.appending(path: "clips.json") }

    /// `directory`는 이 저장소만 쓰는 폴더여야 한다. `now`와 `read`는 시험에서 바꿔 끼운다.
    public init(directory: URL, now: @escaping @Sendable () -> Date = { Date() },
                read: @escaping @Sendable (URL) throws -> Data = { try Data(contentsOf: $0) }) {
        self.directory = directory
        self.now = now
        self.read = read
    }

    /// 아직 시간이 남은 글. 최근 것이 앞에 온다. 지난 글은 파일에서도 지운다.
    public func load() throws(ClipError) -> [Clip] {
        let data: Data
        do {
            data = try read(file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        } catch {
            throw .unreadable
        }
        // 한 시간짜리 글이라 깨진 파일은 살리지 않고 지운다.
        guard let saved = try? JSONDecoder().decode([Clip].self, from: data) else {
            try removeAll()
            return []
        }
        let live = saved.filter { remaining($0) > 0 }
        if live.count != saved.count { try write(live) }
        return live
    }

    /// 남은 시간. 시계를 뒤로 돌려 앞날에 담은 것이 된 글은 끝난 것으로 본다.
    public func remaining(_ clip: Clip) -> TimeInterval {
        let age = now().timeIntervalSince(clip.savedAt)
        return age < 0 ? 0 : max(0, Self.lifetime - age)
    }

    /// 맨 앞에 담는다. 같은 글은 하나만 남기고, 넘치면 오래된 것부터 버린다.
    @discardableResult
    public func add(_ text: String) throws(ClipError) -> [Clip] {
        // 넣은 글을 Character 수로 지우므로 줄바꿈을 한 가지로 맞춘다.
        let text = PhraseStore.normalized(text)
        if let reason = Self.rejection(text) { throw reason }
        let others = try load().filter { $0.text != text }
        let next = Array(([Clip(id: UUID(), text: text, savedAt: now())] + others).prefix(Self.maxCount))
        try write(next)
        return next
    }

    @discardableResult
    public func remove(_ id: UUID) throws(ClipError) -> [Clip] {
        let next = try load().filter { $0.id != id }
        try write(next)
        return next
    }

    public func removeAll() throws(ClipError) {
        do {
            try FileManager.default.removeItem(at: file)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            throw .writeFailed
        }
    }

    /// 담지 않을 이유. 비밀번호는 확실히 가려낼 수 없어 여기서 거르지 못한다.
    public static func rejection(_ text: String) -> ClipError? {
        guard text.contains(where: { !$0.isWhitespace }) else { return .blank }
        guard text.count <= maxLength else { return .tooLong }
        // "123 456"처럼 띄어 쓴 것도 본다.
        let compact = text.filter { !$0.isWhitespace }
        if (4...8).contains(compact.count), compact.allSatisfy(\.isNumber) { return .looksLikeCode }
        return nil
    }

    private func write(_ clips: [Clip]) throws(ClipError) {
        guard !clips.isEmpty else { return try removeAll() }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var folder = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            try JSONEncoder().encode(clips).write(to: file, options: Self.writeOptions)
        } catch {
            throw .writeFailed
        }
    }

    /// macOS(`swift test`)는 파일 보호를 지원하지 않아 쓰기가 실패한다.
    private static var writeOptions: Data.WritingOptions {
        #if os(iOS)
        [.atomic, .completeFileProtection]
        #else
        [.atomic]
        #endif
    }
}
