import Foundation

/// 앞말 → 다음에 올 낱말과 확률(tools/build_next.py). mmap한 바이트를 그대로 이진 탐색한다.
/// 형식: u32 문맥 수, u64 키들(정렬), u32 항목 시작 번호들(문맥 수 + 1), u32 항목들(낱말 번호 24비트 + 확률 8비트).
/// 문맥의 첫 항목은 더 짧은 문맥의 확률에 곱할 몫이다. 낱말 번호는 `Lexicon.words`의 위치다.
struct NextTable: Sendable {
    /// 문장 첫 낱말 앞. 앞의 앞 낱말 자리에 쓴다.
    static let start = 0xFFFFFF

    enum Key {
        case unigram, opening
        /// 앞 낱말의 끝 한두 글자(한국어)
        case suffix(Substring)
        case word(Int)
        case pair(Int, Int)

        var value: UInt64 {
            switch self {
            case .unigram: 1 << 60
            case .suffix(let text): 2 << 60 | text.unicodeScalars.reduce(0) { $0 << 16 | UInt64($1.value & 0xFFFF) }
            case .word(let last): 3 << 60 | UInt64(last)
            case .pair(let before, let last): 4 << 60 | UInt64(before) << 24 | UInt64(last)
            case .opening: 5 << 60
            }
        }
    }

    private let data: Data
    private let count: Int

    init(_ name: String) throws {
        data = try mapped(name)
        count = data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
    }

    /// 없는 문맥이면 nil. 앞의 낱말일수록 잦다.
    func entries(_ key: Key) -> (rest: Double, words: [(index: Int, probability: Double)])? {
        let target = key.value
        return data.withUnsafeBytes { raw in
            func number(_ at: Int) -> Int { Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt32.self))) }
            var low = 0, high = count
            while low < high {
                let mid = (low + high) / 2
                if UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: 4 + 8 * mid, as: UInt64.self)) < target { low = mid + 1 } else { high = mid }
            }
            guard low < count,
                  UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: 4 + 8 * low, as: UInt64.self)) == target else { return nil }
            let starts = 4 + 8 * count, items = starts + 4 * (count + 1)
            let from = number(starts + 4 * low), to = number(starts + 4 * low + 4)
            let words = (from + 1..<to).map { i in
                let item = number(items + 4 * i)
                return (index: item & 0xFFFFFF, probability: exp(-Double(item >> 24) / 16))
            }
            return (Double(number(items + 4 * from) >> 24) / 255, words)
        }
    }
}
