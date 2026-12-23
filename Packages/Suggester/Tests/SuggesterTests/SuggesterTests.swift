import Testing
@testable import Suggester

private let suggester = try! Suggester()

private func ask(_ text: String, _ layout: InputLayout, keys: String? = nil, previous: String? = nil,
                 user: UserWords = UserWords()) -> Suggestions {
    let s = suggester.suggestions(text: text, keys: keys ?? (layout == .korean ? Hangul.keys(text)! : text),
                                  layout: layout, previousWord: previous, user: user)
    #expect(s.candidates.count <= 3)
    #expect(Set(s.candidates).count == s.candidates.count)
    #expect(!s.candidates.contains(text))
    if let replacement = s.autoReplacement { #expect(s.candidates.first == replacement) }
    return s
}

@Test func hangulRoundTrip() {
    for word in ["안녕하세요", "값어치", "빨리", "괜찮아", "ㅋㅋ", "의원", "뛔"] {
        #expect(Hangul.compose(Hangul.keys(word)!) == word)
    }
}

@Test(arguments: ["안녕ㅎ", "안녕하"])
func completesKorean(text: String) {
    #expect(ask(text, .korean).candidates.contains("안녕하세요"))
}

@Test func completesEnglishInTypedCase() {
    #expect(ask("Tomorr", .english).candidates.first == "Tomorrow")
    #expect(ask("TOMORR", .english).candidates.first == "TOMORROW")
    #expect(ask("th", .english).candidates.count == 3)
}

// 규칙 한 줄마다 하나.
@Test(arguments: [("됬어", "됐어"), ("안되요", "안 돼요"), ("되요", "돼요"), ("할께요", "할게요"), ("갈께요", "갈게요"),
                  ("볼께요", "볼게요"), ("줄께요", "줄게요"), ("올께요", "올게요"), ("드릴께요", "드릴게요"), ("있을께요", "있을게요"),
                  ("몇일", "며칠"), ("웬지", "왠지"), ("어의없어", "어이없어"), ("오랫만", "오랜만"), ("어떻해", "어떡해"),
                  ("설겆이", "설거지"), ("역활", "역할"), ("않해", "안 해"), ("않했어", "안 했어"), ("않돼", "안 돼")])
func koreanSpelling(wrong: String, right: String) {
    #expect(ask(wrong, .korean).autoReplacement == right)
}

@Test(arguments: [("i", "I"), ("im", "I'm"), ("Im", "I'm"), ("i'm", "I'm"), ("i've", "I've"), ("i'll", "I'll"),
                  ("dont", "don't"), ("Dont", "Don't"), ("DONT", nil), ("doesnt", "doesn't"), ("didnt", "didn't"),
                  ("isnt", "isn't"), ("arent", "aren't"), ("wasnt", "wasn't"), ("werent", "weren't"), ("couldnt", "couldn't"),
                  ("wouldnt", "wouldn't"), ("shouldnt", "shouldn't"), ("havent", "haven't"), ("hasnt", "hasn't"),
                  ("thats", "that's"), ("whats", "what's"), ("youre", "you're"), ("youve", "you've"),
                  ("theyre", "they're"), ("theyve", "they've")])
func englishRules(typed: String, expected: String?) {
    #expect(ask(typed, .english).autoReplacement == expected)
}

@Test func userWordBeingTypedIsNotReplaced() {
    #expect(ask("또박", .korean).autoReplacement != nil)
    let s = ask("또박", .korean, user: UserWords(words: ["또박키보드"]))
    #expect(s.autoReplacement == nil)
    #expect(s.candidates.first == "또박키보드")
}

@Test(arguments: ["ㅋㅋㅋ", "ㅠㅠ", "안녕", "선생님께요", "않되", "아들께", "설거지", "학교에서는", "먹었겠네요"])
func keptKorean(text: String) {
    #expect(ask(text, .korean).autoReplacement == nil)
}

@Test(arguments: ["a", "to", "API", "HTTPS", "abc123", "k8s", "the", "its", "ill", "well", "Tom", "github"])
func keptEnglish(text: String) {
    #expect(ask(text, .english).autoReplacement == nil)
}

@Test func userWords() {
    let user = UserWords(words: ["또박키보드", "Zyxqov"], shortcuts: ["ㅇㅈ": "인정합니다", "omw": "on my way"], learned: ["되요": 5])
    #expect(ask("ㅇㅈ", .korean, user: user).autoReplacement == "인정합니다")
    #expect(ask("omw", .english, user: user).autoReplacement == "on my way")
    #expect(ask("또박", .korean, user: user).candidates.first == "또박키보드")
    #expect(ask("Zyx", .english, user: user).candidates.first == "Zyxqov")
    #expect(ask("zyxqov", .english, user: user).autoReplacement == nil)
    #expect(ask("되요", .korean, user: user).autoReplacement == nil)
}

@Test func learnedWordsRankHigher() {
    let user = UserWords(learned: ["안녕히": 500])
    #expect(ask("안녕", .korean, user: user).candidates.first == "안녕히")
}

@Test func nextWord() {
    #expect(!ask("", .english, previous: "thank").candidates.isEmpty)
    #expect(ask("", .english, previous: "zzzzqq").candidates.isEmpty)
    #expect(ask("", .korean).candidates.isEmpty)
}

@Test func profanityNeverSuggestedButNotCorrected() {
    for (text, layout) in [("씨", InputLayout.korean), ("씨바", .korean), ("fuc", .english), ("shi", .english)] {
        #expect(ask(text, layout).candidates.allSatisfy { !$0.hasPrefix("씨발") && !$0.contains("fuck") && !$0.contains("shit") })
    }
    #expect(ask("씨발", .korean).autoReplacement == nil)
    #expect(ask("fuck", .english).autoReplacement == nil)
}

@Test(arguments: [("안녕하세여", "안녕하세요"), ("좋아여", "좋아요"), ("먹어여", "먹어요"), ("사랑해여", "사랑해요")])
func casualEndingOfferedNotReplaced(typed: String, polite: String) {
    let s = ask(typed, .korean)
    #expect(s.candidates.first == polite)
    #expect(s.autoReplacement == nil)
}

@Test(arguments: [("갈께", "갈게"), ("할께", "할게"), ("먹을께", "먹을게"), ("볼께", "볼게"), ("줄께", "줄게"),
                  ("될께", "될게"), ("연락할께", "연락할게"), ("있을께", "있을게")])
func futurePromiseWithoutYo(wrong: String, right: String) {
    #expect(ask(wrong, .korean).autoReplacement == right)
}

// 높임 조사·어미가 아닌 ㄹ·애매한 것.
@Test(arguments: ["딸께", "아들께", "딸께요", "함께", "어머니께", "선생님께", "이걸께", "가을께", "마을께"])
func honorificKept(text: String) {
    #expect(ask(text, .korean).autoReplacement == nil)
}

@Test(arguments: ["늦니", "늦냐", "늦네", "늦지", "늦자", "춥군", "춥구나", "춥거든", "먹니", "좋더라"])
func inflectedPredicateKept(text: String) {
    #expect(ask(text, .korean).autoReplacement == nil)
}

@Test(arguments: [("teh", "the"), ("Teh", "The"), ("hte", "the"), ("adn", "and"), ("yuo", "you"), ("taht", "that"),
                  ("thta", "that"), ("waht", "what"), ("wiht", "with"), ("jsut", "just"), ("hvae", "have")])
func commonSwaps(typed: String, right: String) {
    let s = ask(typed, .english)
    #expect(s.autoReplacement == right)
    #expect(s.candidates.first == right)
}

@Test func newRulesRespectUserWords() throws {
    let suggester = try Suggester()
    func replaced(_ text: String, _ layout: InputLayout, words: [String], shortcuts: [String: String] = [:]) -> String? {
        suggester.suggestions(text: text, keys: layout == .korean ? (Hangul.keys(text) ?? "") : text, layout: layout,
                              previousWord: nil, user: UserWords(words: words, shortcuts: shortcuts, learned: [:])).autoReplacement
    }
    #expect(replaced("teh", .english, words: ["teh"]) == nil)
    #expect(replaced("teh", .english, words: ["Tehran"]) == nil)
    #expect(replaced("TEH", .english, words: []) == nil)
    #expect(replaced("ADN", .english, words: []) == nil)
    #expect(replaced("adn", .english, words: [], shortcuts: ["adn": "advanced delivery"]) == "advanced delivery")
    #expect(replaced("갈께", .korean, words: ["갈께"]) == nil)
    #expect(replaced("갈께", .korean, words: ["갈께요"]) == nil)
    #expect(replaced("분들께", .korean, words: []) == nil)
    #expect(replaced("주말께", .korean, words: []) == nil)
}
