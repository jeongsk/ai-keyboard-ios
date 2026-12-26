/// 친 낱말에 어울리는 이모지 하나. 뜻이 하나로 분명한 말만 손으로 골랐다.
/// 검색 표(EmojiWords)는 낱말 하나에 이모지가 여럿이고 뜻이 넓어 추천에는 쓰지 않는다.
/// 더 흔한 말의 앞부분인 짧은 말(hi → his, cat → catch, 바이 → 바이러스)도 치는 도중에 끼어들어 넣지 않는다.
/// ‘눈’, ‘배’, ‘차’처럼 뜻이 여럿인 말과 병·사고·죽음처럼 가볍게 다루기 어려운 말은 넣지 않는다.
public enum EmojiHint {
    public static func emoji(for word: String) -> String? {
        let word = word.lowercased()
        if let found = exact[word] { return found }
        // 표에 있는 가장 긴 말로 정한다(생일축하해 → 생일이 아니라 생일축하해).
        for length in stride(from: word.count, through: 2, by: -1) {
            let head = String(word.prefix(length))
            if let found = stems[head] { return found }
            if let found = nouns[head], length == word.count || particles.contains(String(word.dropFirst(length))) { return found }
        }
        return laugh(word)
    }

    /// ㅋㅋ, ㅎㅎ, ㅠㅠ처럼 되풀이한 자모.
    private static func laugh(_ word: String) -> String? {
        guard word.count >= 2, let first = word.first else { return nil }
        if word.allSatisfy({ $0 == "ㅠ" || $0 == "ㅜ" }) { return "😭" }
        guard word.allSatisfy({ $0 == first }) else { return nil }
        return first == "ㅋ" ? "😂" : first == "ㅎ" ? "😄" : nil
    }

    private static let particles: Set<String> = [
        "이", "가", "을", "를", "은", "는", "도", "만", "에", "에서", "로", "으로", "랑", "이랑", "하고", "와", "과",
        "야", "이야", "요", "이요", "예요", "이에요", "입니다", "이다", "까지", "부터",
    ]

    /// 추천할 수 있는 이모지 전부(시험용).
    static var all: Set<String> { Set(stems.values).union(nouns.values).union(exact.values).union(["😭", "😂", "😄"]) }

    private static func read(_ table: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in table.split(separator: "\n") {
            let parts = line.split(separator: " ")
            for word in parts.dropFirst() { result[String(word)] = String(parts[0]) }
        }
        return result
    }

    /// 뒤에 무엇이 와도 뜻이 같은 말의 앞부분.
    private static let stems = read("""
        🎉 축하해 축하합 축하드 축하한 축하드려 생일축하 생일축하해 생일축하합
        🙏 고마워 고마웠 고맙 감사해 감사합 감사드 감사했 부탁드 부탁해 부탁합
        ❤️ 사랑해 사랑합 사랑한다
        😘 뽀뽀
        🥺 보고싶 미안해 미안합 죄송해 죄송합
        💪 화이팅 파이팅 힘내 힘냅
        😴 졸려 졸리 졸린 잘자 굿나잇
        😋 맛있 맛나
        🤤 배고프 배고파
        😡 짜증나 열받
        👋 안녕하세요 안녕하십
        👏 대단하 대단해 훌륭하 훌륭해
        🥱 심심하 심심해 지루하 지루해
        🥵 더워 더웠 덥다 덥네
        🥶 추워 추웠 춥다 춥네
        😂 웃기 웃겨 웃긴
        😍 예쁘 예뻐 예쁜 귀여 귀엽
        😱 무서워 무서웠 무섭
        """)

    private static let nouns = read("""
        🎂 생일 생신 생일파티 케이크 케익
        🎁 선물
        💕 데이트
        💍 결혼 결혼식 프로포즈
        🎄 크리스마스 성탄절
        🎃 할로윈 핼러윈
        ☕ 커피 카페 아메리카노 라떼
        🍵 녹차
        🍺 맥주 치맥
        🍶 소주 막걸리
        🍷 와인
        🍗 치킨 닭다리
        🍕 피자
        🍔 햄버거 버거
        🍟 감자튀김
        🍜 라면 라멘 국수 쌀국수
        🍝 파스타 스파게티
        🍣 초밥 스시
        🍱 도시락
        🍚 쌀밥
        🍦 아이스크림
        🍫 초콜릿 초콜렛
        🍪 쿠키
        🍩 도넛 도너츠
        🍞 식빵
        🥩 스테이크 삼겹살 소고기
        🥗 샐러드
        🍓 딸기
        🍉 수박
        🍇 포도
        🍌 바나나
        🍑 복숭아
        🍊 오렌지
        🥚 계란 달걀
        🐶 강아지 멍멍이 댕댕이
        🐱 고양이 냥이 야옹이
        🐰 토끼
        🐻 곰돌이
        🐯 호랑이
        🐧 펭귄
        🌸 벚꽃
        🌹 장미
        💐 꽃다발
        🌈 무지개
        ☔ 장마 소나기 우산
        ⛄ 눈사람
        🌊 바다 파도 해변
        ⛰️ 등산
        🏕️ 캠핑
        ✈️ 비행기 해외여행
        🧳 여행
        🚗 드라이브 자동차
        🚌 버스
        🚇 지하철
        🚕 택시
        🚲 자전거
        🏠 우리집
        🏫 학교
        📚 공부 도서관
        📝 시험 숙제
        💻 노트북 컴퓨터
        📞 통화 전화
        📷 사진 카메라
        🎬 영화 영화관
        🎤 노래방
        🎵 노래 음악
        🎮 게임
        ⚽ 축구
        ⚾ 야구
        🏀 농구
        🏊 수영 수영장
        🏃 달리기 러닝 마라톤
        🏋️ 헬스 헬스장
        ⛳ 골프
        🏆 우승
        💸 월급 월급날
        🛒 장보기 마트
        🛍️ 쇼핑
        🔥 불금
        """)

    private static let exact = read("""
        👌 ok okay 오케이 오키 ㅇㅋ
        👍 굿 좋아요 최고 최고야 최고예요
        👋 안녕 hello bye 하이
        🙏 thanks thx 감사 ㄱㅅ
        🎉 congrats congratulations 축하
        ❤️ love 사랑 하트 heart
        🎂 birthday
        😂 lol haha
        ☕ coffee
        🍕 pizza
        🍺 beer
        🐶 dog puppy
        🐱 kitty
        🎄 christmas
        🔥 fire
        """)
}
