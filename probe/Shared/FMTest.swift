import Foundation
import FoundationModels

// 고정 예문만 쓴다. 사용자가 입력한 글은 여기로 들어오지 않는다.
private let proofreadPrompt = "다음 문장을 맞춤법과 띄어쓰기에 맞게 다듬고, 다듬은 문장만 답해: 내일 회의때 자료 가져갈께요 확인좀 부탁드려요"
private let translatePrompt = "다음 문장을 영어로 번역하고, 번역문만 답해: 내일 회의때 자료 가져갈께요 확인좀 부탁드려요"
private let replyPrompt = "다음 메시지에 보낼 한국어 답장 후보 3개를 번호를 붙여 답해: 이번 주 금요일 저녁 어때?"

func msSince(_ start: ContinuousClock.Instant) -> Int {
    let d = start.duration(to: .now).components
    return Int(d.seconds * 1000 + d.attoseconds / 1_000_000_000_000_000)
}

private func oneLine(_ s: String) -> String {
    s.replacingOccurrences(of: "\n", with: " / ")
}

@MainActor
func runFMTests(log: (String, String) -> Void) async {
    let model = SystemLanguageModel.default
    log("fm.availability", String(reflecting: model.availability))
    log("fm.supportsLocale.ko_KR", "\(model.supportsLocale(Locale(identifier: "ko_KR")))")
    log("fm.contextSize", "\(model.contextSize)")

    // 사용할 수 없어도 그대로 시도해서 에러 case를 남긴다.
    do {
        let start = ContinuousClock.now
        var first: Int?
        var text = ""
        for try await snapshot in LanguageModelSession().streamResponse(to: proofreadPrompt) {
            if first == nil { first = msSince(start) }
            text = snapshot.content
        }
        log("fm.proofread.firstTokenMs", first.map { "\($0)" } ?? "nil")
        log("fm.proofread.totalMs", "\(msSince(start))")
        log("fm.proofread.result", oneLine(text))
    } catch {
        log("fm.proofread.error", String(reflecting: error))
    }

    for i in 1...5 {
        let start = ContinuousClock.now
        do {
            _ = try await LanguageModelSession().respond(to: proofreadPrompt)
            log("fm.repeat\(i)", "ok \(msSince(start))ms")
        } catch {
            log("fm.repeat\(i)", "error \(msSince(start))ms \(String(reflecting: error))")
        }
    }

    for (key, prompt) in [("fm.translate", translatePrompt), ("fm.reply", replyPrompt)] {
        let start = ContinuousClock.now
        do {
            let response = try await LanguageModelSession().respond(to: prompt)
            log("\(key).ms", "\(msSince(start))")
            log("\(key).result", oneLine(response.content))
        } catch {
            log("\(key).error", "\(msSince(start))ms \(String(reflecting: error))")
        }
    }
}
