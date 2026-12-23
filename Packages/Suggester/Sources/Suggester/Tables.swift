import Foundation

/// 키 순으로 정렬한 표(tools/build_tables.py). mmap한 바이트를 그대로 이진 탐색한다.
/// 형식: u32 개수, u32 레코드 위치들, 레코드(u8 키 길이, 키, u8 값 길이, 값).
struct SortedTable: Sendable {
    private let data: Data
    let count: Int

    init(_ name: String) throws {
        data = try mapped(name)
        count = data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
    }

    private func offset(_ i: Int, _ raw: UnsafeRawBufferPointer) -> Int {
        Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: 4 + 4 * i, as: UInt32.self)))
    }

    func key(_ i: Int) -> [UInt8] {
        data.withUnsafeBytes { raw in
            let at = offset(i, raw)
            return Array(raw[(at + 1)..<(at + 1 + Int(raw[at]))])
        }
    }

    func value(_ i: Int) -> [UInt8] {
        data.withUnsafeBytes { raw in
            let at = offset(i, raw)
            let valueAt = at + 1 + Int(raw[at])
            return Array(raw[(valueAt + 1)..<(valueAt + 1 + Int(raw[valueAt]))])
        }
    }

    /// `key` 이상인 첫 위치.
    func lowerBound(_ key: [UInt8]) -> Int {
        data.withUnsafeBytes { raw in
            var low = 0, high = count
            while low < high {
                let mid = (low + high) / 2
                let at = offset(mid, raw)
                let length = Int(raw[at])
                let order = key.withUnsafeBytes { memcmp(raw.baseAddress! + at + 1, $0.baseAddress!, min(length, key.count)) }
                if order < 0 || (order == 0 && length < key.count) { low = mid + 1 } else { high = mid }
            }
            return low
        }
    }

    func index(of key: [UInt8]) -> Int? {
        let i = lowerBound(key)
        return i < count && self.key(i) == key ? i : nil
    }

    func hasPrefix(_ i: Int, _ prefix: [UInt8]) -> Bool {
        data.withUnsafeBytes { raw in
            let at = offset(i, raw)
            guard Int(raw[at]) >= prefix.count else { return false }
            return prefix.withUnsafeBytes { memcmp(raw.baseAddress! + at + 1, $0.baseAddress!, prefix.count) == 0 }
        }
    }

    /// 값의 앞 두 바이트(u16)만 복사 없이 읽는다.
    func score(_ i: Int) -> Int {
        data.withUnsafeBytes { raw in
            let at = offset(i, raw)
            let valueAt = at + 1 + Int(raw[at]) + 1
            return Int(raw[valueAt]) | Int(raw[valueAt + 1]) << 8
        }
    }
}

/// 정렬한 FNV-1a 32비트 해시. 있는 낱말인지만 본다(충돌하면 고치지 않는 쪽이 된다).
struct HashSet32: Sendable {
    private let data: Data

    init(_ name: String) throws { data = try mapped(name) }

    func contains(_ key: [UInt8]) -> Bool {
        var hash: UInt32 = 0x811C9DC5
        for byte in key { hash = (hash ^ UInt32(byte)) &* 0x01000193 }
        return data.withUnsafeBytes { raw in
            var low = 0, high = raw.count / 4
            while low < high {
                let mid = (low + high) / 2
                let value = UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: mid * 4, as: UInt32.self))
                if value == hash { return true }
                if value < hash { low = mid + 1 } else { high = mid }
            }
            return false
        }
    }
}

struct MissingData: Error { let name: String }

private func mapped(_ name: String) throws -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: "bin", subdirectory: "Data") else {
        throw MissingData(name: name)
    }
    return try Data(contentsOf: url, options: .alwaysMapped)
}
