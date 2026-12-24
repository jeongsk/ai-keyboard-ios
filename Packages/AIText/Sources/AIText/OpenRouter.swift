import Foundation

public struct OpenRouterClient: Sendable {
    public static let defaultModel = "anthropic/claude-haiku-5.5"

    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    /// 캐시와 쿠키를 저장하지 않고 리디렉션을 따라가지 않는 기본 전송. 사용량 조회도 이것을 쓴다.
    public static let defaultTransport: Transport = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        return transport(configuration)
    }()

    static func transport(_ configuration: URLSessionConfiguration) -> Transport {
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        return { request in
            try await session.data(for: request)
        }
    }

    private let key: String
    private let model: String
    private let transport: Transport
    private let onUsage: @Sendable (AIUsage) -> Void

    /// `onUsage`는 응답에 사용량이 있으면 부른다. 결과를 쓰지 못한 요청도 비용이 들 수 있어 실패해도 부른다.
    public init(
        key: String,
        model: String = OpenRouterClient.defaultModel,
        transport: @escaping Transport = OpenRouterClient.defaultTransport,
        onUsage: @escaping @Sendable (AIUsage) -> Void = { _ in }
    ) {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.key = trimmedKey
        self.model = trimmedModel.isEmpty ? OpenRouterClient.defaultModel : trimmedModel
        self.transport = transport
        self.onUsage = onUsage
    }

    public func request(_ task: AITask, input: String) throws -> URLRequest {
        guard !key.isEmpty else { throw AIError.missingKey }
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIError.emptyInput
        }
        guard input.count <= AIOutput.inputLimit else { throw AIError.inputTooLong }

        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            RequestBody(
                model: model,
                messages: [
                    .init(role: "system", content: task.instructions(for: input)),
                    .init(role: "user", content: task.prompt(for: input)),
                ],
                maxTokens: 4096,
                provider: .init(zdr: true, dataCollection: "deny"),
                reasoning: .init(effort: "none")
            )
        )
        return request
    }

    public func run(_ task: AITask, input: String) async throws -> String {
        let request = try request(task, input: input)
        try Task.checkCancellation()

        let (data, response) = try await Self.send(request, with: transport)
        // 그새 취소했거나 결과가 잘렸어도 비용은 들었으므로 먼저 센다.
        if let usage = AIUsage(responseBody: data) { onUsage(usage) }
        try Task.checkCancellation()

        guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
        guard http.statusCode == 200 else {
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            throw Self.error(forStatus: http.statusCode, body: root?["error"] as? [String: Any])
        }

        return try Self.parse(data, input: input)
    }

    /// 전송 오류를 AIError로 바꾼다.
    static func send(_ request: URLRequest, with transport: Transport) async throws -> (Data, URLResponse) {
        do {
            return try await transport(request)
        } catch let error as CancellationError {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .cancelled:
                throw CancellationError()
            case .timedOut:
                throw AIError.timeout
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
                 .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed,
                 .internationalRoamingOff, .callIsActive:
                throw AIError.offline
            default:
                throw AIError.server(0)
            }
        } catch {
            throw AIError.server(0)
        }
    }

    /// 서버가 보낸 글은 원인을 가리는 데만 쓰고 화면이나 로그로 내보내지 않는다.
    /// 문서에는 조건에 맞는 제공사가 없으면 503이라고 되어 있지만 404로도 온다.
    /// https://openrouter.ai/docs/api_reference/errors-and-debugging
    private static func error(forStatus code: Int, body: [String: Any]?) -> AIError {
        guard code == 404 || code == 503 else { return error(forStatus: code) }
        let message = (body?["message"] as? String)?.lowercased() ?? ""
        // 503은 잠깐의 장애일 수 있어 단정하지 않는다. 문구로 가리는 것이라 서버 글이 바뀌면 아래의 두 원인 안내로 간다.
        if code == 404, ["data policy", "data_collection", "zero data retention", "zdr"].contains(where: message.contains) {
            return .noProvider
        }
        if message.contains("not a valid model") { return .modelUnavailable }
        // 제공사가 붐비는 것은 모델을 바꿀 일이 아니다.
        let type = (body?["metadata"] as? [String: Any])?["error_type"] as? String
        if type == "provider_overloaded" { return .server(code) }
        return code == 404 ? .modelOrNoProvider : .noProviderNow
    }

    private static func error(forStatus code: Int) -> AIError {
        switch code {
        case 400: .modelUnavailable
        case 404: .modelOrNoProvider
        case 401: .invalidKey
        case 402: .noCredit
        case 403: .refused
        case 408: .timeout
        case 429: .rateLimited
        default: .server(code)
        }
    }

    private static func error(in object: [String: Any]) -> AIError? {
        let code = object["code"]
        guard let number = code as? Int ?? (code as? String).flatMap(Int.init) else { return nil }
        return error(forStatus: number, body: object)
    }

    private static func parse(_ data: Data, input: String) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIError.badResponse
        }

        if let errorObject = root["error"] as? [String: Any] {
            if let mapped = error(in: errorObject) {
                throw mapped
            }
            throw AIError.badResponse
        }

        guard let choices = root["choices"] as? [[String: Any]],
              let first = choices.first else {
            throw AIError.badResponse
        }

        if let choiceError = first["error"] {
            if let object = choiceError as? [String: Any] {
                if let mapped = error(in: object) {
                    throw mapped
                }
                throw AIError.badResponse
            }
            throw AIError.badResponse
        }

        if let reason = first["finish_reason"] as? String {
            if reason == "length" { throw AIError.truncated }
            if reason == "content_filter" { throw AIError.refused }
        }

        guard let message = first["message"] as? [String: Any] else {
            throw AIError.badResponse
        }
        let content: String
        if let value = message["content"] as? String {
            content = value
        } else if message["content"] == nil || message["content"] is NSNull {
            throw AIError.emptyResult
        } else {
            throw AIError.badResponse
        }
        return try AIOutput.clean(content, input: input)
    }
}

/// 다른 주소로 글과 키를 다시 보내지 않는다. 3xx 응답은 그대로 오류가 된다.
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

private struct RequestBody: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    /// 필드: https://openrouter.ai/docs/guides/routing/provider-selection
    struct Provider: Encodable {
        let zdr: Bool
        let dataCollection: String

        enum CodingKeys: String, CodingKey {
            case zdr
            case dataCollection = "data_collection"
        }
    }

    struct Reasoning: Encodable {
        let effort: String
    }

    let model: String
    let messages: [Message]
    let maxTokens: Int
    let provider: Provider
    let reasoning: Reasoning

    enum CodingKeys: String, CodingKey {
        case model, messages, provider, reasoning
        case maxTokens = "max_tokens"
    }
}
