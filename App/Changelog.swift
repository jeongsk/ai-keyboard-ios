import Foundation

/// CHANGELOG.md에서 읽은 버전 하나.
struct Release: Equatable, Identifiable {
    let version: String
    var notes: [String] = []
    var id: String { version }
}

enum Changelog {
    /// 공개 저장소의 main에 있는 달라진 점. 맨 위가 최신 버전이다.
    static let latestURL = URL(string: "https://raw.githubusercontent.com/jeongsk/ai-keyboard-ios/main/CHANGELOG.md")!

    /// `## 1.2.0` 아래의 `- ` 줄만 읽는다.
    static func parse(_ text: String) -> [Release] {
        var releases: [Release] = []
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("## ") {
                let version = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
                guard version.wholeMatch(of: /\d+(\.\d+)+/) != nil else { continue }
                releases.append(Release(version: version))
            } else if line.hasPrefix("- "), !releases.isEmpty {
                releases[releases.count - 1].notes.append(String(line.dropFirst(2)))
            }
        }
        return releases
    }

    static func isNewer(_ version: String, than other: String) -> Bool {
        version.compare(other, options: .numeric) == .orderedDescending
    }
}

/// 설치한 버전과 공개된 최신 버전을 견준 결과.
enum UpdateCheck: Equatable {
    case current
    /// 설치한 것이 공개된 것보다 새것이다(개발 중인 빌드).
    case ahead(String)
    case available([Release])
    case failed

    init(installed: String, published: [Release]) {
        guard let latest = published.first else { self = .failed; return }
        let newer = published.filter { Changelog.isNewer($0.version, than: installed) }
        if !newer.isEmpty { self = .available(newer) }
        else if Changelog.isNewer(installed, than: latest.version) { self = .ahead(latest.version) }
        else { self = .current }
    }
}
