/// 틀린 것이 확실한 맞춤법과 줄임표. 사전에 있어도 고친다(자막 자료에는 틀린 말도 있다).
/// tools/build_tables.py의 MISSPELLED와 맞춘다.
public enum Spelling {
    public static func korean(_ text: String) -> String? {
        var fixed = text.replacing("됬", with: "됐")
        if fixed == "안되요" { return "안 돼요" }
        if fixed.hasSuffix("되요") { fixed = fixed.dropLast(2) + "돼요" }
        for stem in ["할", "갈", "볼", "줄", "올", "릴", "을"] where fixed.hasSuffix(stem + "께요") {
            fixed = fixed.dropLast(2) + "게요"
        }
        for (wrong, right) in prefixes where fixed.hasPrefix(wrong) {
            fixed = right + fixed.dropFirst(wrong.count)
            break
        }
        return fixed == text ? nil : fixed
    }

    private static let prefixes = [
        ("몇일", "며칠"), ("웬지", "왠지"), ("어의없", "어이없"), ("오랫만", "오랜만"), ("어떻해", "어떡해"),
        ("설겆이", "설거지"), ("역활", "역할"), ("않해", "안 해"), ("않했", "안 했"), ("않돼", "안 돼"),
    ]

    /// 가장 흔한 영어 낱말에서 자주 나는 글자 순서 바뀜. 표에 있는 것만 고친다.
    static let swaps = ["teh": "the", "hte": "the", "adn": "and", "yuo": "you", "taht": "that", "thta": "that",
                        "waht": "what", "wiht": "with", "jsut": "just", "hvae": "have"]

    /// 아포스트로피를 빼고 친 줄임말. 뜻이 둘인 것(its ill well were id lets)은 없다.
    static let contractions: [String: String] = Dictionary(uniqueKeysWithValues: """
    i'm i've don't doesn't didn't isn't aren't wasn't weren't couldn't wouldn't shouldn't haven't hasn't
    that's what's you're you've they're they've
    """.split(whereSeparator: \.isWhitespace).map { (String($0).replacing("'", with: ""), String($0)) })
}
