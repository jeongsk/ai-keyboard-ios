import Foundation
import Testing
@testable import KeyboardCore

struct BackupTests {
    private func pairs(_ list: [(String, String)]) -> LearnedPairs {
        var pairs = LearnedPairs()
        for (previous, word) in list { pairs.record(previous, word) }
        return pairs
    }

    private var sample: Backup {
        Backup(createdAt: Date(timeIntervalSince1970: 1_800_000_000), appVersion: "1.9.0",
               settings: ["haptics": .bool(false), "hapticStrength": .int(2), "theme": .string("navy")],
               dictionary: UserDictionary(words: ["안뇽", "코덱스"], shortcuts: ["ㅈㅅ": "죄송합니다"]),
               exceptions: ["gks"], phrases: [Phrase(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, title: "주소", text: "가짜시 1\n2층"),
                         Phrase(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, text: "😀")],
               learned: .init(words: ["오늘": 3], pairs: pairs([("오늘", "날씨")])))
    }

    private let nothing = Backup.Learned(words: [:], pairs: LearnedPairs())

    private func edited(_ change: (inout [String: Any]) -> Void) throws -> Data {
        var json = try #require(try JSONSerialization.jsonObject(with: sample.data()) as? [String: Any])
        change(&json)
        return try JSONSerialization.data(withJSONObject: json)
    }

    private func merge(_ backup: Backup, dictionary: UserDictionary = UserDictionary(), exceptions: [String] = [],
                       phrases: [Phrase] = [], learned: Backup.Learned? = nil) -> BackupMerge {
        BackupMerge(backup, dictionary: dictionary, exceptions: exceptions, phrases: phrases, learned: learned ?? nothing)
    }

    private func added(_ merge: BackupMerge) -> [Int] {
        [merge.addedWords, merge.addedShortcuts, merge.addedExceptions, merge.addedPhrases, merge.addedLearned, merge.addedPairs]
    }

    @Test func readsBackWhatItWrote() throws {
        #expect(try Backup.read(sample.data()) == sample)
        var plain = sample
        plain.learned = nil
        let data = try plain.data()
        #expect(try Backup.read(data) == plain)
        #expect(!String(decoding: data, as: UTF8.self).contains("오늘"))
    }

    /// 0과 1은 Bool로 바뀌어 읽히면 안 된다(간격 ‘짧게’·‘보통’).
    @Test func readsZeroAndOneAsNumbers() throws {
        var backup = sample
        backup.settings = ["short": .int(0), "medium": .int(1), "off": .bool(false), "on": .bool(true)]
        #expect(try Backup.read(backup.data()).settings == backup.settings)
    }

    @Test func rejectsOtherFiles() throws {
        #expect(throws: BackupError.notBackup) { try Backup.read(Data()) }
        #expect(throws: BackupError.notBackup) { try Backup.read(Data("{}".utf8)) }
        #expect(throws: BackupError.notBackup) { try Backup.read(edited { $0["format"] = "other" }) }
        #expect(throws: BackupError.newer) { try Backup.read(edited { $0["version"] = 2; $0["phrases"] = "모르는 모양" }) }
        #expect(throws: BackupError.damaged) { try Backup.read(edited { $0["version"] = 0 }) }
        #expect(throws: BackupError.damaged) { try Backup.read(edited { $0["phrases"] = nil }) }
    }

    @Test func rejectsPhrasesOverTheLimits() throws {
        func file(_ texts: [String]) throws -> Data {
            var backup = sample
            backup.phrases = texts.map { Phrase(text: $0) }
            return try backup.data()
        }
        #expect(throws: BackupError.damaged) { try Backup.read(file([" \n"])) }
        #expect(throws: BackupError.damaged) { try Backup.read(file([String(repeating: "가", count: 1001)])) }
        #expect(throws: BackupError.damaged) { try Backup.read(file((0...50).map { "\($0)" })) }
        #expect(try Backup.read(file(["가\r\n나"])).phrases[0].text == "가\n나")
    }

    @Test func restoresIntoAnEmptyApp() {
        let merge = merge(sample)
        #expect(merge.dictionary == sample.dictionary)
        #expect(merge.exceptions == ["gks"])
        #expect(merge.phrases == sample.phrases)
        #expect(merge.learned.words == ["오늘": 3])
        #expect(merge.learned.pairs.followers(of: "오늘") == ["날씨": 1])
        #expect(added(merge) == [2, 1, 1, 2, 1, 1])
    }

    @Test func keepsWhatIsThereAndCanRunTwice() {
        var changed = sample.phrases[0]
        changed.text = "새 주소"
        let first = merge(sample, dictionary: UserDictionary(words: ["안뇽", "내말"], shortcuts: ["ㅈㅅ": "잠시만요"]),
                          exceptions: ["dkssud"], phrases: [changed], learned: .init(words: ["오늘": 9], pairs: LearnedPairs()))
        #expect(first.dictionary.words == ["안뇽", "내말", "코덱스"])
        #expect(first.dictionary.shortcuts == ["ㅈㅅ": "잠시만요"])
        #expect(first.keptShortcuts == 1 && first.keptPhrases == 1 && first.addedPhrases == 1)
        #expect(first.phrases.map(\.text) == ["새 주소", "😀"])
        #expect(first.exceptions == ["dkssud", "gks"])
        #expect(first.learned.words == ["오늘": 9])

        let second = merge(sample, dictionary: first.dictionary, exceptions: first.exceptions, phrases: first.phrases, learned: first.learned)
        #expect(second.dictionary == first.dictionary && second.phrases == first.phrases)
        #expect(second.learned == first.learned && second.exceptions == first.exceptions)
        #expect(added(second) == [0, 0, 0, 0, 0, 0])
    }

    @Test func saysWhenPhrasesDoNotFit() {
        let now = (0..<49).map { Phrase(text: "\($0)") }
        #expect(!merge(sample, phrases: now).phrasesFit)
        #expect(merge(sample, phrases: Array(now.dropLast())).phrasesFit)
    }

    @Test func dropsBadLearnedValues() throws {
        let data = try edited {
            $0["learned"] = ["words": ["단어": Int.max, "a b": 3, "음수": -1],
                             "pairs": ["records": Int.max, "entries": ["좋은": ["아침": [Int.max, Int.max], "x1": [1, 0]], "1": ["가나": [1, 0]]]]]
        }
        let backup = try Backup.read(data)
        var learned = merge(backup).learned
        #expect(learned.words == ["단어": UserStore.countLimit])
        #expect(learned.pairs.count == 1)
        // 넘치지 않고 이어서 셀 수 있다.
        learned.pairs.record("좋은", "아침")
        #expect(learned.pairs.followers(of: "좋은") == ["아침": UserStore.countLimit + 1])
    }

    @Test func learnedLimitsHold() {
        var many = [String: Int]()
        var list = LearnedPairs()
        let letters = Array("가나다라마바사아자차카타파하거너더러머버")
        for a in letters { for b in letters { for c in letters { many["\(a)\(b)\(c)"] = 1 } } }
        for word in many.keys.sorted().prefix(4000) { list.record("앞말", word) }
        let now = Backup.Learned(words: ["자주": 5], pairs: { var p = LearnedPairs(); for w in many.keys.sorted().suffix(4000) { p.record("뒷말", w) }; return p }())
        var backup = sample
        backup.learned = .init(words: many, pairs: list)
        let result = merge(backup, learned: now)
        #expect(result.learned.words.count == UserStore.learnedLimit && result.learned.words["자주"] == 5)
        #expect(result.learned.pairs.count <= LearnedPairs.limit)
    }

    @Test func unreadableFilesAreNotAnEmptyBackup() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = UserStore(directory: directory) { true }
        #expect(try store.loadForBackup().dictionary == UserDictionary())
        try store.restore(sample.dictionary)
        try store.restore(#require(sample.learned))
        #expect(try store.loadForBackup().dictionary == sample.dictionary)
        #expect(store.learned == ["오늘": 3] && store.pairs.count == 1)
        for name in ["user-dictionary.json", "learned-words.json", "learned-pairs.json"] {
            let file = directory.appending(path: name)
            let before = try Data(contentsOf: file)
            try Data("{".utf8).write(to: file)
            #expect(throws: (any Error).self) { try store.loadForBackup() }
            try before.write(to: file)
        }
    }
}
