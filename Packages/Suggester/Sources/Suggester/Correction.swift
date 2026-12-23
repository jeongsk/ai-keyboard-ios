/// 키 하나 거리의 낱말 찾기.
enum Correction {
    /// 실수의 종류별 감점(자연로그). 겹친 키·순서 바뀜·shift는 흔하고, 아무 키나 더 들어간 것은 드물다.
    private static let transposed = 0.0, doubled = 0.0, shifted = 0.0
    private static let neighbor = -0.5, missing = -1.0, extra = -2.5

    private static let neighbors: [UInt8: [UInt8]] = {
        let rows: [(String, Double)] = [("qwertyuiop", 0), ("asdfghjkl", 0.5), ("zxcvbnm", 1.5)]
        var places: [(key: UInt8, x: Double, y: Int)] = []
        for (y, row) in rows.enumerated() {
            for (x, key) in row.0.utf8.enumerated() { places.append((key, Double(x) + row.1, y)) }
        }
        return Dictionary(uniqueKeysWithValues: places.map { a in
            (a.key, places.filter { b in b.key != a.key && abs(a.x - b.x) <= 1 && abs(a.y - b.y) <= 1 }.map(\.key))
        })
    }()

    /// 낱말 위치 → 가장 그럴듯한 실수로 매긴 점수(낱말 로그확률 + 감점).
    static func find(_ key: [UInt8], in lexicon: Lexicon) -> [Int: Double] {
        var found: [Int: Double] = [:]
        func check(_ candidate: [UInt8], _ penalty: Double) {
            guard candidate != key, let i = lexicon.words.index(of: candidate) else { return }
            let score = Lexicon.logP(lexicon.words.score(i)) + penalty
            if score > found[i] ?? -.infinity { found[i] = score }
        }
        let shiftable = lexicon.isKorean ? Array("qwertop".utf8) : []
        var letters = Array("abcdefghijklmnopqrstuvwxyz".utf8)
        letters += shiftable.map { $0 - 32 }
        for i in key.indices {
            var edited = key
            edited.remove(at: i)
            let repeated = (i > 0 && key[i - 1] == key[i]) || (i + 1 < key.count && key[i + 1] == key[i])
            let touching = [i - 1, i + 1].contains { key.indices.contains($0) && neighbors[key[$0] | 32]?.contains(key[i] | 32) == true }
            check(edited, repeated ? doubled : touching ? neighbor : extra)
            if i + 1 < key.count, key[i] != key[i + 1] {
                var swapped = key
                swapped.swapAt(i, i + 1)
                check(swapped, transposed)
            }
            let lower = key[i] | 32
            var replaced = key
            if shiftable.contains(lower) {
                replaced[i] = key[i] ^ 32
                check(replaced, shifted)
            }
            for near in neighbors[lower] ?? [] {
                replaced[i] = near
                check(replaced, neighbor)
            }
        }
        for i in 0...key.count {
            for letter in letters {
                var edited = key
                edited.insert(letter, at: i)
                check(edited, missing)
            }
        }
        return found
    }
}
