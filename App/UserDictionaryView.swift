import KeyboardCore
import SwiftUI

struct UserDictionaryView: View {
    @AppStorage(SharedSettings.learningKey, store: SharedSettings.defaults) private var learning = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var dictionary = SharedSettings.userStore.dictionary
    @State private var learned = SharedSettings.userStore.learned
    @State private var pairCount = SharedSettings.userStore.pairs.count
    @State private var search = ""
    @State private var newWord = ""
    /// 추가하거나 고치는 줄임말. 고치는 중이면 `editing`이 원래 줄임말이다.
    @State private var short = ""
    @State private var long = ""
    @State private var editing: String?
    @State private var confirmingClear = false

    private func matches(_ text: String) -> Bool {
        search.isEmpty || text.localizedCaseInsensitiveContains(search)
    }

    private var words: [String] { dictionary.words.filter(matches) }
    private var shortcuts: [String] {
        dictionary.shortcuts.keys.filter { matches($0) || matches(dictionary.shortcuts[$0]!) }.sorted()
    }
    private var learnedWords: [String] {
        learned.keys.filter(matches).sorted { (learned[$0]!, $1) > (learned[$1]!, $0) }
    }

    var body: some View {
        Form {
            Section("단어") {
                HStack {
                    TextField("새 단어", text: $newWord)
                        .accessibilityIdentifier("newWord")
                        .onSubmit(addWord)
                    Button("추가", action: addWord)
                        .accessibilityIdentifier("addWord")
                }
                ForEach(words, id: \.self) { Text($0) }
                    .onDelete { offsets in
                        let removed = offsets.map { words[$0] }
                        dictionary.words.removeAll { removed.contains($0) }
                        save()
                    }
            }
            Section {
                TextField("줄임말 (예: ㅈㅅ)", text: $short)
                    .accessibilityIdentifier("shortcut")
                TextField("풀어 쓴 글 (예: 죄송합니다)", text: $long)
                    .accessibilityIdentifier("phrase")
                Button(editing == nil ? "줄임말 추가" : "줄임말 저장", action: saveShortcut)
                    .accessibilityIdentifier("saveShortcut")
                ForEach(shortcuts, id: \.self) { key in
                    Button {
                        (short, long, editing) = (key, dictionary.shortcuts[key]!, key)
                    } label: {
                        LabeledContent(key, value: dictionary.shortcuts[key]!)
                    }
                    .tint(.primary)
                }
                .onDelete { offsets in
                    for key in offsets.map({ shortcuts[$0] }) { dictionary.shortcuts[key] = nil }
                    save()
                }
            } header: {
                Text("줄임말")
            } footer: {
                Text("줄임말을 치고 스페이스를 누르면 풀어 쓴 글로 바뀝니다. 목록을 누르면 고칠 수 있습니다.")
            }
            Section {
                Toggle("자주 쓰는 단어 기억하기", isOn: $learning)
                    .accessibilityIdentifier("learning")
                ForEach(learnedWords, id: \.self) { word in
                    LabeledContent(word, value: "\(learned[word]!)회")
                }
                .onDelete { offsets in
                    let store = SharedSettings.userStore
                    for word in offsets.map({ learnedWords[$0] }) { store.removeLearned(word) }
                    learned = store.learned
                    pairCount = store.pairs.count
                }
                if !learned.isEmpty || pairCount > 0 {
                    Button("모두 지우기", role: .destructive) { confirmingClear = true }
                        .accessibilityIdentifier("clearLearned")
                }
                if pairCount > 0 {
                    LabeledContent("이어 쓴 단어 조합", value: "\(pairCount)개")
                        .accessibilityIdentifier("learnedPairs")
                }
            } header: {
                Text("자주 쓰는 단어")
            } footer: {
                Text("켜면 단어와 친 횟수, 이어 쓴 두 단어와 그 횟수를 이 아이폰에만 저장해 추천에 씁니다. 문장, 시각, 앱 이름은 저장하지 않지만, 단어 조합으로 쓴 내용을 일부 짐작할 수 있습니다. 단어를 지우면 그 단어가 든 조합도 지워집니다. 끄면 더 저장하지 않고 추천에도 쓰지 않습니다.")
            }
        }
        .navigationTitle("사용자 사전")
        .searchable(text: $search, prompt: "검색")
        .scrollDismissesKeyboard(.interactively)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .confirmationDialog("자주 쓰는 단어와 단어 조합을 모두 지울까요?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("모두 지우기", role: .destructive) {
                SharedSettings.userStore.removeAllLearned()
                learned = [:]
                pairCount = 0
            }
            .accessibilityIdentifier("confirmClearLearned")
        }
        .refreshable { reload() }
        .onChange(of: scenePhase) { reload() }
        .onAppear(perform: reload)
    }

    private func reload() {
        dictionary = SharedSettings.userStore.dictionary
        learned = SharedSettings.userStore.learned
        pairCount = SharedSettings.userStore.pairs.count
    }

    private func save() { SharedSettings.userStore.save(dictionary) }

    private func addWord() {
        let word = newWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, !dictionary.words.contains(word) else { return }
        dictionary.words.insert(word, at: 0)
        newWord = ""
        save()
    }

    private func saveShortcut() {
        let key = short.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !long.isEmpty else { return }
        if let editing { dictionary.shortcuts[editing] = nil }
        dictionary.shortcuts[key] = long
        (short, long, editing) = ("", "", nil)
        save()
    }
}
