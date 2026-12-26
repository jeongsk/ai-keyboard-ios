import Foundation

public enum AIOutput: Sendable {
    public static let inputLimit = 4000

    private static let quotePairs: [(Character, Character)] = [
        ("\"", "\""),
        ("“", "”"),
        ("'", "'"),
        ("‘", "’"),
    ]

    public static func clean(_ output: String, input: String) throws(AIError) -> String {
        var text = output.trimmingCharacters(in: .whitespacesAndNewlines)

        // 결과 전체를 감싼 <text> 태그를 벗긴다.
        if text.count >= "<text></text>".count,
           text.hasPrefix("<text>"),
           text.hasSuffix("</text>") {
            let inner = String(text.dropFirst("<text>".count).dropLast("</text>".count))
            text = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 입력이 같은 따옴표로 감싸여 있지 않고 안쪽에 따옴표가 없을 때만 벗긴다.
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for (open, close) in quotePairs {
            guard text.count >= 2, text.first == open, text.last == close else { continue }
            let inner = String(text.dropFirst().dropLast())
            let inputWrapped = trimmedInput.count >= 2
                && trimmedInput.first == open
                && trimmedInput.last == close
            if !inputWrapped && !inner.contains(open) && !inner.contains(close) {
                text = inner.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            break
        }

        // 입력에 줄바꿈 앞 공백이 없으면 결과의 줄 끝 공백·탭을 지운다.
        if !hasLineEndingSpace(input) {
            text = removingLineEndingSpaces(text)
        }

        guard !text.isEmpty else { throw .emptyResult }
        return text
    }

    /// 답장 후보를 한 줄에 하나씩 나눈다. 모델이 붙인 번호, 글머리표, 따옴표는 떼고 최대 셋만 쓴다.
    /// 받은 메시지를 그대로 되풀이한 줄은 버린다.
    public static func replies(_ output: String, to message: String) throws(AIError) -> [String] {
        let original = message.trimmingCharacters(in: .whitespacesAndNewlines)
        var found: [String] = []
        for line in output.split(whereSeparator: isLineBreak) {
            var text = line.trimmingCharacters(in: .whitespaces)
            // "3시에 봐"처럼 숫자로 시작하는 답은 두고, 뒤에 공백이 있는 "1. " "2) " "- "만 뗀다.
            if let marker = text.prefixMatch(of: /(?:[1-9][.)]|[-*•])\s+/) {
                text = String(text[marker.range.upperBound...])
            }
            for (open, close) in quotePairs where text.count > 2 && text.first == open && text.last == close {
                text = String(text.dropFirst().dropLast())
                break
            }
            guard text.contains(where: { $0.isLetter || $0.isNumber || $0.unicodeScalars.contains { $0.properties.isEmoji } }),
                  text != original, !found.contains(text) else { continue }
            found.append(text)
            if found.count == 3 { break }
        }
        guard !found.isEmpty else { throw .emptyResult }
        return found
    }

    private static func isLineBreak(_ character: Character) -> Bool {
        character == "\n" || character == "\r" || character == "\r\n"
    }

    private static func hasLineEndingSpace(_ text: String) -> Bool {
        var previous: Character?
        for character in text {
            if isLineBreak(character) {
                if previous == " " || previous == "\t" { return true }
            }
            previous = character
        }
        return false
    }

    private static func removingLineEndingSpaces(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var pending: [Character] = []
        for character in text {
            if isLineBreak(character) {
                pending.removeAll(keepingCapacity: true)
                result.append(character)
            } else if character == " " || character == "\t" {
                pending.append(character)
            } else {
                result.append(contentsOf: pending)
                pending.removeAll(keepingCapacity: true)
                result.append(character)
            }
        }
        result.append(contentsOf: pending)
        return result
    }
}
