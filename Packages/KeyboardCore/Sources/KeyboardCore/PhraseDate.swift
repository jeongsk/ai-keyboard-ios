import Foundation

/// 문구에 적어 두면 넣을 때 그날 날짜나 그때 시각으로 바뀌는 자리.
/// 적은 그대로일 때만 바꾼다. 기기의 언어나 달력과 관계없이 늘 같은 모양이다.
public enum PhraseDate: String, CaseIterable, Sendable {
    /// 12월 26일
    case today = "{오늘}"
    /// 오후 3:05
    case now = "{지금}"

    public func text(at date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        switch self {
        case .today: return "\(parts.month!)월 \(parts.day!)일"
        case .now:
            let (hour, minute) = (parts.hour!, parts.minute!)
            return "\(hour < 12 ? "오전" : "오후") \(hour % 12 == 0 ? 12 : hour % 12):\(minute < 10 ? "0" : "")\(minute)"
        }
    }

    public static func fill(_ text: String, at date: Date, timeZone: TimeZone = .current) -> String {
        allCases.reduce(text) { $0.replacingOccurrences(of: $1.rawValue, with: $1.text(at: date, timeZone: timeZone)) }
    }
}

extension Phrase {
    /// 내용의 자리를 채운 문구. 제목은 이름이므로 그대로 둔다.
    public func filled(at date: Date, timeZone: TimeZone = .current) -> Phrase {
        Phrase(id: id, title: title, text: PhraseDate.fill(text, at: date, timeZone: timeZone))
    }

    /// 목록에 보일 문구. 커서 자리는 들어가지 않는 글이라 뺀다.
    public func shown(at date: Date, timeZone: TimeZone = .current) -> Phrase {
        let filled = filled(at: date, timeZone: timeZone)
        return Phrase(id: id, title: title, text: PhraseCaret.removed(filled.text))
    }
}
