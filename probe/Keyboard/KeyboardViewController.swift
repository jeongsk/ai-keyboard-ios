import AVFAudio
import UIKit
import os

// 절대 규칙: 사용자가 입력한 글의 내용은 로그나 print에 남기지 않는다. 글자 수만 남긴다.
final class KeyboardViewController: UIInputViewController {
    private let logView = UITextView()
    private var buttons: [UIButton] = []
    private var logText = ""
    private let logURL = URL.documentsDirectory.appending(path: "probe-log.txt")
    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    private var proxy: UITextDocumentProxy { textDocumentProxy }

    // MARK: - UI

    override func viewDidLoad() {
        super.viewDidLoad()
        logText = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""

        logView.isEditable = false
        logView.isSelectable = false
        logView.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        logView.text = logText
        logView.accessibilityIdentifier = "log"

        let next = button("다음 키보드", "next", nil)
        next.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        let rows = [
            [button("전체 시험", "runAll") { [unowned self] in await runAll() },
             button("글 범위", "range") { [unowned self] in await runRange() },
             button("마이크", "mic") { [unowned self] in await runMic() },
             button("앱 열기", "openApp") { [unowned self] in await openApp() }],
            [button("결과 붙여넣기", "paste") { [unowned self] in proxy.insertText(logText) },
             button("지우기", "clear") { [unowned self] in clearLog() },
             next],
        ].map { row -> UIStackView in
            let stack = UIStackView(arrangedSubviews: row)
            stack.distribution = .fillEqually
            stack.spacing = 4
            stack.heightAnchor.constraint(equalToConstant: 48).isActive = true
            return stack
        }

        let root = UIStackView(arrangedSubviews: [logView] + rows)
        root.axis = .vertical
        root.spacing = 4
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        let height = view.heightAnchor.constraint(equalToConstant: 300)
        height.priority = .init(999)
        NSLayoutConstraint.activate([
            height,
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
        ])
    }

    private func button(_ title: String, _ id: String, _ action: (() async -> Void)?) -> UIButton {
        var config = UIButton.Configuration.gray()
        config.title = title
        config.titleLineBreakMode = .byTruncatingTail
        config.contentInsets = .init(top: 2, leading: 2, bottom: 2, trailing: 2)
        let b = UIButton(configuration: config)
        b.accessibilityIdentifier = id
        if let action {
            b.addAction(UIAction { [unowned self] _ in
                // 시험이 겹치면 결과가 섞이므로 끝날 때까지 잠근다.
                buttons.forEach { $0.isEnabled = false }
                Task {
                    await action()
                    buttons.forEach { $0.isEnabled = true }
                }
            }, for: .touchUpInside)
            buttons.append(b)
        }
        return b
    }

    // MARK: - 로그

    private func log(_ key: String, _ value: String) {
        logText += "\(timeFormatter.string(from: Date())) \(key): \(value)\n"
        try? logText.write(to: logURL, atomically: true, encoding: .utf8)
        logView.text = logText
        logView.scrollRangeToVisible(NSRange(location: (logText as NSString).length, length: 0))
    }

    private func clearLog() {
        logText = ""
        logView.text = ""
        try? FileManager.default.removeItem(at: logURL)
    }

    private func count(_ s: String?) -> String {
        s.map { "\($0.count)" } ?? "nil"
    }

    private func pause(_ ms: Int) async {
        try? await Task.sleep(for: .milliseconds(ms))
    }

    // MARK: - 전체 시험

    private func runAll() async {
        log("run", "전체 시험 시작")
        log("step", "1/7 env")
        env()
        log("step", "2/7 memory")
        memory("start")
        log("step", "3/7 checker")
        await checker()
        log("step", "4/7 fm")
        await runFMTests { log($0, $1) }
        log("step", "5/7 net")
        await net()
        log("step", "6/7 replace")
        await replace()
        log("step", "7/7 clipboard")
        clipboard()
        memory("end")
        log("run", "전체 시험 끝")
    }

    private func env() {
        log("env.ios", UIDevice.current.systemVersion)
        log("env.hasFullAccess", "\(hasFullAccess)")
        log("env.needsInputModeSwitchKey", "\(needsInputModeSwitchKey)")
        log("env.viewSize", "\(view.bounds.size)")
        log("env.safeAreaInsets", "\(view.safeAreaInsets)")
    }

    private func memory(_ tag: String) {
        var info = task_vm_info_data_t()
        var size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size)
            }
        }
        let available = Double(os_proc_available_memory()) / 1_048_576
        log("memory.\(tag).availableMB", String(format: "%.1f", available))
        guard result == KERN_SUCCESS else {
            log("memory.\(tag).footprint", "task_info error \(result)")
            return
        }
        let footprint = Double(info.phys_footprint) / 1_048_576
        log("memory.\(tag).footprintMB", String(format: "%.1f", footprint))
        log("memory.\(tag).estimatedLimitMB", String(format: "%.1f", footprint + available))
    }

    private func checker() async {
        let languages = UITextChecker.availableLanguages
        let ko = languages.first { $0.hasPrefix("ko") }
        log("checker.hasKo", "\(ko != nil)")
        log("checker.hasEn", "\(languages.contains { $0.hasPrefix("en") })")
        if let ko {
            let text = "안녕하세여"
            let textChecker = UITextChecker()
            let range = textChecker.rangeOfMisspelledWord(
                in: text, range: NSRange(location: 0, length: text.utf16.count),
                startingAt: 0, wrap: false, language: ko)
            if range.location == NSNotFound {
                log("checker.ko.misspelledRange", "NSNotFound")
            } else {
                log("checker.ko.misspelledRange", "\(range.location),\(range.length)")
                let guesses = textChecker.guesses(forWordRange: range, in: text, language: ko)
                log("checker.ko.guessCount", "\(guesses?.count ?? 0)")
            }
        }

        let box = OSAllocatedUnfairLock<Int?>(initialState: nil)
        requestLexiconCount(self, box)
        for _ in 0..<50 where box.withLock({ $0 }) == nil {
            await pause(100)
        }
        log("lexicon.count", box.withLock { $0 }.map { "\($0)" } ?? "5초 안에 응답 없음")
    }

    private func net() async {
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/models")!)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let start = ContinuousClock.now
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            log("net.status", "\((response as? HTTPURLResponse)?.statusCode ?? -1)")
        } catch {
            let e = error as NSError
            log("net.error", "\(e.domain) \(e.code)")
        }
        log("net.ms", "\(msSince(start))")
    }

    private func replace() async {
        // 선택 영역이 있으면 insertText가 사용자의 글을 덮어쓰므로 건너뛴다.
        if let selected = proxy.selectedText, !selected.isEmpty {
            log("replace", "건너뜀 (선택된 글 \(selected.count)자)")
            return
        }

        proxy.insertText(" dkssud")
        await pause(100)
        for _ in 0..<6 { proxy.deleteBackward() }
        proxy.insertText("안녕")
        await pause(200)
        log("replace.delete.ok", "\(proxy.documentContextBeforeInput?.hasSuffix(" 안녕") ?? false)")
        for _ in 0..<3 { proxy.deleteBackward() }
        await pause(200)

        proxy.insertText(" ")
        proxy.setMarkedText("안", selectedRange: NSRange(location: 1, length: 0))
        await pause(100)
        proxy.setMarkedText("안녕", selectedRange: NSRange(location: 2, length: 0))
        await pause(100)
        proxy.unmarkText()
        await pause(200)
        log("replace.marked.ok", "\(proxy.documentContextBeforeInput?.hasSuffix(" 안녕") ?? false)")
        for _ in 0..<3 { proxy.deleteBackward() }
    }

    // 내용은 기록하지 않고 있는지, 글자 수, 걸린 시간만 남긴다.
    private func clipboard() {
        let start = ContinuousClock.now
        let pasteboard = UIPasteboard.general
        let hasStrings = pasteboard.hasStrings
        let changeCount = pasteboard.changeCount
        let length = count(pasteboard.string)
        let ms = msSince(start)
        log("clipboard.hasStrings", "\(hasStrings)")
        log("clipboard.changeCount", "\(changeCount)")
        log("clipboard.stringCount", length)
        log("clipboard.ms", "\(ms)")
    }

    // MARK: - 글 범위

    private func runRange() async {
        log("run", "글 범위")
        memory("range")
        log("range.before", count(proxy.documentContextBeforeInput))
        log("range.after", count(proxy.documentContextAfterInput))
        log("range.selected", count(proxy.selectedText))
        log("range.keyboardType", proxy.keyboardType.map { "\($0.rawValue)" } ?? "nil")
        log("range.returnKeyType", proxy.returnKeyType.map { "\($0.rawValue)" } ?? "nil")

        // 커서를 옮기면 선택이 풀리므로 선택 중에는 하지 않는다.
        if let selected = proxy.selectedText, !selected.isEmpty {
            log("range.walk", "건너뜀 (선택 중)")
            return
        }
        let originalBefore = proxy.documentContextBeforeInput
        var moved = 0
        var steps = 0
        var previous: (String?, String?)?
        var stop = "200회 도달"
        for _ in 0..<200 {
            let before = proxy.documentContextBeforeInput
            let after = proxy.documentContextAfterInput
            guard let before, !before.isEmpty else { stop = "문맥 빔"; break }
            if let previous, previous.0 == before, previous.1 == after { stop = "변화 없음"; break }
            previous = (before, after)
            // Character 수는 UTF-16 길이를 넘지 않으므로 글 처음을 지나치지 않는다.
            proxy.adjustTextPosition(byCharacterOffset: -before.count)
            moved += before.count
            steps += 1
            await pause(80)
        }
        // 마지막 이동이 먹지 않았으면 그만큼은 세지 않는다.
        if stop == "변화 없음", let previous { moved -= previous.0?.count ?? 0 }
        log("range.walk.steps", "\(steps)")
        log("range.walk.totalBefore", "\(moved)")
        log("range.walk.stop", stop)
        if moved > 0 { proxy.adjustTextPosition(byCharacterOffset: moved) }
        await pause(300)
        log("range.walk.restored", "\(proxy.documentContextBeforeInput == originalBefore)")
    }

    // MARK: - 마이크

    private func runMic() async {
        log("run", "마이크")
        let permission = AVAudioApplication.shared.recordPermission
        log("mic.permission", permissionName(permission))
        if permission == .undetermined {
            log("mic.request", "요청 중")
            let granted = await AVAudioApplication.requestRecordPermission()
            log("mic.request.granted", "\(granted)")
        }

        // mixWithOthers는 record 카테고리에서 쓸 수 없어 (record, mixWithOthers) 조합은 뺀다.
        let combos: [(String, AVAudioSession.Category, AVAudioSession.CategoryOptions)] = [
            ("record", .record, []),
            ("playAndRecord", .playAndRecord, []),
            ("playAndRecord+mix+speaker", .playAndRecord, [.mixWithOthers, .defaultToSpeaker]),
        ]
        var succeeded: [String] = []
        for (name, category, options) in combos {
            if await tryMic(name, category, options) { succeeded.append(name) }
        }
        log("mic.summary", succeeded.isEmpty ? "모두 실패" : "ok \(succeeded.joined(separator: ", "))")
    }

    // frame을 하나라도 받으면 true.
    private func tryMic(
        _ name: String, _ category: AVAudioSession.Category, _ options: AVAudioSession.CategoryOptions
    ) async -> Bool {
        let key = "mic.\(name)"
        let session = AVAudioSession.sharedInstance()
        // 앞 단계가 실패해도 정리는 하고 다음 조합으로 간다.
        defer {
            do {
                try session.setActive(false, options: .notifyOthersOnDeactivation)
                log("\(key).release", "ok")
            } catch {
                logError("\(key).release", error)
            }
        }
        do {
            try session.setCategory(category, options: options)
            log("\(key).setCategory", "ok")
        } catch {
            logError("\(key).setCategory", error)
            return false
        }
        do {
            try session.setActive(true)
            log("\(key).setActive", "ok")
        } catch {
            logError("\(key).setActive", error)
            return false
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        log("\(key).format", "sampleRate \(format.sampleRate), channels \(format.channelCount)")
        guard format.sampleRate > 0, format.channelCount > 0 else {
            log("\(key).tap", "형식이 비어 있어 설치하지 않음")
            return false
        }
        let stats = OSAllocatedUnfairLock(initialState: (frames: 0, peak: Float(0)))
        installMeterTap(input, format, stats)
        defer {
            input.removeTap(onBus: 0)
            engine.stop()
        }
        do {
            try engine.start()
        } catch {
            logError("\(key).engineStart", error)
            return false
        }
        await pause(1500)
        let result = stats.withLock { $0 }
        log("\(key).frames", "\(result.frames)")
        log("\(key).peak", "\(result.peak)")
        return result.frames > 0
    }

    private func permissionName(_ p: AVAudioApplication.recordPermission) -> String {
        switch p {
        case .undetermined: "undetermined"
        case .denied: "denied"
        case .granted: "granted"
        @unknown default: "unknown"
        }
    }

    private func logError(_ key: String, _ error: Error) {
        let e = error as NSError
        log("\(key).error", "\(e.domain) \(e.code)")
    }

    // MARK: - 앱 열기

    private func openApp() async {
        log("run", "앱 열기")
        let url = URL(string: "kbprobe://dictation")!
        let opened = await extensionContext?.open(url) ?? false
        log("open.extensionContext", "\(opened)")
        if opened { return }
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                let ok = await application.open(url, options: [:])
                log("open.responderChain", "\(ok)")
                return
            }
            responder = current.next
        }
        log("open.responderChain", "UIApplication 없음")
    }
}

// 콜백이 main 밖에서 올 수 있으므로 actor에 묶이지 않는 함수로 둔다.
private func requestLexiconCount(_ controller: UIInputViewController, _ box: OSAllocatedUnfairLock<Int?>) {
    controller.requestSupplementaryLexicon { @Sendable lexicon in
        let count = lexicon.entries.count
        box.withLock { $0 = count }
    }
}

// 소리는 저장하지 않고 frame 수와 peak만 센다.
private nonisolated func installMeterTap(
    _ input: AVAudioInputNode, _ format: AVAudioFormat,
    _ stats: OSAllocatedUnfairLock<(frames: Int, peak: Float)>
) {
    input.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable buffer, _ in
        let frames = Int(buffer.frameLength)
        var peak: Float = 0
        if let samples = buffer.floatChannelData?[0] {
            for i in 0..<frames { peak = max(peak, abs(samples[i])) }
        }
        let bufferPeak = peak
        stats.withLock { $0 = ($0.frames + frames, max($0.peak, bufferPeak)) }
    }
}
