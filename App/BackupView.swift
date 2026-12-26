import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// 설정, 사용자 사전, 문구를 파일 하나로 내보내고 가져온다.
struct BackupView: View {
    @State private var includesLearned = false
    @State private var file: BackupFile?
    @State private var exporting = false
    @State private var importing = false
    @State private var incoming: Incoming?
    @State private var notice: Notice?

    private struct Incoming: Identifiable {
        let id = UUID()
        let backup: Backup
    }

    private struct Notice {
        var title: String
        var text: String
    }

    var body: some View {
        Form {
            Section {
                Toggle("자주 쓰는 단어와 조합도 넣기", isOn: $includesLearned)
                    .accessibilityIdentifier("backupLearned")
                Button("백업 파일 만들기", action: export)
                    .accessibilityIdentifier("exportBackup")
            } header: {
                Text("백업")
            } footer: {
                Text("설정, 키보드 테마, 사용자 사전, 줄임말, 예외 단어, 자주 쓰는 문구를 넣습니다. 기기를 바꿀 때는 iCloud Drive처럼 새 기기에서도 열 수 있는 곳에 저장하세요. 파일은 암호화하지 않으므로 파일을 가진 사람은 내용을 볼 수 있습니다. 자주 쓰는 단어와 조합으로는 쓴 내용을 일부 짐작할 수 있어 켤 때만 넣습니다.")
            }
            Section {
                Button("백업 파일 가져오기") { importing = true }
                    .accessibilityIdentifier("importBackup")
            } header: {
                Text("복원")
            } footer: {
                Text("먼저 무엇이 들어오는지 보여 드립니다. 지금 있는 단어와 문구는 지우지 않고 합칩니다.")
            }
            Section("넣지 않는 것") {
                Text("OpenRouter API 키, 사용량 기록, 담아 둔 글, 최근 쓴 이모지, ‘저절로 담기’ 설정은 넣지 않습니다. 새 기기에서는 API 키를 다시 넣고 ‘전체 접근 허용’도 다시 켜 주세요.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("백업과 복원")
        .fileExporter(isPresented: $exporting, document: file, contentType: .json, defaultFilename: Self.fileName) { result in
            file = nil
            switch result {
            case .success: notice = Notice(title: "백업했습니다", text: "고른 곳에 파일을 저장했습니다.")
            case .failure: notice = Notice(title: "백업하지 못했습니다", text: "파일을 저장하지 못했습니다. 저장 공간과 고른 곳을 확인해 주세요.")
            }
        }
        // 가져오기는 다른 뷰에 단다. 한 뷰에 둘을 달면 하나만 열릴 수 있다.
        .background {
            Color.clear.fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url): open(url)
                case .failure: notice = Self.cannotOpen
                }
            }
        }
        .sheet(item: $incoming) { item in
            BackupImportView(backup: item.backup) { failure in
                incoming = nil
                notice = failure.map { Notice(title: "가져오지 못했습니다", text: $0) }
                    ?? Notice(title: "가져왔습니다", text: "키보드가 다음에 뜰 때 반영됩니다.")
            }
        }
        .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("확인") {}
        } message: {
            Text(notice?.text ?? "")
        }
        #if DEBUG
        .onAppear {
            // 시험용: "-importBackup" 바로 뒤 글을 고른 파일로 본다.
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-importBackup"), index + 1 < arguments.count {
                read(Data(arguments[index + 1].utf8))
            }
        }
        #endif
    }

    private static let cannotOpen = Notice(title: "가져오지 못했습니다", text: "파일을 열지 못했습니다.")

    private static var fileName: String {
        let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: .now)
        return String(format: "AI 키보드 백업 %04d-%02d-%02d", day.year!, day.month!, day.day!)
    }

    private func export() {
        do {
            let phrases = try SharedSettings.phraseStore.load()
            let saved = try SharedSettings.userStore.loadForBackup()
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
            let backup = Backup(createdAt: .now, appVersion: version, settings: BackupSetting.values, dictionary: saved.dictionary,
                                exceptions: SharedSettings.exceptions, phrases: phrases, learned: includesLearned ? saved.learned : nil)
            file = BackupFile(data: try backup.data())
            exporting = true
        } catch is PhraseError {
            notice = Notice(title: "백업하지 못했습니다", text: "자주 쓰는 문구를 읽지 못했습니다. ‘자주 쓰는 문구’ 화면을 확인해 주세요.")
        } catch {
            notice = Notice(title: "백업하지 못했습니다", text: "사용자 사전을 읽지 못했습니다. 빠진 백업을 만들지 않으려고 멈췄습니다.")
        }
    }

    private func open(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // 다 채운 백업도 몇 MB를 넘지 않는다. 엉뚱하게 큰 파일은 읽지 않는다.
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 20_000_000,
              let data = try? Data(contentsOf: url) else {
            notice = Self.cannotOpen
            return
        }
        read(data)
    }

    private func read(_ data: Data) {
        do {
            incoming = Incoming(backup: try Backup.read(data))
        } catch {
            let text = switch error {
            case .notBackup: "AI 키보드의 백업 파일이 아닙니다."
            case .newer: "더 새로운 앱에서 만든 백업입니다. 앱을 업데이트해 주세요."
            case .damaged: "백업 파일의 내용이 잘못되어 있습니다. 아무것도 바꾸지 않았습니다."
            }
            notice = Notice(title: "가져오지 못했습니다", text: text)
        }
    }
}

private struct BackupFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// 가져오기 전에 무엇이 바뀌는지 보이고 고르게 한다.
private struct BackupImportView: View {
    let backup: Backup
    /// 실패하면 이유를 넘긴다.
    let onDone: (String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var merge: BackupMerge?
    @State private var changes: [BackupSetting.Change] = []
    @State private var takesSettings = true
    @State private var takesDictionary = true
    @State private var takesPhrases = true
    @State private var takesLearned = true

    private var phrasesFit: Bool { merge?.phrasesFit ?? false }
    private var takesAny: Bool {
        (takesSettings && !changes.isEmpty) || takesDictionary || (takesPhrases && phrasesFit) || (takesLearned && backup.learned != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("만든 때") { Text(backup.createdAt, format: .dateTime.year().month().day().hour().minute()) }
                    LabeledContent("앱 버전", value: backup.appVersion)
                }
                if let merge { sections(merge) } else {
                    Text("지금 저장된 사전이나 문구를 읽지 못해 가져올 수 없습니다. 아무것도 바꾸지 않았습니다.")
                        .accessibilityIdentifier("importBlocked")
                }
            }
            .navigationTitle("가져올 내용")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                        .accessibilityIdentifier("cancelImport")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("가져오기", action: apply)
                        .disabled(merge == nil || !takesAny)
                        .accessibilityIdentifier("confirmImport")
                }
            }
        }
        .onAppear {
            merge = try? Self.plan(backup)
            changes = BackupSetting.changes(to: backup.settings)
        }
    }

    @ViewBuilder private func sections(_ merge: BackupMerge) -> some View {
        Section {
            Toggle("설정", isOn: $takesSettings)
                .disabled(changes.isEmpty)
                .accessibilityIdentifier("importSettings")
            if changes.isEmpty { Text("지금과 같습니다.").foregroundStyle(.secondary) }
            ForEach(changes) { change in
                LabeledContent(change.title, value: "\(change.from) → \(change.to)")
                    .accessibilityIdentifier("change-\(change.key)")
            }
        }
        Section {
            Toggle("사용자 사전", isOn: $takesDictionary)
                .accessibilityIdentifier("importDictionary")
            Text("단어 \(merge.addedWords)개, 줄임말 \(merge.addedShortcuts)개, 예외 단어 \(merge.addedExceptions)개를 더합니다.")
                .accessibilityIdentifier("dictionarySummary")
            if merge.keptShortcuts > 0 {
                Text("줄임말 \(merge.keptShortcuts)개는 풀어 쓴 글이 달라 지금 것을 둡니다.")
                    .accessibilityIdentifier("keptShortcuts")
            }
        }
        Section {
            Toggle("자주 쓰는 문구", isOn: Binding(get: { takesPhrases && phrasesFit }, set: { takesPhrases = $0 }))
                .disabled(!phrasesFit)
                .accessibilityIdentifier("importPhrases")
            if phrasesFit {
                Text("문구 \(merge.addedPhrases)개를 더합니다.")
                    .accessibilityIdentifier("phrasesSummary")
            } else {
                Text("합치면 \(merge.phrases.count)개라 넣을 수 없습니다. 문구는 \(PhraseStore.maxCount)개까지입니다. 지금 있는 문구를 지운 뒤 다시 가져와 주세요.")
                    .accessibilityIdentifier("phrasesTooMany")
            }
            if merge.keptPhrases > 0 { Text("문구 \(merge.keptPhrases)개는 백업한 뒤에 고친 것이라 지금 것을 둡니다.") }
        }
        if backup.learned != nil {
            Section {
                Toggle("자주 쓰는 단어와 조합", isOn: $takesLearned)
                    .accessibilityIdentifier("importLearned")
                Text("단어 \(merge.addedLearned)개, 조합 \(merge.addedPairs)개를 더합니다.")
                    .accessibilityIdentifier("learnedSummary")
            }
        }
    }

    private static func plan(_ backup: Backup) throws -> BackupMerge {
        let now = try SharedSettings.userStore.loadForBackup()
        return BackupMerge(backup, dictionary: now.dictionary, exceptions: SharedSettings.exceptions,
                           phrases: try SharedSettings.phraseStore.load(), learned: now.learned)
    }

    private func apply() {
        do {
            // 보는 동안 키보드가 단어를 배웠을 수 있어 다시 읽는다.
            let merge = try Self.plan(backup)
            let store = SharedSettings.userStore
            if takesPhrases, merge.phrasesFit { try SharedSettings.phraseStore.save(merge.phrases) }
            if takesDictionary {
                try store.restore(merge.dictionary)
                SharedSettings.exceptions = merge.exceptions
            }
            if takesLearned, backup.learned != nil { try store.restore(merge.learned) }
            if takesSettings { BackupSetting.apply(changes) }
            onDone(nil)
        } catch {
            onDone("저장하지 못한 것이 있습니다. 저장 공간을 확인하고 다시 가져와 주세요. 두 번 가져와도 겹치지 않습니다.")
        }
    }
}
