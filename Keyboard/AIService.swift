import AIText
import Foundation
import FoundationModels

/// AI 요청을 한 엔진으로만 실행한다. 실패해도 다른 엔진으로 몰래 넘기지 않는다.
enum AIService {
    /// 요청을 보내기 전에 알 수 있는 준비 상태. OpenRouter는 키가 있어야 한다.
    static func isReady(_ engine: AIEngine) -> Bool {
        #if DEBUG
        if SharedSettings.aiStub != nil { return true }
        #endif
        return engine != .openRouter || KeychainStore.readOpenRouterKey()?.isEmpty == false
    }

    static func run(task: AITask, input: String, engine: AIEngine, hasFullAccess: Bool) async throws -> String {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AIError.emptyInput }
        guard input.count <= AIOutput.inputLimit else { throw AIError.inputTooLong }

        // 다듬기는 어느 엔진이든 맞춤법 규칙을 앞뒤에 건다.
        return try await task.rewrite(input, spelling: SuggestionEngine.spelling) { input in
            try await generate(task: task, input: input, engine: engine, hasFullAccess: hasFullAccess)
        }
    }

    private static func generate(task: AITask, input: String, engine: AIEngine,
                                 hasFullAccess: Bool) async throws -> String {
        #if DEBUG
        if let stub = SharedSettings.aiStub {
            try await Task.sleep(for: .milliseconds(500))
            if stub == "error" { throw AIError.offline }
            // OpenRouter를 골랐으면 가짜 응답으로 사용량 기록까지 거친다. 네트워크는 쓰지 않는다.
            if engine == .openRouter {
                guard hasFullAccess else { throw AIError.needsFullAccess }
                return try await openRouter(key: "stub", transport: stubTransport(stub)).run(task, input: input)
            }
            return stub
        }
        #endif

        switch engine {
        case .apple:
            return try await runApple(task: task, input: input)
        case .openRouter:
            // 전체 접근 허용과 키가 없으면 요청을 보내지 않는다.
            guard hasFullAccess else { throw AIError.needsFullAccess }
            guard let key = KeychainStore.readOpenRouterKey(), !key.isEmpty else { throw AIError.missingKey }
            return try await openRouter(key: key).run(task, input: input)
        }
    }

    /// 응답의 비용과 토큰 수만 날짜별 합계에 더한다.
    private static func openRouter(
        key: String, transport: @escaping OpenRouterClient.Transport = OpenRouterClient.defaultTransport
    ) -> OpenRouterClient {
        OpenRouterClient(key: key, model: SharedSettings.aiModel, transport: transport) { usage in
            UsageLedger(defaults: SharedSettings.defaults).record(usage)
        }
    }

    #if DEBUG
    private static func stubTransport(_ text: String) -> OpenRouterClient.Transport {
        { request in
            let body: [String: Any] = [
                "choices": [["message": ["content": text], "finish_reason": "stop"]],
                "usage": ["prompt_tokens": 120, "completion_tokens": 30, "cost": 0.000027],
            ]
            return (try JSONSerialization.data(withJSONObject: body),
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }
    #endif

    private static func runApple(task: AITask, input: String) async throws -> String {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        switch model.availability {
        case .available:
            break
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                throw AIError.unavailable("이 기기에서는 Apple Intelligence를 쓸 수 없어요.")
            case .appleIntelligenceNotEnabled:
                throw AIError.unavailable("설정에서 Apple Intelligence를 켜 주세요.")
            case .modelNotReady:
                throw AIError.unavailable("Apple Intelligence 모델을 준비 중이에요. 잠시 후 다시 시도해 주세요.")
            @unknown default:
                throw AIError.unavailable("지금은 Apple Intelligence를 쓸 수 없어요.")
            }
        }

        let session = LanguageModelSession(model: model, instructions: task.instructions(for: input))
        do {
            let response = try await session.respond(to: task.prompt(for: input),
                                                     options: GenerationOptions(temperature: 0.2))
            return try AIOutput.clean(response.content, input: input)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as AIError {
            throw error
        } catch let error as LanguageModelError {
            switch error {
            case .contextSizeExceeded:
                throw AIError.contextTooLong
            case .guardrailViolation, .refusal:
                throw AIError.refused
            case .rateLimited:
                throw AIError.rateLimited
            case .timeout:
                throw AIError.timeout
            case .unsupportedLanguageOrLocale:
                throw AIError.unavailable("이 언어는 Apple Intelligence에서 지원하지 않아요.")
            default:
                throw AIError.badResponse
            }
        } catch {
            throw AIError.badResponse
        }
    }
}
