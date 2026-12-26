import Foundation
import Testing
@testable import KeyboardCore

struct PhraseDateTests {
    private let seoul = TimeZone(identifier: "Asia/Seoul")!

    private func date(_ text: String) -> Date { try! Date(text + "+09:00", strategy: .iso8601) }

    private func fill(_ text: String, _ at: String) -> String { PhraseDate.fill(text, at: date(at), timeZone: seoul) }

    @Test func fillsDateAndTime() {
        #expect(fill("{오늘} {지금}에 출발합니다", "2026-12-26T15:05:59") == "12월 26일 오후 3:05에 출발합니다")
        #expect(fill("{오늘}\n{오늘}", "2027-01-02T09:00:00") == "1월 2일\n1월 2일")
    }

    @Test func noonAndMidnight() {
        #expect(fill("{지금}", "2026-12-26T00:07:00") == "오전 12:07")
        #expect(fill("{지금}", "2026-12-26T11:59:00") == "오전 11:59")
        #expect(fill("{지금}", "2026-12-26T12:30:00") == "오후 12:30")
        #expect(fill("{지금}", "2026-12-26T23:10:00") == "오후 11:10")
    }

    @Test func usesTheTimeZone() {
        let at = date("2026-12-27T08:00:00")
        #expect(PhraseDate.fill("{오늘}", at: at, timeZone: seoul) == "12월 27일")
        #expect(PhraseDate.fill("{오늘}", at: at, timeZone: TimeZone(identifier: "America/New_York")!) == "12월 26일")
    }

    @Test func leavesOtherTextAlone() {
        for text in ["오늘 지금", "{ 오늘 }", "{내일}", "{오늘", "{{}}", ""] { #expect(fill(text, "2026-12-26T15:05:00") == text) }
        #expect(fill("{{오늘}}", "2026-12-26T15:05:00") == "{12월 26일}")
    }

    @Test func keepsTitleAndSavedText() {
        let phrase = Phrase(title: "{오늘} 보고", text: "{오늘} 보고드립니다")
        let filled = phrase.filled(at: date("2026-12-26T15:05:00"), timeZone: seoul)
        #expect(filled == Phrase(id: phrase.id, title: "{오늘} 보고", text: "12월 26일 보고드립니다"))
        #expect(phrase.text == "{오늘} 보고드립니다")
    }
}
