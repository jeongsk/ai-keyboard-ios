import Foundation
import Testing
@testable import KeyboardCore

@Suite struct ClipStoreTests {
    private final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_000_000) }
    private let clock = Clock()
    private let directory = FileManager.default.temporaryDirectory.appending(path: "clips-\(UUID().uuidString)")
    private var store: ClipStore { ClipStore(directory: directory, now: { [clock] in clock.now }) }
    private var raw: String { (try? String(contentsOf: directory.appending(path: "clips.json"), encoding: .utf8)) ?? "" }

    @Test func newestFirstAndCapped() throws {
        for i in 0..<12 { try store.add("글 \(i)") }
        #expect(try store.load().map(\.text) == (2..<12).reversed().map { "글 \($0)" })
        #expect(!raw.contains("글 1\""))
    }

    @Test func sameTextIsKeptOnceWithFreshTime() throws {
        try store.add("가"); try store.add("나")
        clock.now += 3000
        try store.add("가")
        clock.now += 1000
        #expect(try store.load().map(\.text) == ["가"])
    }

    @Test func expiredTextLeavesTheFile() throws {
        try store.add("먼저")
        clock.now += 1800
        try store.add("나중")
        clock.now += 1800
        #expect(try store.load().map(\.text) == ["나중"])
        #expect(!raw.contains("먼저"))
        clock.now += 1800
        #expect(try store.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "clips.json").path))
    }

    @Test func clockMovedBackExpires() throws {
        try store.add("글")
        clock.now -= 10
        #expect(try store.load().isEmpty)
    }

    @Test func removing() throws {
        try store.add("가"); let clips = try store.add("나")
        #expect(try store.remove(clips[0].id).map(\.text) == ["가"])
        #expect(!raw.contains("나"))
        try store.removeAll()
        try store.removeAll()
        #expect(raw.isEmpty)
    }

    @Test func rejections() {
        for text in ["1234", "123456", "12345678", " 123 456\n"] { #expect(ClipStore.rejection(text) == .looksLikeCode) }
        for text in ["123", "123456789", "12:30", "a1234", "010-1234-5678"] { #expect(ClipStore.rejection(text) == nil) }
        #expect(ClipStore.rejection(" \n") == .blank)
        #expect(ClipStore.rejection(String(repeating: "가", count: 2000)) == nil)
        #expect(ClipStore.rejection(String(repeating: "가", count: 2001)) == .tooLong)
    }

    @Test func rejectedTextIsNotWritten() throws {
        #expect(throws: ClipError.looksLikeCode) { try store.add("123456") }
        #expect(raw.isEmpty)
    }

    /// 잠긴 동안 담으려다 있던 글을 덮어쓰지 않는다.
    @Test func unreadableFileIsLeftAlone() throws {
        try store.add("글")
        let before = raw
        let locked = ClipStore(directory: directory, now: { [clock] in clock.now },
                               read: { _ in throw CocoaError(.fileReadNoPermission) })
        #expect(throws: ClipError.unreadable) { try locked.add("새 글") }
        #expect(raw == before)
    }

    @Test func damagedFileIsDropped() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: directory.appending(path: "clips.json"))
        #expect(try store.load().isEmpty)
        #expect(raw.isEmpty)
    }

    @Test func folderIsExcludedFromBackup() throws {
        try store.add("글")
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
