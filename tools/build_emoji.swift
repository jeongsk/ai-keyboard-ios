// 유니코드의 emoji-test.txt에서 이모지 판의 표를 만든다.
// 사용: curl -O https://unicode.org/Public/emoji/latest/emoji-test.txt
//       swift tools/build_emoji.swift emoji-test.txt > Packages/KeyboardCore/Sources/KeyboardCore/EmojiTable.swift
import Foundation

/// iOS 27 글꼴에 있는 버전까지만 넣는다.
let newest = 17.0
let groups: [(id: String, names: [String])] = [
    ("smileys", ["Smileys & Emotion", "People & Body"]), ("animals", ["Animals & Nature"]),
    ("food", ["Food & Drink"]), ("activities", ["Activities"]), ("travel", ["Travel & Places"]),
    ("objects", ["Objects"]), ("symbols", ["Symbols"]), ("flags", ["Flags"]),
]

let source = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
var found: [String: [String]] = [:]
var group = ""
for line in source.split(separator: "\n") {
    if line.hasPrefix("# group: ") {
        group = String(line.dropFirst(9))
        continue
    }
    guard !line.hasPrefix("#"), line.contains("; fully-qualified"), let hash = line.firstIndex(of: "#") else { continue }
    let code = line.prefix { $0 != ";" }.split(separator: " ").compactMap { UInt32($0, radix: 16) }
    // 피부색을 고르는 이모지는 기본 모양만 넣는다.
    if code.contains(where: { (0x1F3FB...0x1F3FF).contains($0) }) { continue }
    let note = line[line.index(after: hash)...].split(separator: " ")
    guard let version = Double(note[1].dropFirst()), version <= newest else { continue }
    found[group, default: []].append(String(String.UnicodeScalarView(code.compactMap(Unicode.Scalar.init))))
}

print("// tools/build_emoji.swift가 만든 파일. 직접 고치지 않는다.")
print("// 자료: Unicode emoji-test.txt © Unicode, Inc. (Unicode License v3, THIRD_PARTY_NOTICES.md)")
print("enum EmojiTable {")
for (id, names) in groups {
    print("    static let \(id) = \"\"\"")
    let all = names.flatMap { found[$0] ?? [] }
    for start in stride(from: 0, to: all.count, by: 20) {
        print("        " + all[start..<min(start + 20, all.count)].joined(separator: " "))
    }
    print("        \"\"\"")
}
print("}")
