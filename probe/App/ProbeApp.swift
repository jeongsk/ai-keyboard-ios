import AVFAudio
import Speech
import SwiftUI

@main
struct ProbeApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

private let reportURL = URL.documentsDirectory.appending(path: "report.txt")
private let openedURL = URL.documentsDirectory.appending(path: "opened.txt")
private let appFMURL = URL.documentsDirectory.appending(path: "app-fm.txt")

// 고정 문단을 번호를 붙여 반복해 정확히 3,000자를 만든다.
private let practiceText: String = {
    let paragraph = """
    오늘은 아침부터 비가 조금 내렸다. 우산을 챙겨 나가려다가 현관 앞에서 열쇠를 찾느라 한참을 서성였다. 결국 열쇠는 어제 입었던 외투 주머니에 있었다.

    회사에 도착해서는 밀린 메일부터 확인했다. 다음 주 회의 일정이 바뀌었고, 자료는 금요일까지 보내 달라는 부탁이 있었다.
    점심에는 동료들과 근처 국숫집에 갔다. 따뜻한 국물을 마시니 몸이 풀리는 것 같았다.

    저녁에는 오랜만에 친구에게 안부를 물었다. 이번 주말에 시간이 되면 같이 산책이나 하자고 했더니 좋다는 답이 왔다.
    """
    var text = ""
    var number = 1
    while text.count < 3000 {
        text += "\(number)일째 기록\n\(paragraph)\n\n"
        number += 1
    }
    return String(text.prefix(3000))
}()

struct ContentView: View {
    @State private var report = (try? String(contentsOf: reportURL, encoding: .utf8)) ?? ""
    @State private var mic = micStatus()
    @State private var openedAt: String?
    @State private var fmResult = (try? String(contentsOf: appFMURL, encoding: .utf8)) ?? ""
    @State private var running = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let openedAt {
                    Text("키보드에서 열림 \(openedAt)")
                        .font(.headline)
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("opened")
                }
                Text("1. 설정 > 일반 > 키보드 > 키보드 > 새로운 키보드 추가 > 시험 키보드\n2. 추가된 시험 키보드 > 전체 접근 허용\n3. 아래 글 상자에서 지구본 키로 시험 키보드 선택")
                    .font(.footnote)
                Button("설정 열기") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                HStack {
                    Button("마이크 권한 받기") {
                        Task {
                            _ = await AVAudioApplication.requestRecordPermission()
                            mic = micStatus()
                        }
                    }
                    Text("상태: \(mic)")
                }
                HStack {
                    Button("연습 글 채우기") { report = practiceText }
                    Button("비우기") { report = "" }
                    Spacer()
                    Text("\(report.count)자").foregroundStyle(.secondary)
                }
                TextEditor(text: $report)
                    .frame(height: 220)
                    .border(.gray.opacity(0.5))
                    .accessibilityIdentifier("report")
                    .onChange(of: report) { _, new in
                        try? new.write(to: reportURL, atomically: true, encoding: .utf8)
                    }
                Button(running ? "시험 중…" : "앱에서 모델 시험") {
                    Task { await runAppTests() }
                }
                .disabled(running)
                Text(fmResult)
                    .font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
            }
            .buttonStyle(.bordered)
            .padding()
        }
        // 키보드에서 받은 권한도 화면에 반영한다.
        .onChange(of: scenePhase) { mic = micStatus() }
        .onOpenURL { url in
            guard url.scheme == "kbprobe" else { return }
            let time = Date().formatted(date: .numeric, time: .standard)
            openedAt = time
            let previous = (try? String(contentsOf: openedURL, encoding: .utf8)) ?? ""
            try? (previous + "키보드에서 열림: \(time)\n").write(to: openedURL, atomically: true, encoding: .utf8)
        }
    }

    private func runAppTests() async {
        running = true
        defer { running = false }
        fmResult = ""
        func log(_ key: String, _ value: String) {
            fmResult += "\(Date().formatted(date: .omitted, time: .standard)) \(key): \(value)\n"
            try? fmResult.write(to: appFMURL, atomically: true, encoding: .utf8)
        }
        await runFMTests { log($0, $1) }
        let speech = await SpeechTranscriber.supportedLocales
        log("speech.SpeechTranscriber.ko", "\(speech.contains { $0.language.languageCode?.identifier == "ko" })")
        let dictation = await DictationTranscriber.supportedLocales
        log("speech.DictationTranscriber.ko", "\(dictation.contains { $0.language.languageCode?.identifier == "ko" })")
        log("run", "끝")
    }
}

private func micStatus() -> String {
    switch AVAudioApplication.shared.recordPermission {
    case .undetermined: "아직 묻지 않음"
    case .denied: "거부됨"
    case .granted: "허용됨"
    @unknown default: "알 수 없음"
    }
}
