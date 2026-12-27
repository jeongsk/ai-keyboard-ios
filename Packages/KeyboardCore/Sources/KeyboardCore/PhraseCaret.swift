import Foundation

/// 문구에 적어 두면 넣은 뒤 커서가 가는 자리. 적은 그대로일 때만 찾는다.
/// 여러 번 적으면 첫 자리로 가고 나머지는 지운다.
public enum PhraseCaret {
    public static let mark = "{커서}"

    /// 커서 앞에 놓일 글과 뒤에 놓일 글. 자리가 없으면 뒤가 비어 커서가 끝에 남는다.
    public static func split(_ text: String) -> (head: String, tail: String) {
        guard let range = text.range(of: mark) else { return (text, "") }
        return (String(text[..<range.lowerBound]), removed(String(text[range.upperBound...])))
    }

    public static func removed(_ text: String) -> String { text.replacingOccurrences(of: mark, with: "") }
}
