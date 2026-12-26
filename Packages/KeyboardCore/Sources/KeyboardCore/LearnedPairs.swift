import Foundation

/// 이어 쓴 두 단어의 조합과 횟수. 문장이나 쓴 시각은 두지 않는다.
/// 조합만으로도 쓴 내용을 일부 짐작할 수 있으므로 개수를 제한하고, 드문 것과 오래된 것부터 버린다.
public struct LearnedPairs: Codable, Equatable, Sendable {
    public static let limit = 5000
    /// 오래된 정도는 이만큼 배울 때마다 하나 올라가는 거친 값으로만 둔다. 차례를 다 적으면 문장을 되맞출 수 있다.
    static let recordsPerAge = 500

    struct Entry: Codable, Equatable, Sendable {
        var count: Int
        var age: Int

        init(count: Int, age: Int) {
            self.count = count
            self.age = age
        }

        init(from decoder: any Decoder) throws {
            var values = try decoder.unkeyedContainer()
            count = try values.decode(Int.self)
            age = try values.decode(Int.self)
        }

        func encode(to encoder: any Encoder) throws {
            var values = encoder.unkeyedContainer()
            try values.encode(count)
            try values.encode(age)
        }
    }

    private var records = 0
    /// 앞 단어(소문자) → 뒤 단어 → 횟수
    private var entries: [String: [String: Entry]] = [:]

    public init() {}

    public var count: Int { entries.values.reduce(0) { $0 + $1.count } }

    /// 앞 단어 다음에 이어 쓴 말과 횟수. 몇 번부터 추천에 쓸지는 Suggester가 언어마다 정한다.
    public func followers(of previous: String) -> [String: Int] {
        entries[previous.lowercased()]?.mapValues(\.count) ?? [:]
    }

    public mutating func record(_ previous: String, _ word: String) {
        guard UserStore.isLearnable(previous), UserStore.isLearnable(word) else { return }
        records += 1
        let age = records / Self.recordsPerAge
        let count = entries[previous.lowercased()]?[word]?.count ?? 0
        entries[previous.lowercased(), default: [:]][word] = Entry(count: count + 1, age: age)
        if count == 0, self.count > Self.limit { trim() }
    }

    /// 되돌린 단어가 든 조합의 횟수를 하나 뺀다.
    public mutating func retract(_ previous: String, _ word: String) {
        guard var entry = entries[previous.lowercased()]?[word] else { return }
        entry.count -= 1
        set(entry.count > 0 ? entry : nil, previous.lowercased(), word)
    }

    /// 앞뒤 어느 쪽이든 그 단어가 든 조합을 모두 지운다.
    public mutating func remove(containing word: String) {
        let key = word.lowercased()
        entries[key] = nil
        entries = entries.compactMapValues { followers in
            let left = followers.filter { $0.key.lowercased() != key }
            return left.isEmpty ? nil : left
        }
    }

    /// 백업한 조합을 합친다. 횟수는 더하지 않고 큰 쪽을 쓴다.
    mutating func merge(_ old: LearnedPairs) {
        records = max(records, min(max(old.records, 0), UserStore.countLimit))
        let newest = records / Self.recordsPerAge
        for (previous, followers) in old.entries where UserStore.isLearnable(previous) {
            for (word, entry) in followers where UserStore.isLearnable(word) && entry.count > 0 {
                let now = entries[previous.lowercased()]?[word]
                entries[previous.lowercased(), default: [:]][word] = Entry(
                    count: max(now?.count ?? 0, min(entry.count, UserStore.countLimit)),
                    age: max(now?.age ?? 0, min(max(entry.age, 0), newest)))
            }
        }
        if count > Self.limit { trim() }
    }

    func newPairs(since old: LearnedPairs) -> Int {
        entries.reduce(0) { sum, item in
            sum + item.value.keys.count { old.entries[item.key]?[$0] == nil }
        }
    }

    private mutating func set(_ entry: Entry?, _ previous: String, _ word: String) {
        entries[previous]?[word] = entry
        if entries[previous]?.isEmpty == true { entries[previous] = nil }
    }

    /// 한도의 90%만 남긴다. 단어마다 전체를 훑지 않으려고 한꺼번에 버린다.
    private mutating func trim() {
        let all = entries.flatMap { previous, followers in followers.map { (previous, $0.key, $0.value) } }
        let order = all.sorted { ($0.2.count, $0.2.age, $0.0, $0.1) < ($1.2.count, $1.2.age, $1.0, $1.1) }
        for (previous, word, _) in order.prefix(all.count - Self.limit * 9 / 10) { set(nil, previous, word) }
    }
}
