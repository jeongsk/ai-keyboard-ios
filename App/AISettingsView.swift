import AIText
import Security
import SwiftUI

struct AISettingsView: View {
    @AppStorage(SharedSettings.aiEnabledKey, store: SharedSettings.defaults) private var aiEnabled = true
    @AppStorage(SharedSettings.aiEngineRefineKey, store: SharedSettings.defaults) private var refineEngine = AIEngine.apple.rawValue
    @AppStorage(SharedSettings.aiEngineToneKey, store: SharedSettings.defaults) private var toneEngine = AIEngine.apple.rawValue
    @AppStorage(SharedSettings.aiEngineTranslateKey, store: SharedSettings.defaults) private var translateEngine = AIEngine.apple.rawValue
    @AppStorage(SharedSettings.aiEngineReplyKey, store: SharedSettings.defaults) private var replyEngine = AIEngine.openRouter.rawValue
    @AppStorage(SharedSettings.aiModelKey, store: SharedSettings.defaults) private var model = OpenRouterClient.defaultModel
    @State private var keyInput = ""
    @State private var hasKey = false
    @State private var keyError: String?
    @State private var checkingKey = false
    /// 이 화면을 연 뒤 확인한 결과. 저장하지 않는다.
    @State private var keyCheck: KeyCheck?
    /// `keyCheck`가 저장한 키가 아니라 입력 칸에 있는 키의 결과인지.
    @State private var checkedInput = false

    private enum KeyCheck: Equatable {
        case valid
        /// 틀린 키인지 알 수 없다(연결 없음, 서버 문제).
        case unknown(String)
    }

    var body: some View {
        Form {
            Section {
                Toggle("AI 사용", isOn: $aiEnabled)
                    .accessibilityIdentifier("aiEnabled")
            } footer: {
                Text("끄면 키보드의 AI 버튼이 사라집니다.")
            }
            Section {
                Picker("다듬기", selection: $refineEngine) {
                    ForEach(AIEngine.allCases, id: \.self) { engine in
                        Text(engine.title).tag(engine.rawValue)
                    }
                }
                .accessibilityIdentifier("aiEngineRefine")
                Picker("말투", selection: $toneEngine) {
                    ForEach(AIEngine.allCases, id: \.self) { engine in
                        Text(engine.title).tag(engine.rawValue)
                    }
                }
                .accessibilityIdentifier("aiEngineTone")
                Picker("번역", selection: $translateEngine) {
                    ForEach(AIEngine.allCases, id: \.self) { engine in
                        Text(engine.title).tag(engine.rawValue)
                    }
                }
                .accessibilityIdentifier("aiEngineTranslate")
                Picker("답장", selection: $replyEngine) {
                    ForEach(AIEngine.allCases, id: \.self) { engine in
                        Text(engine.title).tag(engine.rawValue)
                    }
                }
                .accessibilityIdentifier("aiEngineReply")
            } header: {
                Text("기능별 AI")
            } footer: {
                Text("답장은 받은 메시지를 복사하고 키보드의 AI › 답장에서 ‘붙여넣기’를 누르면 최대 3개를 제안합니다. ‘전체 접근 허용’이 필요합니다. Apple Intelligence는 받은 질문을 되풀이하는 일이 있어 OpenRouter가 기본입니다.")
            }
            Section {
                SecureField("OpenRouter API 키", text: $keyInput)
                    .accessibilityIdentifier("openRouterKey")
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .disabled(checkingKey)
                    .onChange(of: keyInput) {
                        // 고친 키에 앞 결과가 남아 보이지 않게 한다.
                        if checkedInput { checkedInput = false; keyCheck = nil }
                    }
                if hasKey {
                    Text(keyCheck == .valid && !checkedInput ? "저장됨 · 유효한 키예요" : "저장됨")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("openRouterKeyStatus")
                }
                if keyCheck == .valid, checkedInput {
                    Text("입력한 키는 유효한 키예요. 아직 저장하지 않았습니다.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("openRouterInputValid")
                }
                if case .unknown(let reason) = keyCheck {
                    Text("키가 맞는지는 확인하지 못했어요. \(reason)")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("openRouterKeyUnknown")
                }
                if let keyError {
                    Text(keyError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("openRouterKeyError")
                }
                if checkingKey {
                    HStack {
                        ProgressView()
                        Text("키를 확인하는 중…").foregroundStyle(.secondary)
                    }
                }
                Button("키 확인", action: checkKey)
                    .disabled(checkingKey || (!hasKey && trimmedInput.isEmpty))
                    .accessibilityIdentifier("checkOpenRouterKey")
                Button("확인하고 저장", action: saveKey)
                    .disabled(checkingKey)
                    .accessibilityIdentifier("saveOpenRouterKey")
                if hasKey {
                    Button("삭제", role: .destructive, action: deleteKey)
                        .disabled(checkingKey)
                        .accessibilityIdentifier("deleteOpenRouterKey")
                }
                TextField("모델", text: $model)
                    .accessibilityIdentifier("aiModel")
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            } header: {
                Text("OpenRouter")
            } footer: {
                Text("OpenRouter를 고르면 버튼을 눌렀을 때 고칠 글이, 답장은 붙여 넣은 상대방의 메시지가 OpenRouter와 모델 제공사로 전송되고 유료입니다. 글을 보관하지 않는 제공사만 쓰도록 요청합니다. OpenRouter를 쓰려면 설정에서 ‘전체 접근 허용’이 필요합니다. Apple Intelligence는 기기 안에서 처리합니다. API 키는 이 기기의 키체인에만 저장합니다. 키를 확인할 때는 키만 OpenRouter로 보내며 비용이 들지 않습니다.")
            }
            Section {
                NavigationLink("OpenRouter 사용량") { OpenRouterUsageView() }
                    .accessibilityIdentifier("openRouterUsage")
            }
        }
        .navigationTitle("AI")
        .scrollDismissesKeyboard(.interactively)
        .onAppear { hasKey = KeychainStore.readOpenRouterKey() != nil }
    }

    private var trimmedInput: String { keyInput.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func saveKey() {
        let key = trimmedInput
        guard !key.isEmpty else {
            keyError = "API 키를 입력해 주세요."
            return
        }
        check(key) { result in
            if KeychainStore.saveOpenRouterKey(key) == errSecSuccess {
                checkedInput = false
                keyInput = ""
                hasKey = true
                keyCheck = result
            } else {
                keyError = "키를 저장하지 못했어요. 다시 시도해 주세요."
            }
        }
    }

    /// 입력한 키가 있으면 저장하지 않고 그 키를, 없으면 저장한 키를 확인한다.
    private func checkKey() {
        let input = trimmedInput
        guard let key = input.isEmpty ? KeychainStore.readOpenRouterKey() : input else {
            keyError = "저장한 키를 읽지 못했어요. 다시 입력해 주세요."
            return
        }
        check(key) { result in
            checkedInput = !input.isEmpty
            keyCheck = result
        }
    }

    /// OpenRouter가 틀렸다고 한 키면 오류만 보이고 `done`을 부르지 않는다. 저장한 키는 그대로 둔다.
    private func check(_ key: String, done: @escaping (KeyCheck) -> Void) {
        keyError = nil
        keyCheck = nil
        checkingKey = true
        Task {
            defer { checkingKey = false }
            do {
                _ = try await account(key).keyInfo()
                done(.valid)
            } catch AIError.invalidKey {
                keyError = "OpenRouter가 이 키를 받아 주지 않아요. 키를 다시 확인해 주세요."
            } catch {
                done(.unknown((error as? AIError)?.message ?? "잠시 뒤 다시 확인해 주세요."))
            }
        }
    }

    private func account(_ key: String) -> OpenRouterAccount {
        #if DEBUG
        if let stub = KeyStub.account { return stub }
        #endif
        return OpenRouterAccount(key: key)
    }

    private func deleteKey() {
        let status = KeychainStore.deleteOpenRouterKey()
        if status == errSecSuccess || status == errSecItemNotFound {
            keyInput = ""
            hasKey = false
            keyError = nil
            keyCheck = nil
        } else {
            keyError = "키를 삭제하지 못했어요. 다시 시도해 주세요."
        }
    }
}

#if DEBUG
/// 화면 시험용. "-keyStub valid|invalid|offline"이면 네트워크를 쓰지 않는다. 키체인은 그대로 쓴다.
private enum KeyStub {
    static var account: OpenRouterAccount? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-keyStub"), index + 1 < arguments.count else { return nil }
        let mode = arguments[index + 1]
        return OpenRouterAccount(key: "stub") { request in
            if mode == "offline" { throw URLError(.notConnectedToInternet) }
            let body = mode == "valid" ? #"{"data":{"usage":0,"limit":null}}"# : ""
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: mode == "valid" ? 200 : 401,
                                                     httpVersion: nil, headerFields: nil)!)
        }
    }
}
#endif
