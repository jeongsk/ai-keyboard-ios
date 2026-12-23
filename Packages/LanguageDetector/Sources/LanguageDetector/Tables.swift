import Foundation

/// 키 길이별로 정렬한 고정 폭 표(tools/build_tables.swift가 만든다). mmap한 바이트를 바로 이진 탐색한다.
/// 머리: u32 묶음 수, 묶음마다 u32 키 길이·항목 수·시작 위치. 항목: 키 + 값.
struct Table: Sendable {
    private let data: Data
    private let valueSize: Int
    private let groups: [Int: (count: Int, offset: Int)]

    init(_ name: String, valueSize: Int) throws {
        let data = try mapped(name)
        self.data = data
        self.valueSize = valueSize
        groups = data.withUnsafeBytes { raw in
            func u32(_ at: Int) -> Int { Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt32.self))) }
            var groups: [Int: (Int, Int)] = [:]
            for i in 0..<u32(0) {
                let at = 4 + i * 12
                groups[u32(at)] = (u32(at + 4), u32(at + 8))
            }
            return groups
        }
    }

    /// 값의 첫 두 바이트(값이 더 짧으면 0으로 채움). 키가 없으면 nil.
    func value(_ key: [UInt8]) -> (UInt8, UInt8)? {
        guard let group = groups[key.count] else { return nil }
        let stride = key.count + valueSize
        return data.withUnsafeBytes { raw -> (UInt8, UInt8)? in
            var low = 0, high = group.count
            while low < high {
                let mid = (low + high) / 2
                let at = group.offset + mid * stride
                let order = key.withUnsafeBytes { memcmp(raw.baseAddress! + at, $0.baseAddress!, key.count) }
                if order == 0 {
                    return (valueSize > 0 ? raw[at + key.count] : 0, valueSize > 1 ? raw[at + key.count + 1] : 0)
                }
                if order < 0 { low = mid + 1 } else { high = mid }
            }
            return nil
        }
    }
}

struct MissingData: Error { let name: String }

func mapped(_ name: String) throws -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: "bin", subdirectory: "Data") else {
        throw MissingData(name: name)
    }
    return try Data(contentsOf: url, options: .alwaysMapped)
}

func utf16BE(_ s: some StringProtocol) -> [UInt8] { s.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] } }
