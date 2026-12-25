import SwiftUI

/// 설치한 버전, 최신 버전 확인, 버전마다 달라진 점.
struct ChangelogView: View {
    let version: String
    let versionText: String

    @State private var releases: [Release] = []
    @State private var result: UpdateCheck?
    @State private var checking = false

    var body: some View {
        List {
            Section {
                LabeledContent("설치한 버전", value: versionText)
                Button("최신 버전 확인", action: check)
                    .disabled(checking)
                    .accessibilityIdentifier("checkUpdate")
                if checking {
                    ProgressView()
                } else if let result {
                    Text(message(result)).accessibilityIdentifier("updateResult")
                }
            } footer: {
                Text("누를 때만 GitHub에 공개된 버전 목록을 읽습니다. 친 글이나 설정은 보내지 않습니다.")
            }
            if case .available(let newer) = result {
                ForEach(newer) { section($0, title: "\($0.version) (새 버전)") }
            }
            ForEach(releases) { release in
                section(release, title: release.version == version ? "\(release.version) (설치됨)" : release.version)
            }
        }
        .navigationTitle("업데이트 내역")
        .task {
            guard releases.isEmpty, let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return }
            releases = Changelog.parse(text)
        }
    }

    private func section(_ release: Release, title: String) -> some View {
        Section(title) {
            ForEach(release.notes, id: \.self) { Text($0).font(.subheadline) }
        }
    }

    private func message(_ result: UpdateCheck) -> String {
        switch result {
        case .current: "최신 버전입니다."
        case .ahead(let latest): "공개된 버전(\(latest))보다 새 버전입니다."
        case .available(let newer): "새 버전 \(newer[0].version)이 있습니다. 앱에서 바로 업데이트할 수는 없고, 새로 빌드해 설치해야 합니다."
        case .failed: "확인하지 못했습니다. 인터넷 연결을 확인하고 다시 눌러 주세요."
        }
    }

    private func check() {
        checking = true
        Task {
            result = await UpdateCheck.load(installed: version)
            checking = false
        }
    }
}

extension UpdateCheck {
    static func load(installed: String) async -> UpdateCheck {
        #if DEBUG
        // 화면 시험용. "-updateStub <최신 버전>|offline"이면 네트워크를 쓰지 않는다.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-updateStub"), index + 1 < arguments.count {
            return UpdateCheck(installed: installed, published: Changelog.parse("## \(arguments[index + 1])\n- 시험 항목"))
        }
        #endif
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession(configuration: configuration).data(from: Changelog.latestURL),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return .failed }
        return UpdateCheck(installed: installed, published: Changelog.parse(String(decoding: data, as: UTF8.self)))
    }
}
