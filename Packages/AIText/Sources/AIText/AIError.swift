import Foundation

public enum AIError: Error, Equatable, Sendable {
    case emptyInput
    case noTextBeforeCursor
    case inputTooLong
    case contextTooLong
    case needsFullAccess
    case missingKey
    case invalidKey
    case noCredit
    case modelUnavailable
    /// 글을 보관하지 않는 조건에 맞는 제공사가 없다.
    case noProvider
    /// 404인데 모델 이름이 틀렸는지 제공사가 없는지 알 수 없다.
    case modelOrNoProvider
    /// 503인데 제공사가 없는지 잠깐의 장애인지 알 수 없다.
    case noProviderNow
    case rateLimited
    case unavailable(String)
    case refused
    case truncated
    case emptyResult
    case offline
    case timeout
    case server(Int)
    case badResponse

    public var message: String {
        switch self {
        case .emptyInput:
            "고칠 글이 없어요. 글을 입력한 뒤 다시 시도해 주세요."
        case .noTextBeforeCursor:
            "커서 앞의 글을 읽지 못했어요. 고칠 글을 선택하거나 커서를 글 끝으로 옮겨 주세요."
        case .inputTooLong:
            "글이 너무 길어요. \(AIOutput.inputLimit)자 이내로 줄여 주세요."
        case .contextTooLong:
            "이 AI가 한 번에 고치기에는 글이 길어요. 일부만 선택해 다시 시도해 주세요."
        case .needsFullAccess:
            "OpenRouter를 쓰려면 설정에서 ‘전체 접근 허용’을 켜 주세요."
        case .missingKey:
            "OpenRouter API 키가 없어요. 앱 설정에서 키를 입력해 주세요."
        case .invalidKey:
            "API 키가 올바르지 않아요. 앱 설정에서 키를 확인해 주세요."
        case .noCredit:
            "OpenRouter 크레딧이 부족해요. 충전한 뒤 다시 시도해 주세요."
        case .modelUnavailable:
            "이 모델은 쓸 수 없어요. 앱 설정에서 모델 이름을 확인해 주세요."
        case .noProvider:
            "이 모델에는 글을 보관하지 않는 제공사가 없어요. 앱의 AI 설정에서 다른 모델 이름을 입력해 주세요."
        case .modelOrNoProvider:
            "모델 이름이 틀렸거나, 이 모델에 글을 보관하지 않는 제공사가 없어요. 앱의 AI 설정에서 모델 이름을 확인하거나 바꿔 주세요."
        case .noProviderNow:
            "지금은 글을 보관하지 않는 제공사를 쓸 수 없어요. 잠시 후 다시 시도하고, 계속되면 앱의 AI 설정에서 모델을 바꿔 주세요."
        case .rateLimited:
            "요청이 너무 많아요. 잠시 후 다시 시도해 주세요."
        case .unavailable(let reason):
            reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "지금은 AI 기능을 쓸 수 없어요. 잠시 후 다시 시도해 주세요."
                : reason
        case .refused:
            "이 내용은 처리할 수 없어요. 다른 글로 다시 시도해 주세요."
        case .truncated:
            "결과가 너무 길어 중간에 끊겼어요. 글을 나눠 다시 시도해 주세요."
        case .emptyResult:
            "결과가 비어 있어요. 다시 시도해 주세요."
        case .offline:
            "인터넷에 연결되어 있지 않아요. 연결을 확인한 뒤 다시 시도해 주세요."
        case .timeout:
            "응답이 늦어 시간이 초과됐어요. 다시 시도해 주세요."
        case .server:
            "서버에 문제가 생겼어요. 잠시 후 다시 시도해 주세요."
        case .badResponse:
            "응답을 이해하지 못했어요. 다시 시도해 주세요."
        }
    }
}
