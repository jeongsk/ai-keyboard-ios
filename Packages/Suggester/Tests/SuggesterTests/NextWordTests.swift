import Testing
@testable import Suggester

private let suggester = try! Suggester()

private func next(_ context: String, _ layout: InputLayout, followers: [String: Int] = [:]) -> [String] {
    suggester.suggestions(text: "", keys: "", layout: layout, previousWord: nil, context: context,
                          user: UserWords(followers: followers)).candidates
}

@Test func contextSplitsSentences() {
    let c = NextContext("나는 간다. 나는 밥을 ")
    #expect(c.last == "밥을" && c.before == "나는" && !c.startsSentence && !c.lastStartsSentence)
    #expect(NextContext("나는 ").lastStartsSentence)
    for end in ["", "간다. ", "정말? ", "안녕\n", "\"간다.\" "] { #expect(NextContext(end).startsSentence, "\(end)") }
    // 숫자는 문장 처음이 아니지만 앞 낱말도 아니다.
    let number = NextContext("나는 3 ")
    #expect(number.last == nil && !number.startsSentence)
    #expect(NextContext("고양이 이름은 초코. 고양이 ").followed == ["이름은": 1])
}

@Test func usesTwoWordsBefore() {
    #expect(next("I want ", .english).contains("to"))
    #expect(next("a lot ", .english).first == "of")
    #expect(next("one of ", .english) != next("because of ", .english))
    #expect(next("할 수 ", .korean).contains("있는"))
}

/// 모르는 말 뒤에서는 끝 글자(한국어)나 흔한 말로 채운다.
@Test func unknownPreviousWordStillSuggests() {
    #expect(next("zzzzqq ", .english).count == 3)
    #expect(next("쿄쿄쿄를 ", .korean).count == 3)
    #expect(next("쿄쿄쿄를 ", .korean) != next("쿄쿄쿄는 ", .korean))
}

@Test func firstWordOfSentence() {
    #expect(next("", .english).count == 3)
    #expect(next("Thank you. ", .english) == next("", .english))
    #expect(next("", .korean).isEmpty)
    #expect(next("3 ", .english).isEmpty)
}

@Test func earlierSentenceChangesNextWord() {
    #expect(!next("고양이 ", .korean).contains("초코는"))
    #expect(next("고양이 초코는 귀여워. 고양이 ", .korean).contains("초코는"))
    // 표에 있는 말도 올라간다.
    #expect(next("I like green tea. I like ", .english).contains("green"))
    #expect(!next("I like ", .english).contains("green"))
    // 표에 없는 말은 쓴 대소문자 그대로.
    #expect(next("Book an UberX now. Get an ", .english).contains("UberX"))
}

@Test func learnedFollowersChangeNextWord() {
    let before = next("점심은 ", .korean)
    #expect(!before.contains("회사에서"))
    #expect(next("점심은 ", .korean, followers: ["회사에서": 6]).contains("회사에서"))
    #expect(next("오늘 ", .korean, followers: ["초코랑": 6]).contains("초코랑"))
}

/// 한국어는 한 번 이어 쓴 말도 추천에 들어올 수 있지만 자주 쓴 말을 밀어내지 않는다. 영어는 두 번부터 본다.
@Test func followersUsedOnce() {
    #expect(next("쿄쿄쿄랑 ", .korean, followers: ["쿠쿠쿠를": 1]).contains("쿠쿠쿠를"))
    #expect(next("점심은 ", .korean, followers: ["회사에서": 4, "집에서": 1, "밖에서": 1, "혼자": 1]).first == "회사에서")
    #expect(!next("zzzzqq ", .english, followers: ["kvwq": 1]).contains("kvwq"))
    #expect(next("zzzzqq ", .english, followers: ["kvwq": 2]).contains("kvwq"))
}
