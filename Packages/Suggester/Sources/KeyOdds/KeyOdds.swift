import Foundation

/// 낱말 안의 앞 네 키를 보고 다음 키가 나올 확률. 표는 `tools/build_keys.py`가 만든다.
/// 파일을 mmap해 두고 정렬한 문맥을 이진 탐색한다. 읽기만 하고 입력한 글은 남기지 않는다.
public struct KeyOdds: Sendable {
    static let order = 4
    private static let scale = 16.5 / 255
    private let data: Data
    private let count: Int

    public init?(data: Data) {
        guard data.count >= 12, data.prefix(4) == Data("KODD".utf8) else { return nil }
        self.data = data
        count = Self.number(data, at: 4)
        guard data.count >= 12 + count * 8 else { return nil }
    }

    public init?(korean: Bool) {
        guard let url = Bundle.module.url(forResource: korean ? "ko_keys" : "en_keys", withExtension: "bin", subdirectory: "Data"),
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        self.init(data: data)
    }

    /// `word`(지금 낱말에서 이미 친 키, 소문자) 뒤에 `key`(a...z)가 올 확률.
    public func probability(of key: Character, after word: some StringProtocol) -> Double {
        guard let letter = key.asciiValue.map({ Int($0) - 97 }), (0..<26).contains(letter) else { return 0 }
        let codes = word.utf8.suffix(Self.order).map { Int($0) - 96 }
        let context = Array(repeating: 27, count: Self.order - codes.count) + codes
        // 긴 문맥부터 찾는다. 표에 없는 문맥은 건너뛰고, 문맥은 있는데 그 키를 못 봤으면 곱해 가며 물러난다.
        var factor = 0
        for length in stride(from: Self.order, through: 0, by: -1) {
            let number = context.suffix(length).reduce(0) { $0 * 28 + $1 }
            guard let range = record(number) else { continue }
            var at = range.lowerBound + 1
            while at < range.upperBound {
                if Int(byte(at)) == letter { return Self.value(factor + Int(byte(at + 1))) }
                at += 2
            }
            factor += Int(byte(range.lowerBound))
        }
        return 1e-7
    }

    private static func value(_ steps: Int) -> Double { max(exp(-Double(steps) * scale), 1e-7) }

    private func record(_ number: Int) -> Range<Int>? {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            let found = Self.number(data, at: 8 + middle * 4)
            if found == number {
                let offsets = 8 + count * 4, records = offsets + (count + 1) * 4
                let start = records + Self.number(data, at: offsets + middle * 4)
                let end = records + Self.number(data, at: offsets + middle * 4 + 4)
                guard start < end, end <= data.count else { return nil }
                return start..<end
            }
            if found < number { low = middle + 1 } else { high = middle }
        }
        return nil
    }

    private func byte(_ at: Int) -> UInt8 { data[data.startIndex + at] }

    private static func number(_ data: Data, at offset: Int) -> Int {
        data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
    }
}
