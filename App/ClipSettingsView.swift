import SwiftUI

/// ‘담아 둔 글’을 켜고, iOS 설정에서 직접 해야 하는 일을 안내한다.
struct ClipSettingsView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SharedSettings.clipsKey, store: SharedSettings.defaults) private var enabled = false
    @AppStorage(SharedSettings.autoClipsKey, store: SharedSettings.defaults) private var auto = false
    @AppStorage(SharedSettings.autoClipsStoppedKey, store: SharedSettings.defaults) private var autoStopped = false
    @State private var readResult: String?
    @State private var accessSeen = SharedSettings.fullAccessSeen

    var body: some View {
        Form {
            Section {
                Toggle("담아 둔 글 사용", isOn: $enabled)
                    .accessibilityIdentifier("clipsEnabled")
            } footer: {
                Text("다른 앱에서 복사한 글을 키보드에 잠깐 모아 두고 골라 넣습니다. 기본은 키보드에서 iOS의 ‘붙여넣기’ 단추를 누른 글만 담습니다.")
            }
            Section("쓰는 방법") {
                Text("1. 한/영 키를 길게 누르고 ‘문구’를 고릅니다.")
                Text("2. 아래의 ‘담아 둔 글’을 누릅니다.")
                Text("3. ‘붙여넣기’를 누르면 담기고, 담긴 글을 누르면 커서 자리에 들어갑니다.")
            }
            Section {
                LabeledContent("마지막으로 켜짐을 확인한 때") {
                    if let accessSeen {
                        Text(accessSeen, format: .dateTime.month().day().hour().minute())
                    } else {
                        Text("모름")
                    }
                }
                .accessibilityIdentifier("fullAccessSeen")
                Text("설정 › 일반 › 키보드 › 키보드 › AI 키보드에서 ‘전체 접근 허용’을 켭니다.")
                Button("설정 열기") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            } header: {
                Text("전체 접근 켜기")
            } footer: {
                Text("붙여넣기를 받으려면 전체 접근이 필요합니다. 앱은 이 설정을 바꾸거나 직접 볼 수 없습니다. 키보드가 켜져 있을 때만 알려 줄 수 있어, 그 뒤에 껐는지는 모릅니다. ‘설정 열기’가 설정의 첫 화면을 열면 위 순서대로 들어가 주세요.")
            }
            if enabled { autoSection }
            Section("담은 글은 어떻게 두나요") {
                Text("글만 최근 10개까지, 하나에 2,000자까지 1시간 동안 둡니다. 이 iPhone의 키보드 안에만 저장하고 백업에서 뺍니다. 학습, AI, 외부로 보내지 않습니다.")
                Text("숫자만 4~8자리인 글은 인증번호일 수 있어 담지 않습니다. 비밀번호는 확실히 가려낼 수 없으니 담지 마세요.")
                Text("1시간이 지난 글은 목록에서 바로 사라지지만, 키보드가 닫혀 있었다면 파일에서는 다음에 키보드가 뜰 때 지워집니다.")
            }
            Section("끄는 방법") {
                Text("위의 ‘담아 둔 글 사용’을 끄면 키보드가 다음에 뜰 때 담은 글을 모두 지웁니다. 바로 지우려면 끄기 전에 키보드에서 ‘모두 지우기’를 누르세요.")
                Text("붙여넣기 허용을 되돌리려면 설정 › 앱 › AI 키보드 › 다른 앱에서 붙여넣기에서 ‘묻기’를 고릅니다.")
                Text("전체 접근까지 끄면 AI의 OpenRouter, 키 진동, 단어 기억도 함께 멈춥니다.")
            }
        }
        .navigationTitle("담아 둔 글")
        .onChange(of: scenePhase) { accessSeen = SharedSettings.fullAccessSeen }
        .onChange(of: auto) { if auto { autoStopped = false } }
    }

    private var autoSection: some View {
        Section {
            Toggle("저절로 담기", isOn: $auto)
                .accessibilityIdentifier("autoClips")
            if autoStopped {
                Text("iOS가 읽기를 막아 키보드가 저절로 담기를 멈췄습니다. 아래 순서대로 허용한 뒤 다시 켜 주세요.")
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("autoClipsStopped")
            }
            if auto || autoStopped {
                Text("1. 다른 앱에서 글을 복사하고 아래 ‘읽기 시험’을 누릅니다. iOS가 물으면 ‘붙여넣기 허용’을 누릅니다. 이때부터 설정에 항목이 생깁니다.")
                Button("읽기 시험") {
                    readResult = UIPasteboard.general.hasStrings
                        ? (UIPasteboard.general.string == nil ? "읽지 못했습니다." : "읽었습니다. 글은 저장하지 않았습니다.")
                        : "복사한 글이 없습니다."
                }
                .accessibilityIdentifier("testClipRead")
                if let readResult { Text(readResult).foregroundStyle(.secondary).accessibilityIdentifier("clipReadResult") }
                Text("2. 설정 › 앱 › AI 키보드 › 다른 앱에서 붙여넣기에서 ‘허용’을 고릅니다.")
                Button("설정 열기") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                Text("3. 다시 ‘읽기 시험’을 눌러 알림 없이 읽히면 끝입니다.")
            }
        } header: {
            Text("저절로 담기 (선택)")
        } footer: {
            Text("켜면 키보드가 뜰 때마다 마지막으로 복사한 글 하나를 읽어 담습니다. 비밀번호나 다른 Apple 기기에서 복사한 글도 담길 수 있습니다. 그 사이에 여러 번 복사했다면 앞의 글은 놓칩니다. ‘허용’으로 바꾸지 않으면 허용할지 묻는 알림이 뜨고, 읽지 못하면 저절로 담기를 멈춥니다. 지금 허용되어 있는지는 iOS가 알려 주지 않습니다.")
        }
    }
}
