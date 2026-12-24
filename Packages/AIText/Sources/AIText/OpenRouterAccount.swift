import Foundation

/// `GET /api/v1/key`가 알려 주는 이 API 키의 사용액과 한도. 금액은 USD, 날짜 경계는 UTC.
public struct OpenRouterKeyInfo: Decodable, Equatable, Sendable {
    public let usage: Double
    public let usageDaily: Double?
    public let usageMonthly: Double?
    /// nil이면 키에 한도가 없다.
    public let limit: Double?
    /// 한도가 주기마다 초기화되면 `limit - usage`와 다르므로 서버 값을 그대로 쓴다.
    public let limitRemaining: Double?
    /// daily, weekly, monthly. nil이면 초기화하지 않는다.
    public let limitReset: String?

    enum CodingKeys: String, CodingKey {
        case usage, limit
        case usageDaily = "usage_daily"
        case usageMonthly = "usage_monthly"
        case limitRemaining = "limit_remaining"
        case limitReset = "limit_reset"
    }
}

/// 계정 잔액. 키 종류에 따라 볼 수 없을 수 있다.
public enum OpenRouterBalance: Equatable, Sendable {
    case available(Double)
    /// 403. 이 키에는 계정 잔액을 볼 권한이 없다.
    case notAllowed
}

/// 비용이 들지 않는 조회만 한다. API 키 말고는 아무것도 보내지 않는다.
public struct OpenRouterAccount: Sendable {
    private let key: String
    private let transport: OpenRouterClient.Transport

    public init(key: String, transport: @escaping OpenRouterClient.Transport = OpenRouterClient.defaultTransport) {
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.transport = transport
    }

    public func keyInfo() async throws -> OpenRouterKeyInfo {
        let (data, status) = try await get("key")
        guard status == 200 else { throw Self.error(status) }
        return try Self.decode(OpenRouterKeyInfo.self, from: data)
    }

    public func balance() async throws -> OpenRouterBalance {
        let (data, status) = try await get("credits")
        if status == 403 { return .notAllowed }
        guard status == 200 else { throw Self.error(status) }
        let credits = try Self.decode(Credits.self, from: data)
        return .available(credits.total_credits - credits.total_usage)
    }

    private func get(_ path: String) async throws -> (Data, Int) {
        guard !key.isEmpty else { throw AIError.missingKey }
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/\(path)")!)
        request.timeoutInterval = 30
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await OpenRouterClient.send(request, with: transport)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
        return (data, http.statusCode)
    }

    /// 글을 고칠 때의 안내(모델 없음, 내용 거부 등)와 뜻이 달라 따로 둔다.
    private static func error(_ status: Int) -> AIError {
        switch status {
        case 401: .invalidKey
        case 408: .timeout
        case 429: .rateLimited
        default: .server(status)
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(Envelope<T>.self, from: data) else { throw AIError.badResponse }
        return value.data
    }

    private struct Envelope<T: Decodable>: Decodable { let data: T }

    private struct Credits: Decodable {
        let total_credits: Double
        let total_usage: Double
    }
}
