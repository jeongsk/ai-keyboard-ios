import KeyboardCore
import SwiftUI

struct PhrasesView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var phrases: [Phrase] = []
    /// 읽지 못했으면 이유. 이때는 목록을 보이지 않고 고치지 못하게 한다.
    @State private var problem: PhraseError?
    @State private var hasDamagedFiles = false
    @State private var editing: Phrase?
    @State private var adding = false
    @State private var confirmingStartOver = false
    @State private var failure: String?

    private var store: PhraseStore { SharedSettings.phraseStore }
    private var isFull: Bool { phrases.count >= PhraseStore.maxCount }

    var body: some View {
        List {
            switch problem {
            case nil: list
            case .damaged: damaged
            default: unreadable
            }
            Section {
                Text("비밀번호를 넣지 마세요. 문구는 이 iPhone 안에만 저장하고, 기기 백업에는 들어갈 수 있습니다.")
                Text("키보드에서 한/영 키를 길게 누르고 ‘문구’를 고르면 열립니다.")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            if hasDamagedFiles {
                Section {
                    Text("읽지 못한 예전 파일이 이 iPhone에 다른 이름으로 남아 있습니다. 문구가 들어 있을 수 있고, 앱을 지우면 함께 지워집니다.")
                        .font(.footnote)
                        .accessibilityIdentifier("damagedKept")
                }
            }
        }
        .navigationTitle("자주 쓰는 문구")
        .toolbar {
            if problem == nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !phrases.isEmpty { EditButton() }
                    Button("추가", systemImage: "plus") { adding = true }
                        .disabled(isFull)
                        .accessibilityIdentifier("addPhrase")
                }
            }
        }
        .sheet(isPresented: $adding) {
            PhraseEditor(phrase: nil) { new in save(phrases + [new]) }
        }
        .sheet(item: $editing) { phrase in
            PhraseEditor(phrase: phrase) { new in save(phrases.map { $0.id == new.id ? new : $0 }) }
        }
        .alert("저장하지 못했습니다", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("확인") {}
        } message: {
            Text(failure ?? "")
        }
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { if scenePhase == .active { reload() } }
    }

    @ViewBuilder private var list: some View {
        Section {
            if phrases.isEmpty {
                Text("없음").foregroundStyle(.secondary)
            }
            ForEach(Array(phrases.enumerated()), id: \.element.id) { index, phrase in
                Button {
                    editing = phrase
                } label: {
                    VStack(alignment: .leading) {
                        let titled = phrase.title.contains { !$0.isWhitespace }
                        Text(titled ? phrase.title : phrase.firstLine).lineLimit(1)
                        if titled {
                            Text(phrase.firstLine).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .tint(.primary)
                .accessibilityIdentifier("savedPhrase-\(index)")
            }
            .onDelete { offsets in
                var next = phrases
                next.remove(atOffsets: offsets)
                change(next)
            }
            .onMove { source, destination in
                var next = phrases
                next.move(fromOffsets: source, toOffset: destination)
                change(next)
            }
        } footer: {
            if isFull {
                Text("문구는 \(PhraseStore.maxCount)개까지 넣을 수 있습니다. 추가하려면 하나를 지워 주세요.")
                    .accessibilityIdentifier("phrasesFull")
            }
        }
    }

    private var unreadable: some View {
        Section {
            Text("지금은 문구를 읽을 수 없습니다. 저장한 파일은 그대로 두었습니다. 잠시 뒤 다시 읽어 주세요.")
                .accessibilityIdentifier("phrasesUnreadable")
            Button("다시 읽기", action: reload)
                .accessibilityIdentifier("reloadPhrases")
        }
    }

    private var damaged: some View {
        Section {
            Text("저장한 문구 파일이 깨져서 읽을 수 없습니다. 새로 시작하면 원래 파일은 다른 이름으로 이 iPhone에 남습니다.")
                .accessibilityIdentifier("phrasesDamaged")
            Button("새로 시작") { confirmingStartOver = true }
                .accessibilityIdentifier("startOverPhrases")
                .confirmationDialog("빈 목록으로 새로 시작할까요?", isPresented: $confirmingStartOver, titleVisibility: .visible) {
                    Button("새로 시작", role: .destructive, action: startOver)
                        .accessibilityIdentifier("confirmStartOver")
                }
        }
    }

    private func reload() {
        do {
            phrases = try store.load()
            problem = nil
        } catch {
            phrases = []
            problem = error
        }
        hasDamagedFiles = store.hasDamagedFiles
    }

    /// 저장한 뒤에만 목록을 바꾼다. 저장하지 못하면 이유를 돌려준다.
    private func save(_ next: [Phrase]) -> String? {
        do {
            phrases = try store.save(next)
            return nil
        } catch {
            return error.reason
        }
    }

    /// 목록에서 바로 지우거나 옮긴다. 실패하면 알리고 파일에서 다시 읽는다.
    private func change(_ next: [Phrase]) {
        guard let reason = save(next) else { return }
        failure = reason
        reload()
    }

    private func startOver() {
        do {
            try store.startOver()
        } catch {
            failure = error.reason
        }
        reload()
    }
}

private extension PhraseError {
    var reason: String {
        switch self {
        case .unreadable: "지금 저장한 파일을 읽을 수 없어 덮어쓰지 않았습니다."
        case .damaged: "저장한 파일이 깨져 있어 덮어쓰지 않았습니다."
        case .tooMany: "문구는 \(PhraseStore.maxCount)개까지 넣을 수 있습니다."
        case .tooLong: "내용은 1,000자까지 넣을 수 있습니다."
        case .blank: "내용을 입력해 주세요."
        case .writeFailed: "파일에 쓰지 못했습니다. 저장 공간을 확인해 주세요."
        }
    }
}

private struct PhraseEditor: View {
    @Environment(\.dismiss) private var dismiss
    private let original: Phrase?
    /// 저장하지 못하면 이유를 돌려준다. 그러면 쓴 글을 잃지 않게 화면을 닫지 않는다.
    private let onSave: (Phrase) -> String?
    @State private var title: String
    @State private var text: String
    @FocusState private var editingText: Bool
    @State private var failure: String?

    init(phrase: Phrase?, onSave: @escaping (Phrase) -> String?) {
        original = phrase
        self.onSave = onSave
        _title = State(initialValue: phrase?.title ?? "")
        _text = State(initialValue: phrase?.text ?? "")
    }

    private var count: Int { PhraseStore.normalized(text).count }
    private var isTooLong: Bool { count > PhraseStore.maxLength }
    private var isBlank: Bool { !PhraseCaret.removed(text).contains { !$0.isWhitespace } }

    /// 내용 칸을 쓰고 있으면 자판으로 친 것처럼 커서 자리에 넣고, 아니면 끝에 붙인다.
    /// 여러 줄 입력 칸은 `TextSelection`으로 커서를 옮기면 따르지 않아(iOS 27) 쓰지 않는다.
    private func insert(_ mark: String) {
        if editingText, let field = UIView.focused as? UIKeyInput {
            field.insertText(mark)
        } else {
            text += mark
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("제목 (선택)", text: $title)
                    .accessibilityIdentifier("phraseTitle")
                Section {
                    TextField("내용", text: $text, axis: .vertical)
                        .focused($editingText)
                        .lineLimit(5...12)
                        .accessibilityIdentifier("phraseBody")
                    HStack(spacing: 20) {
                        Button("오늘 날짜") { insert(PhraseDate.today.rawValue) }
                            .accessibilityIdentifier("insertToday")
                        Button("지금 시각") { insert(PhraseDate.now.rawValue) }
                            .accessibilityIdentifier("insertNow")
                        Button("커서 자리") { insert(PhraseCaret.mark) }
                            .accessibilityIdentifier("insertCaret")
                    }
                    // 기본 모양이면 줄 어디를 눌러도 둘 다 눌린다.
                    .buttonStyle(.borderless)
                } footer: {
                    VStack(alignment: .leading) {
                        Text("\(count.formatted())/\(PhraseStore.maxLength.formatted())")
                            .accessibilityIdentifier("phraseCount")
                        Text("{오늘}은 넣는 날의 날짜(예: \(PhraseDate.today.text(at: .now))), {지금}은 넣는 때의 시각(예: \(PhraseDate.now.text(at: .now)))으로 바뀝니다. {커서}를 적어 두면 넣은 뒤 커서가 그 자리로 갑니다.")
                        if isTooLong {
                            Text("내용이 1,000자를 넘어 저장할 수 없습니다.")
                                .foregroundStyle(.red)
                                .accessibilityIdentifier("phraseTooLong")
                        }
                        if let failure {
                            Text(failure)
                                .foregroundStyle(.red)
                        }
                    }
                }
            }
            .navigationTitle(original == nil ? "문구 추가" : "문구 고치기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        failure = onSave(Phrase(id: original?.id ?? UUID(), title: title, text: text))
                        if failure == nil { dismiss() }
                    }
                    .disabled(isBlank || isTooLong)
                    .accessibilityIdentifier("savePhrase")
                }
            }
        }
    }
}

private extension UIView {
    /// 지금 글을 받고 있는 뷰.
    static var focused: UIView? {
        func find(in view: UIView) -> UIView? {
            view.isFirstResponder ? view : view.subviews.lazy.compactMap(find).first
        }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).lazy.compactMap(find).first
    }
}
