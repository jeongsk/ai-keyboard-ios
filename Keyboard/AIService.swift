import AIText
import Foundation
import FoundationModels

/// AI 요청을 한 엔진으로만 실행한다. 실패해도 다른 엔진으로 몰래 넘기지 않는다.
enum AIService {
    static func run(task: AITask, input: String, engine: AIEngine, hasFullAccess: Bool) async throws -> String {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AIError.emptyInput }
        guard input.count <= AIOutput.inputLimit else { throw AIError.inputTooLong }

        #if DEBUG
        if let stub = SharedSettings.aiStub {
            try await Task.sleep(for: .milliseconds(500))
            if stub == "error" { throw AIError.offline }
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
            let client = OpenRouterClient(key: key, model: SharedSettings.aiModel)
            return try await client.run(task, input: input)
        }
    }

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
