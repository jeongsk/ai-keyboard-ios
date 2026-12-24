import Foundation

/// 응답의 `usage`에서 읽은 숫자. 글 내용은 담지 않는다.
public struct AIUsage: Equatable, Sendable {
    /// USD(1크레딧 = 1달러). 응답에 없으면 nil.
    public var cost: Double?
    public var inputTokens: Int
    public var outputTokens: Int

    public init(cost: Double?, inputTokens: Int, outputTokens: Int) {
        self.cost = cost
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
    }

    /// chat/completions 응답 본문에서 읽는다. `usage`가 없으면 nil.
    init?(responseBody data: Data) {
        guard let body = try? JSONDecoder().decode(Body.self, from: data), let usage = body.usage else { return nil }
        let cost = usage.cost.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        self.init(cost: cost, inputTokens: max(0, usage.prompt_tokens ?? 0),
                  outputTokens: max(0, usage.completion_tokens ?? 0))
    }

    private struct Body: Decodable {
        struct Usage: Decodable {
            let cost: Double?
            let prompt_tokens: Int?
            let completion_tokens: Int?
        }
        let usage: Usage?
    }
}

/// 하루 또는 한 달의 합계.
public struct UsageTotal: Codable, Equatable, Sendable {
    public var cost = 0.0
    public var requests = 0
    public var inputTokens = 0
    public var outputTokens = 0
    /// 응답에 비용이 없던 요청 수. 0보다 크면 실제 비용은 `cost`보다 많을 수 있다.
    public var unpricedRequests = 0

    public init() {}

    mutating func add(_ usage: AIUsage) {
        cost += usage.cost ?? 0
        requests += 1
        inputTokens += usage.inputTokens
        outputTokens += usage.outputTokens
        if usage.cost == nil { unpricedRequests += 1 }
    }

    mutating func add(_ other: UsageTotal) {
        cost += other.cost
        requests += other.requests
        inputTokens += other.inputTokens
        outputTokens += other.outputTokens
        unpricedRequests += other.unpricedRequests
    }
}

/// 이 기기에서 보낸 OpenRouter 요청의 날짜별 합계. 글, 모델 이름, 요청 시각은 저장하지 않는다.
/// 날짜는 OpenRouter 서버 값과 견줄 수 있게 UTC로 자른다.
public struct UsageLedger: @unchecked Sendable {
    public static let storageKey = "openRouterUsageByDay"
    /// 이번 달을 포함해 보관하는 달 수.
    public static let monthLimit = 13
    /// 한 프로세스 안에서 읽고 쓰는 사이에 다른 요청이 끼지 않게 한다.
    private static let lock = NSLock()

    /// UserDefaults는 여러 스레드에서 써도 된다.
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// "yyyy-MM-dd" → 합계
    public var days: [String: UsageTotal] {
        defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode([String: UsageTotal].self, from: $0) } ?? [:]
    }

    /// "yyyy-MM" → 합계. 일별 값에서 계산한다.
    public var months: [String: UsageTotal] {
        days.reduce(into: [:]) { $0[String($1.key.prefix(7)), default: UsageTotal()].add($1.value) }
    }

    public func record(_ usage: AIUsage, at date: Date = .now) {
        Self.lock.withLock {
            var days = days
            days[Self.dayKey(date), default: UsageTotal()].add(usage)
            let oldest = Self.oldestMonth(from: date)
            days = days.filter { $0.key >= oldest }
            guard let data = try? JSONEncoder().encode(days) else { return }
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    public func removeAll() {
        Self.lock.withLock { defaults.removeObject(forKey: Self.storageKey) }
    }

    public static func dayKey(_ date: Date) -> String {
        let parts = utc.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    private static func oldestMonth(from date: Date) -> String {
        let parts = utc.dateComponents([.year, .month], from: date)
        let index = parts.year! * 12 + parts.month! - 1 - (monthLimit - 1)
        return String(format: "%04d-%02d", index / 12, index % 12 + 1)
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}

/// 달러 금액. 한 번 쓰는 비용이 1센트보다 작아 소수 여섯째 자리까지 보인다.
public enum USD {
    public static func text(_ value: Double) -> String {
        if value > 0, value < 0.000001 { return "$0.000001 미만" }
        let number = abs(value).formatted(.number.precision(.fractionLength(2...6)).locale(Locale(identifier: "en_US")))
        return (value < 0 ? "-$" : "$") + number
    }
}
