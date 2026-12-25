import Foundation
import Testing
@testable import KeyboardCore

struct PhraseStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "phrases-\(UUID().uuidString)")
    private var store: PhraseStore { PhraseStore(directory: directory) }
    private var file: URL { directory.appending(path: "phrases.json") }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    @Test func missingFileIsEmpty() throws {
        #expect(try store.load() == [])
        #expect(!store.hasDamagedFiles)
    }

    @Test func savesInOrderAndNormalizesLineEndings() throws {
        let list = [Phrase(title: "둘", text: "가\r\n나"), Phrase(text: "😀 다")]
        let saved = try store.save(list)
        #expect(saved.map(\.text) == ["가\n나", "😀 다"])
        #expect(try store.load() == saved)
        #expect(try store.load().map(\.id) == list.map(\.id))
    }

    @Test func limitsAreErrorsNotTruncation() throws {
        try store.save([Phrase(text: "원래")])
        let before = try Data(contentsOf: file)
        #expect(throws: PhraseError.tooMany) { try store.save((0...50).map { Phrase(text: "\($0)") }) }
        #expect(throws: PhraseError.tooLong) { try store.save([Phrase(text: String(repeating: "가", count: 1001))]) }
        #expect(throws: PhraseError.blank) { try store.save([Phrase(title: "제목", text: " \n ")]) }
        #expect(try Data(contentsOf: file) == before)
        try store.save((0..<50).map { _ in Phrase(text: String(repeating: "가", count: 1000)) })
        #expect(try store.load().count == 50)
    }

    @Test func otherReadErrorsAreNotAnEmptyList() throws {
        try store.save([Phrase(text: "원래")])
        let before = try Data(contentsOf: file)
        let locked = PhraseStore(directory: directory) { _ in throw CocoaError(.fileReadNoPermission) }
        #expect(throws: PhraseError.unreadable) { try locked.load() }
        #expect(throws: PhraseError.unreadable) { try locked.save([Phrase(text: "새 글")]) }
        #expect(throws: PhraseError.unreadable) { try locked.save([]) }
        #expect(throws: PhraseError.unreadable) { try locked.startOver() }
        #expect(try Data(contentsOf: file) == before)
        #expect(names() == ["phrases.json"])
    }

    @Test func noSharedFolderIsUnreadable() {
        let none = PhraseStore(directory: nil)
        #expect(throws: PhraseError.unreadable) { try none.load() }
        #expect(throws: PhraseError.unreadable) { try none.save([]) }
    }

    @Test func damagedFileIsNotOverwritten() throws {
        try write("{깨짐")
        let before = try Data(contentsOf: file)
        #expect(throws: PhraseError.damaged) { try store.load() }
        #expect(throws: PhraseError.damaged) { try store.save([Phrase(text: "새 글")]) }
        #expect(try Data(contentsOf: file) == before)
    }

    @Test func startOverKeepsOriginalBytes() throws {
        for round in 1...2 {
            try write("{깨짐 \(round)")
            try store.startOver()
            #expect(try store.load() == [])
        }
        #expect(store.hasDamagedFiles)
        let kept = try names().map { try String(contentsOf: directory.appending(path: $0), encoding: .utf8) }
        #expect(kept.sorted() == ["{깨짐 1", "{깨짐 2"])
        #expect(names().allSatisfy { $0.hasPrefix("phrases-damaged-") && $0.hasSuffix(".json") })
    }

    @Test func startOverDoesNothingToGoodFile() throws {
        try store.save([Phrase(text: "원래")])
        try store.startOver()
        #expect(try store.load().map(\.text) == ["원래"])
        #expect(!store.hasDamagedFiles)
    }

    @Test func firstLineSkipsBlankLines() {
        #expect(Phrase(text: "\n  \n 첫 줄 \n둘").firstLine == "첫 줄")
    }
}
