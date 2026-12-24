import AIText
import SwiftUI

/// OpenRouter 사용액과 한도(서버 값), 날짜별·월별 합계(이 기기에서 센 값).
struct OpenRouterUsageView: View {
    private enum Period: String, CaseIterable {
        case day = "일자별", month = "월별"
    }

    private enum BalanceState {
        case unknown, failed, loaded(OpenRouterBalance)
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var hasKey = true
    @State private var loading = false
    @State private var info: OpenRouterKeyInfo?
    @State private var balance = BalanceState.unknown
    @State private var checkedAt: Date?
    @State private var error: String?
    @State private var period = Period.day
    @State private var days: [String: UsageTotal] = [:]
    @State private var months: [String: UsageTotal] = [:]
    @State private var confirmingDelete = false

    var body: some View {
        Form {
            serverSection
            deviceSection
        }
        .navigationTitle("OpenRouter 사용량")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .onAppear(perform: readLedger)
        // 다른 앱에서 키보드를 쓰고 돌아오면 다시 읽는다.
        .onChange(of: scenePhase) { if scenePhase == .active { readLedger() } }
    }

    // MARK: - 서버 값

    private var serverSection: some View {
        Section {
            if !hasKey {
                Text("AI 설정에 OpenRouter API 키를 저장하면 쓴 비용과 남은 금액을 볼 수 있습니다.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("usageNoKey")
            } else {
                if let info {
                    amount("오늘 쓴 비용", info.usageDaily, id: "serverToday")
                    amount("이번 달 쓴 비용", info.usageMonthly, id: "serverMonth")
                    amount("지금까지 쓴 비용", info.usage, id: "serverTotal")
                    if let limit = info.limit {
                        row(limitTitle(info.limitReset), USD.text(limit), id: "serverLimit")
                        amount("남은 한도", info.limitRemaining, id: "serverRemaining")
                    } else {
                        row("키 한도", "없음", id: "serverLimit")
                    }
                    balanceRow
                }
                if let error {
                    Text(error)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("usageError")
                }
                if let checkedAt {
                    row("확인한 시각", checkedAt.formatted(date: .omitted, time: .shortened), id: "serverCheckedAt")
                }
                Button(loading ? "불러오는 중…" : "새로 고침") { Task { await load() } }
                    .disabled(loading)
                    .accessibilityIdentifier("refreshUsage")
            }
        } header: {
            Text("OpenRouter가 알려 준 값")
        } footer: {
            Text("이 API 키로 쓴 전체 비용입니다. 같은 키를 쓰는 다른 기기나 앱도 포함합니다. 오늘과 이번 달은 세계 표준시(UTC) 기준이라 한국에서는 오전 9시에 바뀝니다. 이 화면을 열면 API 키로 사용액만 조회하며 글은 보내지 않습니다.")
        }
    }

    @ViewBuilder private var balanceRow: some View {
        switch balance {
        case .unknown: EmptyView()
        case .failed: row("계정 잔액", "불러오지 못함", id: "serverBalance")
        case .loaded(.notAllowed): row("계정 잔액", "이 키로는 볼 수 없음", id: "serverBalance")
        case .loaded(.available(let value)): row("계정 잔액", USD.text(value), id: "serverBalance")
        }
    }

    private func limitTitle(_ reset: String?) -> String {
        switch reset {
        case "daily": "키 한도(매일 초기화)"
        case "weekly": "키 한도(매주 초기화)"
        case "monthly": "키 한도(매달 초기화)"
        default: "키 한도"
        }
    }

    private func amount(_ title: String, _ value: Double?, id: String) -> some View {
        row(title, value.map(USD.text) ?? "알 수 없음", id: id)
    }

    private func row(_ title: String, _ value: String, id: String) -> some View {
        LabeledContent(title, value: value)
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(value)
            .accessibilityIdentifier(id)
    }

    // MARK: - 기기에서 센 값

    private var deviceSection: some View {
        Section {
            Picker("기간", selection: $period) {
                ForEach(Period.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("usagePeriod")
            let totals = period == .day ? days : months
            if totals.isEmpty {
                Text("아직 기록이 없습니다.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("usageEmpty")
            }
            // 일자별은 쓴 날만 최근 31개까지 보인다. 그보다 오래된 것은 월별로 본다.
            ForEach(totals.keys.sorted(by: >).prefix(31), id: \.self) { key in
                totalRow(key, totals[key]!)
            }
            if !totals.isEmpty {
                Button("기록 지우기", role: .destructive) { confirmingDelete = true }
                    .accessibilityIdentifier("deleteUsage")
                    .confirmationDialog("이 기기에서 센 사용량 기록을 모두 지울까요?", isPresented: $confirmingDelete,
                                        titleVisibility: .visible) {
                        Button("모두 지우기", role: .destructive) {
                            ledger.removeAll()
                            readLedger()
                        }
                    }
            }
        } header: {
            Text("이 기기에서 센 값")
        } footer: {
            Text("이 iPhone의 AI 키보드가 받은 응답에 적힌 비용과 토큰 수를 날짜별로 더한 값입니다. 날짜는 UTC 기준입니다. 기능을 추가하기 전에 쓴 것, 다른 기기나 앱에서 쓴 것, 응답을 받기 전에 취소하거나 끊긴 요청은 빠져 실제 청구액과 다를 수 있습니다. 글은 저장하지 않으며 최근 \(UsageLedger.monthLimit)개월만 보관합니다.")
        }
    }

    private func totalRow(_ key: String, _ total: UsageTotal) -> some View {
        let cost = total.unpricedRequests > 0 ? "\(USD.text(total.cost)) 이상" : USD.text(total.cost)
        let detail = "\(total.requests.formatted())회 · 입력 \(total.inputTokens.formatted()) · 출력 \(total.outputTokens.formatted()) 토큰"
        return LabeledContent {
            Text(cost).monospacedDigit()
        } label: {
            Text(title(key))
            Text(detail)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title(key))
        .accessibilityValue("\(cost), \(detail)")
        .accessibilityIdentifier("usage-\(key)")
    }

    /// "2026-12-24" → "2026년 12월 24일", "2026-12" → "2026년 12월"
    private func title(_ key: String) -> String {
        zip(key.split(separator: "-").compactMap { Int($0) }, ["년", "월", "일"])
            .map { "\($0)\($1)" }.joined(separator: " ")
    }

    // MARK: - 읽기

    private var ledger: UsageLedger {
        #if DEBUG
        if UsageStub.isOn { return UsageStub.ledger }
        #endif
        return UsageLedger(defaults: SharedSettings.defaults)
    }

    private var account: OpenRouterAccount? {
        #if DEBUG
        if UsageStub.isOn { return UsageStub.account }
        #endif
        return KeychainStore.readOpenRouterKey().map { OpenRouterAccount(key: $0) }
    }

    private func readLedger() {
        days = ledger.days
        months = ledger.months
    }

    private func load() async {
        readLedger()
        guard let account else {
            hasKey = false
            return
        }
        guard !loading else { return }
        hasKey = true
        loading = true
        defer { loading = false }
        do {
            let latest = try await account.keyInfo()
            // 잔액을 못 봐도 키 정보는 보여 준다.
            let latestBalance: BalanceState
            do {
                latestBalance = .loaded(try await account.balance())
            } catch let error as CancellationError {
                throw error
            } catch {
                latestBalance = .failed
            }
            info = latest
            balance = latestBalance
            checkedAt = .now
            error = nil
        } catch is CancellationError {
            // 화면을 닫은 것이므로 알리지 않는다.
        } catch {
            // 앞서 받은 값은 확인한 시각과 함께 남겨 둔다.
            self.error = (error as? AIError)?.message ?? AIError.badResponse.message
        }
    }
}

#if DEBUG
/// 화면 시험용. "-usageStub limited|unlimited|error"이면 네트워크와 키체인, 실제 기록을 쓰지 않는다.
@MainActor
private enum UsageStub {
    private static let mode: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-usageStub"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }()

    static var isOn: Bool { mode != nil }

    static let ledger: UsageLedger = {
        let suite = "usageStub"
        let ledger = UsageLedger(defaults: UserDefaults(suiteName: suite)!)
        ledger.removeAll()
        let formatter = ISO8601DateFormatter()
        for (date, cost, count) in [("2026-11-30T23:59:59Z", 0.0021, 4), ("2026-12-01T00:00:00Z", 0.0005, 1),
                                    ("2026-12-24T03:00:00Z", 0.000027, 3)] {
            for _ in 0..<count {
                ledger.record(AIUsage(cost: cost, inputTokens: 400, outputTokens: 100), at: formatter.date(from: date)!)
            }
        }
        return ledger
    }()

    static var account: OpenRouterAccount {
        let mode = mode
        return OpenRouterAccount(key: "stub") { request in
            let isKey = request.url!.lastPathComponent == "key"
            let status = mode == "error" ? 401 : (isKey || mode == "limited" ? 200 : 403)
            let body = if !isKey {
                #"{"data":{"total_credits":20,"total_usage":7.75}}"#
            } else if mode == "limited" {
                #"{"data":{"usage":7.5,"usage_daily":0.0123,"usage_monthly":1.25,"limit":10,"limit_remaining":8.75,"limit_reset":"monthly"}}"#
            } else {
                #"{"data":{"usage":7.5,"usage_daily":0,"usage_monthly":1.25,"limit":null,"limit_remaining":null,"limit_reset":null}}"#
            }
            return (Data(body.utf8),
                    HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }
}
#endif
