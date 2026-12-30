import KeyboardCore
import SwiftUI

@main
struct AIKeyboardApp: App {
    init() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        // 시험이 앞 상태에 기대지 않도록 설정과 저장한 단어를 비운다. 키체인은 건드리지 않는다.
        if arguments.contains("-reset") {
            for key in [SharedSettings.autoConvertKey, SharedSettings.autoCorrectKey, SharedSettings.suggestionsKey, SharedSettings.emojiHintsKey,
                        SharedSettings.spaceSwipeKey, SharedSettings.slideTypingKey, SharedSettings.doubleTapKey, SharedSettings.doubleTapIntervalKey,
                        SharedSettings.longPressKey, SharedSettings.longPressHintsKey, SharedSettings.landscapeSplitKey, SharedSettings.hapticsKey, SharedSettings.hapticStrengthKey,
                        SharedSettings.learningKey, SharedSettings.exceptionsKey, SharedSettings.clipsKey, SharedSettings.autoClipsKey,
                        SharedSettings.autoClipsStoppedKey, SharedSettings.fullAccessSeenKey,
                        SharedSettings.aiEnabledKey, SharedSettings.aiEngineRefineKey, SharedSettings.aiEngineToneKey,
                        SharedSettings.aiEngineTranslateKey, SharedSettings.aiEngineReplyKey, SharedSettings.aiModelKey, SharedSettings.aiStubKey] {
                SharedSettings.defaults.removeObject(forKey: key)
            }
            SharedSettings.userStore.save(UserDictionary())
            SharedSettings.userStore.removeAllLearned()
            SharedSettings.phraseStore.removeAll()
            TypingStore().removeAll()
        }
        // 시험용: 깨진 문구 파일을 만든다.
        if arguments.contains("-damagedPhrases") { SharedSettings.phraseStore.writeDamaged() }
        SharedSettings.applyThemeArguments(arguments)
        // 시험용 AI 결과. "-aiStub" 바로 뒤 값을 쓴다.
        if let index = arguments.firstIndex(of: "-aiStub"), index + 1 < arguments.count {
            // 실행 인자는 줄바꿈에서 잘려 "\\n"으로 적어 받는다.
            SharedSettings.aiStub = arguments[index + 1].replacing("\\n", with: "\n")
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                // 시험용 입력 칸 화면. launch argument로만 보인다.
                if ProcessInfo.processInfo.arguments.contains("-fields") {
                    FieldsView()
                } else if ProcessInfo.processInfo.arguments.contains("-lines") {
                    LinesView()
                } else {
                    ContentView()
                }
            }
            .preferredColorScheme(forceLight ? .light : nil)
        }
    }

    /// 시험용: 시스템이 어두워도 이 창만 밝게 강제한다.
    private var forceLight: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-forceLight")
        #else
        false
        #endif
    }
}

struct ContentView: View {
    @AppStorage(SharedSettings.autoConvertKey, store: SharedSettings.defaults) private var autoConvert = true
    @AppStorage(SharedSettings.hapticsKey, store: SharedSettings.defaults) private var haptics = true
    @AppStorage(SharedSettings.hapticStrengthKey, store: SharedSettings.defaults) private var hapticStrength = HapticStrength.medium
    @AppStorage(SharedSettings.autoCorrectKey, store: SharedSettings.defaults) private var autoCorrect = true
    @AppStorage(SharedSettings.suggestionsKey, store: SharedSettings.defaults) private var suggestions = true
    @AppStorage(SharedSettings.emojiHintsKey, store: SharedSettings.defaults) private var emojiHints = true
    @AppStorage(SharedSettings.landscapeSplitKey, store: SharedSettings.defaults) private var landscapeSplit = true
    @AppStorage(SharedSettings.spaceSwipeKey, store: SharedSettings.defaults) private var spaceSwipe = true
    @AppStorage(SharedSettings.doubleTapKey, store: SharedSettings.defaults) private var doubleTap = false
    @AppStorage(SharedSettings.doubleTapIntervalKey, store: SharedSettings.defaults) private var doubleTapInterval = DoubleTapInterval.medium
    @AppStorage(SharedSettings.longPressKey, store: SharedSettings.defaults) private var longPress = true
    @AppStorage(SharedSettings.longPressHintsKey, store: SharedSettings.defaults) private var longPressHints = true
    @AppStorage(SharedSettings.slideTypingKey, store: SharedSettings.defaults) private var slideTyping = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var exceptions = SharedSettings.exceptions
    @State private var sample = ""

    private func playHaptic() {
        UIImpactFeedbackGenerator(style: hapticStrength.style).impactOccurred()
    }

    /// 예: 버전 1.1.0 (2)
    private static var versionText: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "버전 \(version) (\(build))"
    }
    private static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }

    var body: some View {
        NavigationStack {
            Form {
                Section("써 보기") {
                    TextField("여기에 입력해 보세요", text: $sample, axis: .vertical)
                        .lineLimit(3...6)
                        .accessibilityIdentifier("sample")
                    Button("지우기") { sample = "" }
                        .accessibilityIdentifier("clearSample")
                }
                Section {
                    Button("설정 열기") {
                        openURL(URL(string: UIApplication.openSettingsURLString)!)
                    }
                } header: {
                    Text("켜는 방법")
                } footer: {
                    Text("설정 › 일반 › 키보드 › 키보드 › 새로운 키보드 추가에서 ‘AI 키보드’를 고릅니다. 진동과 예외 단어 저장에는 ‘전체 접근 허용’이 필요합니다. 입력할 때 지구본 키를 길게 눌러 AI 키보드로 바꿉니다.")
                }
                Section {
                    Toggle("한/영 자동 변환", isOn: $autoConvert)
                    Toggle("가로 화면에서 자판 나누기", isOn: $landscapeSplit)
                        .accessibilityIdentifier("landscapeSplit")
                    Toggle("스페이스 밀어 한/영 전환", isOn: $spaceSwipe)
                    Toggle("자동 교정", isOn: $autoCorrect)
                    Toggle("추천 단어", isOn: $suggestions)
                    if suggestions {
                        Toggle("추천 줄에 이모지", isOn: $emojiHints)
                            .accessibilityIdentifier("emojiHints")
                    }
                }
                Section {
                    Toggle("길게 눌러 숫자·기호", isOn: $longPress)
                        .accessibilityIdentifier("longPress")
                    if longPress {
                        Toggle("키에 작게 표시", isOn: $longPressHints)
                            .accessibilityIdentifier("longPressHints")
                    }
                } footer: {
                    Text("글자 키를 길게 누르면 윗줄은 숫자, 나머지 줄은 기호가 됩니다. 예: ㄱ은 4, ㅊ은 ?, ㅍ은 !. 숫자나 기호가 뜬 뒤 다른 키로 밀면 그 키의 글자가 들어갑니다.")
                }
                Section {
                    Toggle("두 번 눌러 쌍자음·ㅒ·ㅖ", isOn: $doubleTap)
                        .accessibilityIdentifier("doubleTap")
                    if doubleTap {
                        Picker("두 번 누르기 간격", selection: $doubleTapInterval) {
                            ForEach(DoubleTapInterval.allCases, id: \.self) { Text($0.title) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("doubleTapInterval")
                    }
                } footer: {
                    Text("ㅂ, ㅈ, ㄷ, ㄱ, ㅅ을 빠르게 두 번 누르면 ㅃ, ㅉ, ㄸ, ㄲ, ㅆ이 되고, ㅐ와 ㅔ는 ㅒ와 ㅖ가 됩니다. ‘학교’처럼 같은 자음이 이어지는 말은 단어 사전으로 가려 그대로 둡니다. 잘못 바뀌면 조금 천천히 누르거나 간격을 짧게 고르세요.")
                }
                Section {
                    Toggle("슬라이드 입력", isOn: $slideTyping)
                        .accessibilityIdentifier("slideTyping")
                } footer: {
                    Text("손가락을 떼지 않고 글자 위를 차례로 지나면 단어를 넣습니다. 쌍자음은 shift 없이 같은 키를 지나면 됩니다. 지우기를 한 번 누르면 방금 넣은 단어가 지워집니다. VoiceOver를 켠 동안과 주소·이메일·숫자 칸에서는 쓰지 않습니다.")
                }
                Section {
                    Toggle("키 진동", isOn: $haptics)
                    if haptics {
                        Picker("진동 세기", selection: $hapticStrength) {
                            ForEach(HapticStrength.allCases, id: \.self) { Text($0.title) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("hapticStrength")
                        Button("진동 시험") { playHaptic() }
                            .accessibilityIdentifier("testHaptic")
                    }
                } footer: {
                    Text("키보드 진동은 ‘전체 접근 허용’이 켜져 있어야 울립니다. ‘진동 시험’도 울리지 않으면 설정 › 사운드 및 햅틱에서 ‘시스템 햅틱’을 확인하세요.")
                }
                .onChange(of: hapticStrength) { playHaptic() }
                Section {
                    NavigationLink("키보드 테마") { ThemeSettingsView() }
                        .accessibilityIdentifier("themeSettings")
                    NavigationLink("사용자 사전") { UserDictionaryView() }
                        .accessibilityIdentifier("userDictionary")
                    NavigationLink("자주 쓰는 문구") { PhrasesView() }
                        .accessibilityIdentifier("phrases")
                    NavigationLink("타자 연습") { TypingPracticeView() }
                        .accessibilityIdentifier("typingPractice")
                    NavigationLink("담아 둔 글") { ClipSettingsView() }
                        .accessibilityIdentifier("clips")
                    NavigationLink("AI") { AISettingsView() }
                        .accessibilityIdentifier("aiSettings")
                    NavigationLink("백업과 복원") { BackupView() }
                        .accessibilityIdentifier("backup")
                }
                Section {
                    if exceptions.isEmpty {
                        Text("없음").foregroundStyle(.secondary)
                    }
                    ForEach(exceptions, id: \.self) { Text($0) }
                        .onDelete { offsets in
                            exceptions.remove(atOffsets: offsets)
                            SharedSettings.exceptions = exceptions
                        }
                } header: {
                    Text("예외 단어")
                } footer: {
                    Text("자동 변환을 되돌린 단어입니다. 다시 바꾸지 않습니다. 왼쪽으로 밀어 지웁니다.")
                }
                Section {
                    NavigationLink {
                        ChangelogView(version: Self.version, versionText: Self.versionText)
                    } label: {
                        LabeledContent("업데이트 내역") {
                            Text(Self.versionText).accessibilityIdentifier("appVersion")
                        }
                    }
                    .accessibilityIdentifier("changelog")
                }
            }
            .navigationTitle("AI 키보드")
            .scrollDismissesKeyboard(.interactively)
            // 키보드에서 되돌린 단어는 다시 읽어야 보인다.
            .refreshable { exceptions = SharedSettings.exceptions }
            .onChange(of: sample) { exceptions = SharedSettings.exceptions }
            .onChange(of: scenePhase) { exceptions = SharedSettings.exceptions }
            // 백업을 가져온 뒤 돌아왔을 때.
            .onAppear { exceptions = SharedSettings.exceptions }
        }
    }
}

private struct FieldsView: View {
    @State private var url = ""
    @State private var email = ""
    @State private var number = ""
    @State private var search = ""
    @State private var message = ""
    @State private var plain = ""
    @State private var phone = ""

    var body: some View {
        Form {
            TextField("URL", text: $url).keyboardType(.URL).accessibilityIdentifier("url")
            TextField("이메일", text: $email).keyboardType(.emailAddress).accessibilityIdentifier("email")
            TextField("숫자", text: $number).keyboardType(.numberPad).accessibilityIdentifier("number")
            TextField("검색", text: $search).submitLabel(.search).accessibilityIdentifier("search")
            TextField("전송", text: $message).submitLabel(.send).accessibilityIdentifier("send")
            TextField("교정 끔", text: $plain).autocorrectionDisabled().accessibilityIdentifier("noCorrection")
            TextField("전화번호", text: $phone).textContentType(.telephoneNumber).accessibilityIdentifier("phone")
        }
    }
}

/// 시험용: 커서를 위아래로 옮겨 볼 여러 줄 칸.
private struct LinesView: View {
    @State private var text = ProcessInfo.processInfo.environment["LINES_TEXT"] ?? ""

    var body: some View {
        TextEditor(text: $text)
            .autocorrectionDisabled()
            .frame(height: 320)
            .accessibilityIdentifier("lines")
        Spacer()
    }
}
