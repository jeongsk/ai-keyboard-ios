import Testing
@testable import KeyboardCore

private func marked(_ original: String, _ result: String) -> [String] {
    WordDiff.added(from: original, to: result).map { String(result[$0]) }
}

@Test func wordDiffMarksChangedWords() {
    #expect(marked("어의가 없네요 정말", "의사가 없네요 정말") == ["의사가"])
    #expect(marked("확인좀 해주세요", "확인 좀 해 주세요") == ["확인", "좀", "해", "주세요"])
}

@Test func wordDiffMarksOnlyNewWords() {
    #expect(marked("오늘은 안 갈게", "오늘은 갈게") == [])
    #expect(marked("갈게", "나도 갈게") == ["나도"])
    #expect(marked("네 네", "네 네 네") == ["네"])
}

@Test func wordDiffIgnoresLineBreaksAndSameText() {
    #expect(marked("첫 줄\n둘째 줄", "첫 줄 둘째 줄") == [])
    #expect(marked("", "") == [])
}
