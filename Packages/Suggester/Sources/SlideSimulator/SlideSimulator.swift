import Foundation
import Suggester

/// 시험에만 쓰는 합성 경로. 앱에는 넣지 않는다.
/// 판별기의 계산(키를 잇는 직선)과 다른 방식으로 만든다: 키마다 빗나가고, 앞 움직임이 끝나기 전에
/// 다음 키로 꺾어 모서리가 깎이며, 손 전체가 치우치고 흔들리고, 끝을 지나치거나 못 미친다.
public struct SlideSimulator {
    public struct Noise: Sendable {
        public var name: String
        /// 키를 노린 자리의 표준편차(pt). 키 간격은 39.5pt.
        public var aim: Double
        /// 한 움직임의 이만큼을 다음 움직임과 겹친다.
        public var overlap: Double
        /// 손 전체의 치우침과 천천히 변하는 흔들림(pt).
        public var bias: Double
        public var wander: Double

        public static let levels = [
            Noise(name: "차분하게", aim: 6, overlap: 0.15, bias: 2, wander: 1.5),
            Noise(name: "보통", aim: 10, overlap: 0.3, bias: 4, wander: 3),
            Noise(name: "거칠게", aim: 14, overlap: 0.4, bias: 6, wander: 4.5),
        ]
    }

    public struct Random: RandomNumberGenerator {
        private var state: UInt64
        public init(seed: UInt64) { state = seed }
        public mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// 402pt 폭 자판의 실제 키 자리(KeyboardView.makeKeys와 같은 식).
    public static let pitch = 39.466
    public static let centers: [Character: SlidePoint] = {
        var result: [Character: SlidePoint] = [:]
        for (row, letters) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
            let left = 201 - Double(letters.count - 1) * pitch / 2
            for (i, letter) in letters.enumerated() {
                result[letter] = SlidePoint(x: left + Double(i) * pitch, y: 73.5 + Double(row) * 54)
            }
        }
        return result
    }()

    private var random: Random
    public init(seed: UInt64) { random = Random(seed: seed) }

    private mutating func normal() -> Double {
        let u = Double.random(in: 1e-12..<1, using: &random), v = Double.random(in: 0..<1, using: &random)
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
    }

    /// `keys`는 QWERTY 글자(대문자는 같은 자리). 지나는 자리가 둘보다 적으면 nil.
    public mutating func path(keys: String, noise: Noise) -> [SlidePoint]? {
        var stops: [SlidePoint] = []
        var last: Character?
        let bx = normal() * noise.bias, by = normal() * noise.bias
        for key in keys.lowercased() where key != last {
            guard let center = Self.centers[key] else { continue }
            last = key
            stops.append(SlidePoint(x: center.x + bx + normal() * noise.aim, y: center.y + by + normal() * noise.aim))
        }
        guard stops.count >= 2 else { return nil }
        // 끝에서 가던 방향으로 지나치거나 못 미친다.
        let end = stops[stops.count - 1], before = stops[stops.count - 2]
        let far = max(hypot(end.x - before.x, end.y - before.y), 1), extra = normal() * noise.aim * 0.6
        stops[stops.count - 1] = SlidePoint(x: end.x + (end.x - before.x) / far * extra, y: end.y + (end.y - before.y) / far * extra)

        // 움직임마다 최소 저크 곡선을 쓰고 서로 겹쳐 더한다.
        var moves: [(start: Double, time: Double, dx: Double, dy: Double)] = []
        var clock = 0.0
        for (a, b) in zip(stops, stops.dropFirst()) {
            let time = (0.07 + 0.045 * log2(1 + hypot(b.x - a.x, b.y - a.y) / 30)) * Double.random(in: 0.8...1.25, using: &random)
            moves.append((clock, time, b.x - a.x, b.y - a.y))
            clock += time * (1 - noise.overlap)
        }
        let finish = moves.map { $0.start + $0.time }.max()!
        let phases = (0..<4).map { _ in Double.random(in: 0..<(2 * .pi), using: &random) }
        let speeds = (0..<4).map { _ in Double.random(in: 4...14, using: &random) }
        var points: [SlidePoint] = []
        var t = 0.0
        while true {
            var x = stops[0].x, y = stops[0].y
            for move in moves where t > move.start {
                let s = min(1, (t - move.start) / move.time)
                let done = s * s * s * (10 - 15 * s + 6 * s * s)
                x += move.dx * done
                y += move.dy * done
            }
            x += noise.wander * 0.7 * (sin(speeds[0] * t + phases[0]) + sin(speeds[1] * t + phases[1]))
            y += noise.wander * 0.7 * (sin(speeds[2] * t + phases[2]) + sin(speeds[3] * t + phases[3]))
            points.append(SlidePoint(x: (x * 3).rounded() / 3, y: (y * 3).rounded() / 3))
            if t >= finish { break }
            // 60Hz지만 가끔 한두 번 빠진다.
            t = min(finish, t + (Double.random(in: 0..<1, using: &random) < 0.08 ? 3 : 1) / 60)
        }
        return points
    }
}
