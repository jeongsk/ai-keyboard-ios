import KeyboardCore
import SwiftUI

/// 타자 연습의 첫 화면. 연습을 시작하고 결과를 본다.
struct TypingPracticeView: View {
    private let store = TypingStore()
    @State private var sessions: [PracticeSession] = []
    @State private var practicing = false
    @State private var confirmsClear = false

    /// 결과를 화면 사진 한 장에 담으려고 `Form` 대신 촘촘하게 쌓는다.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Button { practicing = true } label: {
                    Text("연습 시작").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("startPractice")
                if sessions.isEmpty {
                    Text("문장을 보고 지우기 없이 끝까지 쳐 주세요. 틀려도 그대로 두면 됩니다. 언제든 그만둘 수 있고, 마친 문장만 남습니다.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    let (current, old) = TypingAnalysis.split(sessions)
                    // 지금 방식의 기록이 아직 없으면 옛 결과를 그대로 보여 준다.
                    if current.isEmpty {
                        results(TypingAnalysis.report(old), title: "보정 전 최근 \(old.count)회 결과")
                    } else {
                        results(TypingAnalysis.report(current), title: "최근 \(current.count)회 결과",
                                before: old.isEmpty ? nil : TypingAnalysis.report(old))
                    }
                }
                if !sessions.isEmpty {
                    Button("기록 지우기", role: .destructive) { confirmsClear = true }
                        .accessibilityIdentifier("clearTyping")
                        .confirmationDialog("타자 연습 기록을 모두 지울까요?", isPresented: $confirmsClear, titleVisibility: .visible) {
                            Button("모두 지우기", role: .destructive) {
                                store.removeAll()
                                sessions = []
                            }
                        }
                }
                Text("누른 자리는 이 iPhone 안에만 있고, 정해진 문장만 기록합니다.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("typingPrivacy")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("타자 연습")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { sessions = store.sessions }
        // 뒤로 밀기 같은 화면 제스처가 키를 가로채지 않게 덮어서 띄운다.
        .fullScreenCover(isPresented: $practicing, onDismiss: { sessions = store.sessions }) {
            PracticeRunView()
        }
    }

    @ViewBuilder
    private func results(_ report: TypingReport, title: String, before: TypingReport? = nil) -> some View {
        card(title) {
            row("친 키", "\(report.typed)개", id: "typedCount")
            row("맞은 비율", report.accuracy.map { percent($0) } ?? "–", id: "accuracy")
            if let before {
                row("보정 전 맞은 비율", before.accuracy.map { percent($0) } ?? "–", id: "beforeAccuracy")
                row("보정 전 옆 키(100타당)",
                    before.neighborPerHundred.map { "\($0.formatted(.number.precision(.fractionLength(1))))번" } ?? "–",
                    id: "beforeNeighbor")
            }
            if report.isEarly {
                Text("맞춘 키가 \(TypingReport.enough)개보다 적어 판단하기 이릅니다.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("earlyNotice")
            }
        }
        card("틀린 종류") {
            if report.ranked.isEmpty { Text("틀린 키가 없어요").foregroundStyle(.secondary) }
            ForEach(report.ranked, id: \.kind) { row($0.kind.title, "\($0.count)번", id: "mistake-\($0.kind.rawValue)") }
        }
        card("누른 자리(키 가운데 기준)") {
            if let spread = report.horizontal { row("가로", describe(spread, negative: "왼쪽", positive: "오른쪽"), id: "horizontal") }
            if let spread = report.vertical { row("세로", describe(spread, negative: "위", positive: "아래"), id: "vertical") }
            if let ratio = report.longHoldRatio { row("0.3초 이상 누름", percent(ratio), id: "longHold") }
        }
        if !report.missed.isEmpty {
            card("많이 틀린 키 → 대신 들어간 키") {
                ForEach(report.missed, id: \.expected) { missed in
                    row("\(name(missed.expected)) \(missed.count)번",
                        "→ " + missed.typed.prefix(3).map(name).joined(separator: ", "), id: "missed-\(missed.expected)")
                }
            }
        }
    }

    private func card(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 4, content: content)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
        }
    }

    /// 글자 크기가 크면 두 줄로 나눠 잘리지 않게 한다.
    private func row(_ title: String, _ value: String, id: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title)
                Spacer(minLength: 12)
                Text(value).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading) {
                Text(title)
                Text(value).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    private func percent(_ ratio: Double) -> String {
        ratio.formatted(.percent.precision(.fractionLength(0...1)))
    }

    private func describe(_ spread: Spread, negative: String, positive: String) -> String {
        let value = abs(spread.mean).formatted(.number.precision(.fractionLength(1)))
        let deviation = spread.deviation.formatted(.number.precision(.fractionLength(1)))
        return "\(spread.mean < 0 ? negative : positive) \(value)pt · 흩어짐 \(deviation)pt"
    }

    /// 화면에 적는 키 이름. 두벌식 낱자와 QWERTY 글자를 함께 적는다.
    private func name(_ token: String) -> String {
        if token == " " { return "스페이스" }
        if token == "\n" { return "줄바꿈" }
        guard token.count == 1, let jamo = Dubeolsik.jamo(for: Character(token)), token.first?.isLetter == true else { return token }
        return "\(jamo)(\(token))"
    }
}

/// 문장을 하나씩 치는 화면. 아래에 실제 키보드 뷰를 둔다.
private struct PracticeRunView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var run = PracticeRun()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("그만두기") { dismiss() }
                    .accessibilityIdentifier("quitPractice")
                Spacer()
                Text("\(run.index + 1) / \(run.sentences.count)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("practiceProgress")
                Spacer()
                Button(run.isLast ? "마치기" : "다음") { run.next() }
                    .disabled(!run.canAdvance)
                    .accessibilityIdentifier("nextSentence")
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(run.sentence.text)
                        .font(.title2)
                        .accessibilityIdentifier("practiceSentence")
                    Text(run.typed.isEmpty ? " " : run.typed)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("practiceTyped")
                    Text("지우기 없이 끝까지 쳐 주세요.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if voiceOver {
                        Text("VoiceOver를 켠 동안에는 누른 자리를 알 수 없어 기록이 남지 않습니다.")
                            .font(.footnote)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
            }
            PracticeKeyboard(keyboard: run.keyboard)
                .frame(height: KeyboardView.height)
                .padding(.bottom, run.needsGlobe ? 0 : PracticeKeyboard.systemRow)
                .background(SharedSettings.theme == .standard ? PracticeKeyboard.background : Color(uiColor: .systemBackground))
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .onChange(of: run.finished) { if run.finished { dismiss() } }
    }
}
