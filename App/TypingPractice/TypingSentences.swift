import KeyboardCore

/// 타자 연습에 나오는 문장. 모든 두벌식 글자 키가 여러 번 나온다.
/// 기록은 문장 번호만 남기므로, 문장을 바꾸거나 순서를 옮기면 `TypingStore`의 옛 기록도 버려야 한다.
struct TypingSentence: Sendable {
    let text: String
    let korean: Bool

    /// 눌러야 할 키 순서. 쌍자음·ㅒ·ㅖ는 대문자(shift), 겹모음·겹받침은 낱자 둘이다.
    var keys: [String] {
        var result: [String] = []
        for (index, word) in text.split(separator: " ").enumerated() {
            if index > 0 { result.append(" ") }
            let typed = korean ? Dubeolsik.keys(for: String(word)) ?? "" : String(word)
            result += typed.map(String.init)
        }
        return result
    }

    static let all: [TypingSentence] = korean.map { TypingSentence(text: $0, korean: true) }
        + english.map { TypingSentence(text: $0, korean: false) }

    private static let korean = [
        "아침에 따뜻한 커피를 마시며 창밖을 봤어요",
        "퇴근길에 빵집에 들러 치즈 케이크를 샀다",
        "주말에는 친구들과 한강에서 자전거를 타자",
        "할머니께서 쑥떡 먹은 이야기를 해 주셨어",
        "컴퓨터 화면이 꺼져서 전원을 다시 켰습니다",
        "우리 집 강아지는 야간 산책을 좋아해",
        "얘들아 내일 소풍 갈 때 물통 꼭 챙겨",
        "도서관에서 빌린 책은 다음 주까지 돌려주세요",
        "걔랑 저녁에 우유랑 김치찌개를 먹었어",
        "예쁜 꽃이 핀 공원에서 사진을 많이 찍었다",
        "버스를 놓쳐 택시를 타고 약속 장소로 갔어",
        "휴일 오후에 영화표 두 장 예매해 줄래",
    ]

    private static let english = [
        "please bring fresh vegetables from the market",
        "we will exchange the jacket next week",
        "my puppy quickly jumped over a big box",
        "the lazy wizard enjoys a quiet breakfast",
    ]
}
