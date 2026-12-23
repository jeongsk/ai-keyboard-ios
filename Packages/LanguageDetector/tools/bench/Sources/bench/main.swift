// 메모리·시간 측정: swift build -c release && .build/release/bench <패키지>/Tests/LanguageDetectorTests/Fixtures
import Foundation
import LanguageDetector

func footprint() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return Double(info.phys_footprint) / 1_048_576
}

let fixtures = URL(fileURLWithPath: CommandLine.arguments[1])
let words = try ["ko5000.tsv", "en5000.txt"].flatMap {
    try String(contentsOf: fixtures.appendingPathComponent($0), encoding: .utf8)
        .split(whereSeparator: \.isNewline).map { String($0.split(separator: "\t").last!) }
}
let clock = ContinuousClock()
func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15 }

let before = footprint()
var start = clock.now
let detector = try LanguageDetector()
print(String(format: "init %.3f ms, +%.2f MB", ms(clock.now - start), footprint() - before))
start = clock.now
_ = detector.conversion(keys: "dkssud", typedOn: .english, previous: nil)
print(String(format: "first decision %.3f ms, +%.2f MB", ms(clock.now - start), footprint() - before))

var times: [Double] = []
times.reserveCapacity(words.count * 2)
let beforeAll = footprint()
for layout in [LanguageDetector.Layout.english, .korean] {
    for word in words {
        start = clock.now
        _ = detector.conversion(keys: word, typedOn: layout, previous: .korean)
        times.append(ms(clock.now - start))
    }
}
times.sort()
print(String(format: "%d decisions: mean %.4f ms, p99 %.4f ms, max %.4f ms", times.count,
             times.reduce(0, +) / Double(times.count), times[times.count * 99 / 100], times.last!))
print(String(format: "after all +%.2f MB (during loop %+.2f MB)", footprint() - before, footprint() - beforeAll))
let long = String(repeating: "dkssud", count: 6) + "dkss"
start = clock.now
_ = detector.conversion(keys: long, typedOn: .english, previous: nil)
print(String(format: "40-key input %.3f ms", ms(clock.now - start)))
