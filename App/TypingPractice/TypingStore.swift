import Foundation

/// 타자 연습 기록. 앱 전용 저장 공간에만 두고 백업에서 뺀다. 키보드 확장은 읽지 못한다.
struct TypingStore {
    static let limit = 10
    var directory = URL.applicationSupportDirectory.appending(path: "TypingPractice", directoryHint: .isDirectory)
    var file: URL { directory.appending(path: "sessions.json") }

    /// 오래된 것부터.
    var sessions: [PracticeSession] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([PracticeSession].self, from: data)) ?? []
    }

    /// 같은 연습이면 바꿔 넣고, 판정 방식마다 최근 `limit`회만 남긴다. 옛 기록이 새 기록에 밀려 사라지지 않는다.
    @discardableResult
    func save(_ session: PracticeSession) -> Bool {
        var all = sessions.filter { $0.id != session.id }
        all.append(session)
        var counts: [Int?: Int] = [:]
        let kept = all.reversed().filter {
            counts[$0.method, default: 0] += 1
            return counts[$0.method]! <= Self.limit
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try exclude(directory)
            try JSONEncoder().encode(Array(kept.reversed())).write(to: file, options: .atomic)
            // 한 번에 바꿔 쓰면 새 파일이 되므로 쓸 때마다 다시 뺀다.
            try exclude(file)
            return true
        } catch {
            return false
        }
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func exclude(_ url: URL) throws {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
