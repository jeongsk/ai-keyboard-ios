/// 이모지 판에 넣을 이모지와 최근 쓴 이모지 목록.
public enum EmojiCatalog {
    /// (이름, SF Symbols 이름, 이모지)
    public static let groups: [(title: String, symbol: String, emoji: [String])] = [
        ("표정과 사람", "face.smiling", EmojiTable.smileys),
        ("동물과 자연", "pawprint", EmojiTable.animals),
        ("음식", "fork.knife", EmojiTable.food),
        ("활동", "soccerball", EmojiTable.activities),
        ("여행과 장소", "car", EmojiTable.travel),
        ("사물", "lightbulb", EmojiTable.objects),
        ("기호", "heart", EmojiTable.symbols),
        ("깃발", "flag", EmojiTable.flags),
    ].map { ($0.0, $0.1, $0.2.split(whereSeparator: \.isWhitespace).map(String.init)) }

    public static let recentLimit = 24

    /// 방금 쓴 것을 맨 앞에 둔다.
    public static func recent(adding emoji: String, to list: [String]) -> [String] {
        Array(([emoji] + list.filter { $0 != emoji }).prefix(recentLimit))
    }
}
