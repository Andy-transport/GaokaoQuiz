import Foundation
import SwiftUI

// MARK: - 人工智能用量（本地统计 + 服务商余额，2026-12-18 用户要求）
// 本地统计：每次人工智能请求记一条（服务商/模型/时间/功能/token），只存本机文件。
// token 取响应 usage 字段真实值；服务商没返回 usage 时只记次数，不估算、不编造。
// 余额：DeepSeek（GET api.deepseek.com/user/balance）与 Kimi
// （GET api.moonshot.cn/v1/users/me/balance）普通 Key 可查（官方文档 2026-12-18 核实）；
// 其余六家普通 Key 查不了（需管理员密钥/AK-SK 或只能控制台看），明示并给官方入口，不编造数字。
// Key 不进统计记录、不进日志。

enum UsageFeature: String, CaseIterable, Codable {
    case explain, grade, generate, paperReport, handwriting, testConnection, other
    var displayName: String {
        switch self {
        case .explain: return "讲解"
        case .grade: return "批改"
        case .generate: return "出题"
        case .paperReport: return "整卷报告"
        case .handwriting: return "手写识别"
        case .testConnection: return "测试连接"
        case .other: return "其他"
        }
    }
}

struct UsageRecord: Codable, Identifiable {
    var id: String = UUID().uuidString
    var date: Date = Date()
    var provider: String
    var model: String
    var feature: UsageFeature
    var inputTokens: Int?
    var outputTokens: Int?
    var totalTokens: Int?
    var success: Bool
}

final class UsageStore: ObservableObject {
    static let shared = UsageStore()
    @Published private(set) var records: [UsageRecord] = []
    private let queue = DispatchQueue(label: "usage-store")

    private var fileURL: URL? {
        let fm = FileManager.default
        guard let dir = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true) else { return nil }
        return dir.appendingPathComponent("ai-usage.json")
    }

    private init() { load() }

    private func load() {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([UsageRecord].self, from: data) else { return }
        records = decoded.sorted { $0.date > $1.date }
    }

    func record(provider: AIProvider, model: String, feature: UsageFeature,
                input: Int?, output: Int?, total: Int?, success: Bool) {
        let rec = UsageRecord(provider: provider.rawValue, model: model, feature: feature,
                              inputTokens: input, outputTokens: output,
                              totalTokens: total ?? ((input != nil || output != nil)
                                                     ? (input ?? 0) + (output ?? 0) : nil),
                              success: success)
        DispatchQueue.main.async {
            self.records.insert(rec, at: 0)
            self.save()
        }
    }

    private func save() {
        let snapshot = records
        guard let url = fileURL else { return }
        queue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    func clear() {
        records = []
        if let url = fileURL { try? FileManager.default.removeItem(at: url) }
    }

    struct Totals {
        var requests = 0
        var failed = 0
        var input = 0
        var output = 0
        var total = 0
        var tokenRecords = 0   // 有真实 token 数的记录条数
    }

    func totals(since: Date? = nil) -> Totals {
        var t = Totals()
        for r in records where since == nil || r.date >= since! {
            t.requests += 1
            if !r.success { t.failed += 1 }
            if let i = r.inputTokens { t.input += i }
            if let o = r.outputTokens { t.output += o }
            if let tot = r.totalTokens { t.total += tot; t.tokenRecords += 1 }
        }
        return t
    }
}

// MARK: - 服务商余额

struct BalanceInfo {
    var provider: AIProvider
    var lines: [(String, String)]   // (标签, 金额文本)
    var available: Bool?
    var fetchedAt: Date = Date()
}

enum BalanceClient {
    /// 普通 Key 能否在 App 内查余额；不能时给原因（官方口径，2026-12-18 核实）。
    static func unsupportedReason(for provider: AIProvider) -> String? {
        switch provider {
        case .deepseek, .kimi: return nil
        case .gemini:
            return "Gemini 没有用普通 Key 查询余额/用量的接口，用量在人工智能工作室的用量页看。"
        case .doubao:
            return "豆包（火山方舟）的用量/账单接口需要火山引擎账号的 AK/SK 管理凭证，普通方舟 Key 查不了，请到火山引擎控制台看。"
        case .yuanbao:
            return "元宝（腾讯混元 TokenHub）的余额/用量需在腾讯云控制台看，普通 TokenHub Key 没有查询接口。"
        case .qwen:
            return "千问（阿里云百炼）的免费额度与用量在百炼控制台看，普通 Key 没有官方余额查询接口。"
        case .chatgpt:
            return "ChatGPT 的用量/费用接口需要组织管理员密钥，普通项目 Key 查不了，请到 OpenAI 平台的用量页看。"
        case .claude:
            return "Claude 的用量/费用接口需要组织管理员密钥，普通 Key 查不了，请到 Anthropic Console 看。"
        }
    }

    static func fetch(provider: AIProvider) async throws -> BalanceInfo {
        guard unsupportedReason(for: provider) == nil else {
            throw GeminiError.network("该服务商不支持在 App 内查余额")
        }
        guard let key = KeychainStore.load(provider: provider) else { throw GeminiError.noKey }
        switch provider {
        case .deepseek: return try await fetchDeepSeek(key: key)
        case .kimi: return try await fetchKimi(key: key)
        default: throw GeminiError.network("该服务商不支持在 App 内查余额")
        }
    }

    private static func getJSON(url: URL, key: String, provider: AIProvider) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 30
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw GeminiError.network(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            var msg = ""
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let err = obj["error"] as? [String: Any] {
                    msg = (err["message"] as? String) ?? ""
                } else if let m = obj["message"] as? String { msg = m }
            }
            throw GeminiError.http(http.statusCode, msg.isEmpty ? "查询余额失败" : msg, provider)
        }
        return data
    }

    /// DeepSeek 官方余额接口：GET https://api.deepseek.com/user/balance
    /// 响应 {is_available, balance_infos:[{currency,total_balance,granted_balance,topped_up_balance}]}（金额为字符串）
    private static func fetchDeepSeek(key: String) async throws -> BalanceInfo {
        let url = URL(string: "https://api.deepseek.com/user/balance")!
        let data = try await getJSON(url: url, key: key, provider: .deepseek)
        struct Resp: Decodable {
            struct Info: Decodable {
                var currency: String
                var total_balance: String
                var granted_balance: String
                var topped_up_balance: String
            }
            var is_available: Bool
            var balance_infos: [Info]
        }
        guard let resp = try? JSONDecoder().decode(Resp.self, from: data) else {
            throw GeminiError.network("DeepSeek 余额响应无法解析")
        }
        var lines: [(String, String)] = []
        for info in resp.balance_infos {
            let cur = info.currency == "CNY" ? "元" : " \(info.currency)"
            lines.append(("总余额", info.total_balance + cur))
            lines.append(("赠送余额", info.granted_balance + cur))
            lines.append(("充值余额", info.topped_up_balance + cur))
        }
        if lines.isEmpty { lines.append(("总余额", "0")) }
        return BalanceInfo(provider: .deepseek, lines: lines, available: resp.is_available)
    }

    /// Kimi 官方余额接口：GET https://api.moonshot.cn/v1/users/me/balance
    /// 响应 {code, data:{available_balance, voucher_balance, cash_balance}, status}（人民币元）
    private static func fetchKimi(key: String) async throws -> BalanceInfo {
        let url = URL(string: "https://api.moonshot.cn/v1/users/me/balance")!
        let data = try await getJSON(url: url, key: key, provider: .kimi)
        struct Resp: Decodable {
            struct Balance: Decodable {
                var available_balance: Double
                var voucher_balance: Double
                var cash_balance: Double
            }
            var code: Int
            var data: Balance?
        }
        guard let resp = try? JSONDecoder().decode(Resp.self, from: data),
              resp.code == 0, let b = resp.data else {
            throw GeminiError.network("Kimi 余额响应无法解析")
        }
        func money(_ v: Double) -> String { String(format: "%.2f 元", v) }
        return BalanceInfo(provider: .kimi, lines: [
            ("可用余额", money(b.available_balance)),
            ("代金券余额", money(b.voucher_balance)),
            ("现金余额", money(b.cash_balance)),
        ], available: b.available_balance > 0)
    }
}

// MARK: - 用量页

struct UsageView: View {
    @ObservedObject private var usage = UsageStore.shared
    @State private var balanceProvider: AIProvider = .current
    @State private var balances: [String: BalanceInfo] = [:]
    @State private var balanceErrors: [String: String] = [:]
    @State private var fetching = false
    @State private var confirmClear = false

    private var todayStart: Date { Calendar.current.startOfDay(for: Date()) }
    private var monthStart: Date {
        Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? todayStart
    }

    var body: some View {
        List {
            Section("本地统计（只含本 App 的请求）") {
                totalsRow("今日", usage.totals(since: todayStart))
                totalsRow("本月", usage.totals(since: monthStart))
                totalsRow("累计", usage.totals())
                Text("token 数取服务商响应里的真实用量；个别响应没返回用量时只记次数。本地统计与官方账单可能有差（官方还含其他应用/网页的调用，结算也有延迟），以官方账单为准。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("近 7 天") {
                weekChart
            }
            Section("按服务商（累计）") {
                let rows = providerRows
                if rows.isEmpty { Text("还没有人工智能请求记录。").foregroundStyle(.secondary) }
                ForEach(rows, id: \.name) { row in
                    HStack {
                        Text(row.name)
                        Spacer()
                        Text("\(row.totals.requests) 次 · \(formatTokens(row.totals.total)) token")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("按功能（累计）") {
                let rows = featureRows
                if rows.isEmpty { Text("还没有人工智能请求记录。").foregroundStyle(.secondary) }
                ForEach(rows, id: \.name) { row in
                    HStack {
                        Text(row.name)
                        Spacer()
                        Text("\(row.totals.requests) 次 · \(formatTokens(row.totals.total)) token")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("服务商余额") {
                Picker("服务商", selection: $balanceProvider) {
                    ForEach(AIProvider.allCases) { p in Text(p.displayName).tag(p) }
                }
                balanceSection(for: balanceProvider)
            }
            Section("最近记录") {
                if usage.records.isEmpty {
                    Text("还没有记录。用一次讲解/批改/出题后这里会出现。").foregroundStyle(.secondary)
                }
                ForEach(usage.records.prefix(30)) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("\(AIProvider(rawValue: r.provider)?.displayName ?? r.provider) · \(r.feature.displayName)")
                                .font(.subheadline)
                            if !r.success {
                                Text("失败").font(.caption2)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .glassCapsule(tint: .red)
                            }
                            Spacer()
                            Text(r.date, format: .dateTime.month().day().hour().minute())
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Text("\(r.model) · " + (r.totalTokens.map {
                                "输入 \(formatTokens(r.inputTokens ?? 0)) / 输出 \(formatTokens(r.outputTokens ?? 0)) / 共 \(formatTokens($0)) token"
                             } ?? "服务商未返回用量，只记次数"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Button("清空本地用量统计", role: .destructive) { confirmClear = true }
                    .confirmationDialog("确定清空本 App 的本地用量统计？不影响服务商官方账单，此操作不可恢复。",
                                        isPresented: $confirmClear, titleVisibility: .visible) {
                        Button("清空", role: .destructive) { usage.clear() }
                        Button("取消", role: .cancel) {}
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("人工智能用量")
        .task { await refreshBalance() }
        .onChange(of: balanceProvider) { _ in Task { await refreshBalance() } }
    }

    private func totalsRow(_ label: String, _ t: UsageStore.Totals) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.headline)
                Spacer()
                Text("\(t.requests) 次请求" + (t.failed > 0 ? "（失败 \(t.failed)）" : ""))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Text("输入 \(formatTokens(t.input)) · 输出 \(formatTokens(t.output)) · 共 \(formatTokens(t.total)) token"
                 + (t.requests > t.tokenRecords ? "（\(t.requests - t.tokenRecords) 次未返回用量）" : ""))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var weekChart: some View {
        let cal = Calendar.current
        let days: [(label: String, totals: UsageStore.Totals)] = (0..<7).reversed().map { offset in
            let day = cal.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            let next = cal.date(byAdding: .day, value: 1, to: day) ?? day
            var t = UsageStore.Totals()
            for r in usage.records where r.date >= day && r.date < next {
                t.requests += 1
                t.total += r.totalTokens ?? 0
            }
            let f = DateFormatter(); f.dateFormat = "M/d"
            return (offset == 0 ? "今天" : f.string(from: day), t)
        }
        let maxTotal = max(days.map { $0.totals.total }.max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: 10) {
            ForEach(days, id: \.label) { day in
                VStack(spacing: 4) {
                    Text(day.totals.requests > 0 ? "\(day.totals.requests)次" : "")
                        .font(.caption2).foregroundStyle(.secondary)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.accentColor.opacity(day.totals.total > 0 ? 0.85 : 0.15))
                        .frame(height: max(4, 72 * CGFloat(day.totals.total) / CGFloat(maxTotal)))
                    Text(day.label).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
        .accessibilityLabel("近七天每日 token 用量柱状图")
    }

    private var providerRows: [(name: String, totals: UsageStore.Totals)] {
        AIProvider.allCases.compactMap { p in
            let recs = usage.records.filter { $0.provider == p.rawValue }
            guard !recs.isEmpty else { return nil }
            var t = UsageStore.Totals()
            for r in recs {
                t.requests += 1
                t.input += r.inputTokens ?? 0
                t.output += r.outputTokens ?? 0
                t.total += r.totalTokens ?? 0
            }
            return (p.displayName, t)
        }.sorted { $0.totals.total > $1.totals.total }
    }

    private var featureRows: [(name: String, totals: UsageStore.Totals)] {
        UsageFeature.allCases.compactMap { f in
            let recs = usage.records.filter { $0.feature == f }
            guard !recs.isEmpty else { return nil }
            var t = UsageStore.Totals()
            for r in recs {
                t.requests += 1
                t.input += r.inputTokens ?? 0
                t.output += r.outputTokens ?? 0
                t.total += r.totalTokens ?? 0
            }
            return (f.displayName, t)
        }.sorted { $0.totals.requests > $1.totals.requests }
    }

    @ViewBuilder
    private func balanceSection(for provider: AIProvider) -> some View {
        if let reason = BalanceClient.unsupportedReason(for: provider) {
            Text("该服务商不支持在 App 内查余额。\(reason)")
                .font(.footnote).foregroundStyle(.secondary)
            if let url = URL(string: provider.keyURL) {
                Link(destination: url) {
                    Label("打开 \(provider.displayName) 官方控制台", systemImage: "arrow.up.right.square")
                }
            }
        } else if KeychainStore.load(provider: provider) == nil {
            Text("还没保存 \(provider.displayName) 的 Key，填好后可在这里查余额。")
                .font(.footnote).foregroundStyle(.secondary)
            if let url = URL(string: provider.keyURL) {
                Link(destination: url) {
                    Label("获取 \(provider.displayName) Key（官方控制台）", systemImage: "arrow.up.right.square")
                }
            }
        } else {
            if let info = balances[provider.rawValue] {
                ForEach(Array(info.lines.enumerated()), id: \.offset) { _, line in
                    LabeledContent(line.0, value: line.1)
                }
                if let available = info.available {
                    Label(available ? "余额可正常调用" : "余额不足，调用会失败，请充值",
                          systemImage: available ? "checkmark.circle" : "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(available ? .green : .orange)
                }
                Text("查询于 \(info.fetchedAt, format: .dateTime.hour().minute().second())，余额以服务商官方为准。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let err = balanceErrors[provider.rawValue] {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(.red)
            }
            Button {
                Task { await refreshBalance(force: true) }
            } label: {
                if fetching { ProgressView() }
                else { Label("刷新余额", systemImage: "arrow.clockwise") }
            }
            .disabled(fetching)
        }
    }

    private func refreshBalance(force: Bool = false) async {
        let provider = balanceProvider
        guard BalanceClient.unsupportedReason(for: provider) == nil,
              KeychainStore.load(provider: provider) != nil else { return }
        if !force && balances[provider.rawValue] != nil { return }
        fetching = true
        do {
            balances[provider.rawValue] = try await BalanceClient.fetch(provider: provider)
            balanceErrors[provider.rawValue] = nil
        } catch {
            balanceErrors[provider.rawValue] =
                (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        fetching = false
    }

    private func formatTokens(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}
