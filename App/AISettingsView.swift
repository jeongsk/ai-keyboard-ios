import AIText
import Security
import SwiftUI

struct AISettingsView: View {
    @AppStorage(SharedSettings.aiEnabledKey, store: SharedSettings.defaults) private var aiEnabled = true
    @AppStorage(SharedSettings.aiEngineRefineKey, store: SharedSettings.defaults) private var refineEngine = AIEngine.apple.rawValue
    @AppStorage(SharedSettings.aiEngineToneKey, store: SharedSettings.defaults) private var toneEngine = AIEngine.apple.rawValue
    @AppStorage(SharedSettings.aiEngineTranslateKey, store: SharedSettings.defaults) private var translateEngine = AIEngine.apple.rawValue
    @AppStorage(SharedSettings.aiModelKey, store: SharedSettings.defaults) private var model = OpenRouterClient.defaultModel
    @State private var keyInput = ""
    @State private var hasKey = false
    @State private var keyError: String?

    var body: some View {
        Form {
            Section {
                Toggle("AI 사용", isOn: $aiEnabled)
                    .accessibilityIdentifier("aiEnabled")
            } footer: {
                Text("끄면 키보드의 AI 버튼이 사라집니다.")
            }
            Section("기능별 AI") {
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
            }
            Section {
                SecureField("OpenRouter API 키", text: $keyInput)
                    .accessibilityIdentifier("openRouterKey")
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if hasKey {
                    Text("저장됨")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("openRouterKeyStatus")
                }
                if let keyError {
                    Text(keyError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("openRouterKeyError")
                }
                Button("저장", action: saveKey)
                    .accessibilityIdentifier("saveOpenRouterKey")
                if hasKey {
                    Button("삭제", role: .destructive, action: deleteKey)
                        .accessibilityIdentifier("deleteOpenRouterKey")
                }
                TextField("모델", text: $model)
                    .accessibilityIdentifier("aiModel")
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            } header: {
                Text("OpenRouter")
            } footer: {
                Text("OpenRouter를 고르면 버튼을 눌렀을 때 고칠 글이 OpenRouter와 모델 제공사로 전송되고 유료입니다. 글을 보관하지 않는 제공사만 쓰도록 요청합니다. OpenRouter를 쓰려면 설정에서 ‘전체 접근 허용’이 필요합니다. Apple Intelligence는 기기 안에서 처리합니다. API 키는 이 기기의 키체인에만 저장합니다.")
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

    private func saveKey() {
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            keyError = "API 키를 입력해 주세요."
            return
        }
        if KeychainStore.saveOpenRouterKey(key) == errSecSuccess {
            keyInput = ""
            hasKey = true
            keyError = nil
        } else {
            keyError = "키를 저장하지 못했어요. 다시 시도해 주세요."
        }
    }

    private func deleteKey() {
        let status = KeychainStore.deleteOpenRouterKey()
        if status == errSecSuccess || status == errSecItemNotFound {
            keyInput = ""
            hasKey = false
            keyError = nil
        } else {
            keyError = "키를 삭제하지 못했어요. 다시 시도해 주세요."
        }
    }
}
