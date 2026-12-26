import CoreText
import Foundation
import Testing
@testable import KeyboardCore

private final class Field: TextClient {
    var text = ""
    func insertText(_ s: String) { text += s }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
    var contextBefore: String? { text }
    var contextAfter: String? { "" }
}

@MainActor
struct EmojiTests {
    /// 합쳐진 이모지, 국기, 변형 선택자, 키캡.
    nonisolated static let samples = ["😀", "👨‍👩‍👧‍👦", "🇰🇷", "❤️", "1️⃣", "🏴󠁧󠁢󠁥󠁮󠁧󠁿"]

    @Test(arguments: samples)
    func emojiAfterHangulThenDelete(_ emoji: String) {
        let field = Field()
        let session = InputSession(client: field)
        session.layout = .korean
        for key in "dkssud" { session.type(letter: key) }
        session.type(symbol: emoji)
        #expect(field.text == "안녕" + emoji)
        session.backspace()
        #expect(field.text == "안녕")
        // 이모지 뒤에 친 한글은 새 글자로 조합한다.
        session.type(symbol: emoji)
        for key in "rk" { session.type(letter: key) }
        #expect(field.text == "안녕" + emoji + "가")
    }

    @Test func emojiAfterConversionKeepsConvertedWord() {
        let field = Field()
        let session = InputSession(client: field)
        session.layout = .english
        session.converter = { keys, _, _ in keys == "dkssud" ? "안녕" : nil }
        for key in "dkssud" { session.type(letter: key) }
        session.space()
        session.type(symbol: "👨‍👩‍👧‍👦")
        #expect(field.text == "안녕 👨‍👩‍👧‍👦")
        // 이모지를 지운다. 앞 단어의 변환을 되돌리면 안 된다.
        session.backspace()
        #expect(field.text == "안녕 ")
    }

    @Test func searchFindsKoreanAndEnglish() {
        let search = EmojiSearch()
        for (query, emoji) in [("생일", "🎂"), ("커피", "☕"), ("따봉", "👍"), ("Birthday", "🎂"), ("한국", "🇰🇷"), ("대한민국", "🇰🇷"),
                               ("ㅠㅠ", "😭"), ("zzz", "💤"), ("heart", "❤️"), ("하트", "❤️"), ("치킨", "🍗")] {
            #expect(search.find(query).first == emoji, "\(query)")
        }
        // 조합 중인 글자와 두 낱말.
        #expect(search.find("생이").first == "🎂")
        #expect(search.find("빨간 하트").contains("❤️"))
        #expect(search.find("우는 얼굴").first == "😢")
        #expect(search.find(" ").isEmpty)
        #expect(search.find("없는말임").isEmpty)
        #expect(search.find("얼굴", limit: 5).count == 5)
        // 한글 키가 같은 영어 낱말과 섞이지 않는다(개 = ro).
        #expect(!search.find("ro").contains("🐕"))
    }

    @Test func everyEmojiCanBeSearched() {
        let listed = EmojiWords.table.split(separator: "\n").map { $0.split(separator: "|", omittingEmptySubsequences: false) }
        #expect(listed.map { String($0[0]) } == EmojiCatalog.groups.flatMap(\.emoji))
        #expect(listed.allSatisfy { !$0[1].isEmpty && !$0[2].isEmpty })
    }

    @Test func hintsOnlyForClearWords() {
        for (word, emoji) in [("생일", "🎂"), ("생일이", "🎂"), ("축하해요", "🎉"), ("생일축하해", "🎉"), ("고마워", "🙏"), ("ㅋㅋㅋ", "😂"),
                              ("ㅠㅠ", "😭"), ("커피를", "☕"), ("Thanks", "🙏")] {
            #expect(EmojiHint.emoji(for: word) == emoji, "\(word)")
        }
        for word in ["", "ㅋ", "감사팀", "생일날짜", "판다", "눈", "배", "차", "사과", "병원", "장례식", "죄송하지만", "the", "ㅋㅎ", "hi", "cat", "바이"] {
            #expect(EmojiHint.emoji(for: word) == nil, "\(word)")
        }
    }

    /// 변형 선택자가 빠지면 글자 모양으로 보이고 검색 결과에 두 번 나온다.
    @Test func hintsAreInCatalog() {
        #expect(EmojiHint.all.subtracting(EmojiCatalog.groups.flatMap(\.emoji)).isEmpty)
    }

    @Test func recentPutsLatestFirstWithoutDuplicates() {
        #expect(EmojiCatalog.recent(adding: "b", to: ["a", "b", "c"]) == ["b", "a", "c"])
        let full = (0..<EmojiCatalog.recentLimit).map(String.init)
        let result = EmojiCatalog.recent(adding: "x", to: full)
        #expect(result.count == EmojiCatalog.recentLimit)
        #expect(result.first == "x")
    }

    @Test func catalogHasUniqueSingleCharacters() {
        let all = EmojiCatalog.groups.flatMap(\.emoji)
        #expect(all.count > 1500)
        #expect(Set(all).count == all.count)
        #expect(all.allSatisfy { $0.count == 1 })
        #expect(EmojiCatalog.groups.allSatisfy { !$0.emoji.isEmpty })
    }

    /// 글꼴에 없는 이모지는 여러 조각이나 네모로 보인다.
    @Test func everyEmojiIsOneGlyph() {
        let font = CTFontCreateWithName("AppleColorEmoji" as CFString, 20, nil)
        let broken = EmojiCatalog.groups.flatMap(\.emoji).filter { emoji in
            let text = NSAttributedString(string: emoji, attributes: [.init(kCTFontAttributeName as String): font])
            let runs = CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text)) as! [CTRun]
            var glyph = CGGlyph(0)
            guard runs.count == 1, CTRunGetGlyphCount(runs[0]) >= 1 else { return true }
            CTRunGetGlyphs(runs[0], CFRange(location: 0, length: 1), &glyph)
            return glyph == 0 || CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text), nil, nil, nil) > 32
        }
        #expect(broken.isEmpty)
    }
}
