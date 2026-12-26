// 유니코드 CLDR의 이모지 이름과 낱말에서 이모지 검색 표를 만든다.
// 사용: https://github.com/unicode-org/cldr-json 의 annotations/{ko,en}/annotations.json 과
//       annotationsDerived/{ko,en}/annotations.json 을 받아
//       swift tools/build_emoji_words.swift ko.json ko-d.json en.json en-d.json > Packages/KeyboardCore/Sources/KeyboardCore/EmojiWords.swift
// 이모지 목록은 EmojiTable.swift를 따르므로 그 파일을 먼저 만든다.
import Foundation

func load(_ path: String) throws -> [String: [String: [String]]] {
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(filePath: path))) as! [String: Any]
    let body = (root["annotations"] ?? root["annotationsDerived"]) as! [String: Any]
    return body["annotations"] as! [String: [String: [String]]]
}
let paths = Array(CommandLine.arguments.dropFirst())
let korean = try load(paths[0]).merging(load(paths[1])) { first, _ in first }
let english = try load(paths[2]).merging(load(paths[3])) { first, _ in first }

let table = try String(contentsOfFile: "Packages/KeyboardCore/Sources/KeyboardCore/EmojiTable.swift", encoding: .utf8)
let emoji = table.split(separator: "\"\"\"").enumerated().filter { $0.offset % 2 == 1 }
    .flatMap { $0.element.split(whereSeparator: \.isWhitespace).map(String.init) }

/// CLDR은 모양 지정 글자(U+FE0F)를 빼고 적는다.
func plain(_ text: String) -> String { String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value != 0xFE0F })) }
func clean(_ text: String) -> String {
    text.replacing("|", with: " ").replacing("\\", with: "").replacing("\"", with: "").trimmingCharacters(in: .whitespaces)
}

print("// tools/build_emoji_words.swift가 만든 파일. 직접 고치지 않는다.")
print("// 자료: Unicode CLDR annotations © Unicode, Inc. (Unicode License v3, THIRD_PARTY_NOTICES.md)")
print("enum EmojiWords {")
print("    /// 한 줄에 하나: 이모지|한국어 이름|영어 이름|낱말|낱말…")
print("    static let table = \"\"\"")
for one in emoji {
    let ko = korean[one] ?? korean[plain(one)], en = english[one] ?? english[plain(one)]
    let names = [ko, en].map { clean($0?["tts"]?.first ?? "") }
    var seen = Set(names)
    let words = ((ko?["default"] ?? []) + (en?["default"] ?? [])).map(clean).filter { !$0.isEmpty && seen.insert($0).inserted }
    print("        " + ([one] + names + words).joined(separator: "|"))
}
print("        \"\"\"")
print("}")
