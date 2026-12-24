import Foundation
import Testing
@testable import AIText

private final class Box<T>: @unchecked Sendable {
    var values: [T] = []
}

private func transport(_ body: String, status: Int = 200, seen: Box<URLRequest>? = nil) -> OpenRouterClient.Transport {
    { request in
        seen?.values.append(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

private let usageJSON = #""usage":{"prompt_tokens":120,"completion_tokens":30,"total_tokens":150,"cost":0.000027,"cost_details":{"upstream_inference_cost":null}}"#

@Suite struct ResponseUsageTests {
    private func usages(_ body: String, status: Int = 200) async -> [AIUsage] {
        let box = Box<AIUsage>()
        let client = OpenRouterClient(key: "k", transport: transport(body, status: status)) { box.values.append($0) }
        _ = try? await client.run(.refine, input: "안녕")
        return box.values
    }

    @Test func countsOncePerSuccess() async {
        let body = #"{"choices":[{"message":{"content":"안녕"},"finish_reason":"stop"}],"# + usageJSON + "}"
        #expect(await usages(body) == [AIUsage(cost: 0.000027, inputTokens: 120, outputTokens: 30)])
    }

    /// 잘리거나 거부된 결과도 비용이 들었으므로 센다.
    @Test(arguments: ["length", "content_filter"]) func countsUnusableResults(reason: String) async {
        let body = #"{"choices":[{"message":{"content":"글"},"finish_reason":""# + reason + #""}],"# + usageJSON + "}"
        #expect(await usages(body).count == 1)
    }

    @Test func countsWhenCancelledAfterResponse() async {
        let box = Box<AIUsage>()
        let body = #"{"choices":[{"message":{"content":"안녕"},"finish_reason":"stop"}],"# + usageJSON + "}"
        let client = OpenRouterClient(key: "k", transport: { request in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await transport(body)(request)
        }) { box.values.append($0) }
        let task = Task { try await client.run(.refine, input: "안녕") }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(box.values.count == 1)
    }

    @Test func missingUsageIsNotCounted() async {
        #expect(await usages(#"{"choices":[{"message":{"content":"안녕"}}]}"#).isEmpty)
        #expect(await usages(#"{"error":{"code":401,"message":"x"}}"#, status: 401).isEmpty)
        #expect(await usages("not json").isEmpty)
    }

    @Test func missingOrInvalidCostIsUnknown() async {
        for cost in ["", #","cost":null"#, #","cost":-1"#] {
            let body = #"{"usage":{"prompt_tokens":5,"completion_tokens":2"# + cost + "}}"
            #expect(await usages(body) == [AIUsage(cost: nil, inputTokens: 5, outputTokens: 2)])
        }
    }
}

@Suite struct UsageLedgerTests {
    private func withLedger(_ body: (UsageLedger, UserDefaults) throws -> Void) rethrows {
        let suite = "UsageLedgerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(UsageLedger(defaults: defaults), defaults)
    }

    private let one = AIUsage(cost: 0.25, inputTokens: 10, outputTokens: 4)

    @Test func sumsByUTCDayAndMonth() {
        withLedger { ledger, _ in
            ledger.record(one, at: date("2026-12-31T23:59:59Z"))
            ledger.record(one, at: date("2026-12-31T00:00:00Z"))
            ledger.record(one, at: date("2026-12-01T12:00:00Z"))
            // 한국 시간으로는 1월 1일 오전 9시
            ledger.record(one, at: date("2027-01-01T00:00:00Z"))
            #expect(ledger.days.mapValues(\.requests) == ["2026-12-31": 2, "2026-12-01": 1, "2027-01-01": 1])
            #expect(ledger.months.mapValues(\.cost) == ["2026-12": 0.75, "2027-01": 0.25])
            #expect(ledger.months["2026-12"]?.inputTokens == 30)
            #expect(ledger.months["2026-12"]?.outputTokens == 12)
        }
    }

    @Test func unknownCostIsMarked() {
        withLedger { ledger, _ in
            ledger.record(one, at: date("2026-12-24T00:00:00Z"))
            ledger.record(AIUsage(cost: nil, inputTokens: 1, outputTokens: 1), at: date("2026-12-24T00:00:00Z"))
            let total = ledger.days["2026-12-24"]
            #expect(total?.cost == 0.25)
            #expect(total?.requests == 2)
            #expect(total?.unpricedRequests == 1)
        }
    }

    @Test func keepsThirteenMonths() {
        withLedger { ledger, _ in
            ledger.record(one, at: date("2025-11-30T00:00:00Z"))
            ledger.record(one, at: date("2025-12-01T00:00:00Z"))
            ledger.record(one, at: date("2026-12-24T00:00:00Z"))
            #expect(ledger.days.keys.sorted() == ["2025-12-01", "2026-12-24"])
        }
    }

    @Test func removesAllAndSurvivesBrokenData() {
        withLedger { ledger, defaults in
            ledger.record(one)
            ledger.removeAll()
            #expect(ledger.days.isEmpty)
            #expect(defaults.object(forKey: UsageLedger.storageKey) == nil)
            defaults.set(Data("깨짐".utf8), forKey: UsageLedger.storageKey)
            #expect(ledger.days.isEmpty)
            ledger.record(one)
            #expect(ledger.days.count == 1)
        }
    }

    @Test func concurrentRecordsAreAllCounted() {
        withLedger { ledger, _ in
            let now = date("2026-12-24T00:00:00Z")
            DispatchQueue.concurrentPerform(iterations: 50) { _ in ledger.record(one, at: now) }
            #expect(ledger.days["2026-12-24"]?.requests == 50)
        }
    }

    /// 저장하는 것은 날짜와 숫자뿐이다.
    @Test func storesOnlyNumbers() throws {
        try withLedger { ledger, defaults in
            ledger.record(one, at: date("2026-12-24T00:00:00Z"))
            let data = try #require(defaults.data(forKey: UsageLedger.storageKey))
            let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
            #expect(Array(root.keys) == ["2026-12-24"])
            #expect(root["2026-12-24"].map { Set($0.keys) }
                == ["cost", "requests", "inputTokens", "outputTokens", "unpricedRequests"])
        }
    }
}

@Suite struct OpenRouterAccountTests {
    @Test func requestsSendOnlyTheKey() async throws {
        let seen = Box<URLRequest>()
        _ = try await OpenRouterAccount(key: " k\n", transport: transport(#"{"data":{"usage":0}}"#, seen: seen)).keyInfo()
        _ = try await OpenRouterAccount(key: "k", transport: transport(#"{"data":{"total_credits":1,"total_usage":0}}"#, seen: seen)).balance()
        #expect(seen.values.map { $0.url?.absoluteString }
            == ["https://openrouter.ai/api/v1/key", "https://openrouter.ai/api/v1/credits"])
        for request in seen.values {
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
            #expect(request.allHTTPHeaderFields == ["Authorization": "Bearer k"])
        }
    }

    @Test func readsKeyInfo() async throws {
        let body = #"{"data":{"label":"x","usage":25.5,"usage_daily":1.5,"usage_weekly":3,"usage_monthly":20,"limit":100,"limit_remaining":80,"limit_reset":"monthly","is_free_tier":false}}"#
        let info = try await OpenRouterAccount(key: "k", transport: transport(body)).keyInfo()
        #expect(info.usage == 25.5)
        #expect(info.usageDaily == 1.5)
        #expect(info.usageMonthly == 20)
        #expect(info.limit == 100)
        #expect(info.limitRemaining == 80)
        #expect(info.limitReset == "monthly")
    }

    @Test func noLimit() async throws {
        let body = #"{"data":{"usage":0,"limit":null,"limit_remaining":null,"limit_reset":null}}"#
        let info = try await OpenRouterAccount(key: "k", transport: transport(body)).keyInfo()
        #expect(info.limit == nil && info.limitRemaining == nil && info.usageDaily == nil)
    }

    @Test func balance() async throws {
        let body = #"{"data":{"total_credits":20,"total_usage":7.75}}"#
        #expect(try await OpenRouterAccount(key: "k", transport: transport(body)).balance() == .available(12.25))
        #expect(try await OpenRouterAccount(key: "k", transport: transport("{}", status: 403)).balance() == .notAllowed)
    }

    @Test func errors() async {
        let cases: [(Int, String, AIError)] = [
            (401, "", .invalidKey), (403, "", .server(403)), (429, "", .rateLimited), (500, "", .server(500)),
            (200, "{}", .badResponse), (200, "not json", .badResponse),
        ]
        for (status, body, expected) in cases {
            await #expect(throws: expected) {
                try await OpenRouterAccount(key: "k", transport: transport(body, status: status)).keyInfo()
            }
        }
        await #expect(throws: AIError.missingKey) {
            try await OpenRouterAccount(key: " ", transport: transport("{}")).keyInfo()
        }
        await #expect(throws: AIError.offline) {
            try await OpenRouterAccount(key: "k", transport: { _ in throw URLError(.notConnectedToInternet) }).keyInfo()
        }
    }
}

@Suite struct USDTests {
    @Test func smallAmountsStayVisible() {
        #expect(USD.text(0) == "$0.00")
        #expect(USD.text(0.000027) == "$0.000027")
        #expect(USD.text(0.0000001) == "$0.000001 미만")
        #expect(USD.text(1234.5) == "$1,234.50")
        #expect(USD.text(-0.5) == "-$0.50")
    }
}
