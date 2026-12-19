import SwiftUI

// MARK: 首页
struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var quiz: QuizConfig? = nil
    @State private var practiceSubject: String? = nil
    @State private var showPractice = false

    var daysToGaokao: Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let target = cal.date(from: DateComponents(year: 2027, month: 6, day: 7)) ?? Date()
        let today = cal.startOfDay(for: Date())
        return max(cal.dateComponents([.day], from: today, to: cal.startOfDay(for: target)).day ?? 0, 0)
    }
    // 真题覆盖（来自 papers 审计数据，不写死、不宣称收全）
    var coverageText: String {
        let total = store.papers.count
        let covered = store.papers.filter { $0.included > 0 }.count
        let incQ = store.papers.reduce(0) { $0 + $1.included }
        let totQ = store.papers.reduce(0) { $0 + $1.totalQuestions }
        if total == 0 { return "真题覆盖数据待题库更新（papers 审计为空）" }
        return "真题覆盖：已收录 \(covered)/\(total) 套试卷，已收题目 \(incQ) 道" + (totQ > 0 ? "（审计总题数 \(totQ)，部分卷总题数待核）" : "") + "，分批收录中，未收全"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // 倒计时
                VStack(alignment: .leading, spacing: 6) {
                    Text("距离 2027 年高考（6 月 7 日）").font(.subheadline).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(daysToGaokao)").font(.system(size: 52, weight: .bold, design: .rounded))
                        Text("天").font(.title3).foregroundStyle(.secondary)
                    }
                    Text(coverageText).font(.footnote).foregroundStyle(.secondary)
                    Text("题库共 \(store.questions.count) 题：真题 \(store.realCount) · 模拟题 \(store.mockCount)（含人工智能生成 \(store.aiQuestions.count)）")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: 16)

                if let err = store.loadError {
                    Label(err, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).font(.subheadline)
                }

                HStack(spacing: 12) {
                    Button {
                        let daily = store.dailyQuestions()
                        quiz = QuizConfig(title: "今日刷题", questionIDs: daily.map { $0.id })
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "calendar.badge.clock").font(.title2)
                            Text("今日刷题 10 题").font(.headline)
                            Text("已做 \(store.answeredCount) 题 · 正确率 \(Int(store.accuracy * 100))%")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .foregroundStyle(.white)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.questions.isEmpty)

                    if let last = store.lastQuiz {
                        Button { quiz = last } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "arrow.counterclockwise").font(.title2)
                                Text("继续上次").font(.headline)
                                Text(last.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Color(uiColor: .secondarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("六科入口").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                    ForEach(Subject.allCases) { s in
                        Button {
                            practiceSubject = s.rawValue
                            showPractice = true
                        } label: {
                            VStack(spacing: 8) {
                                Image(systemName: s.icon).font(.title2)
                                Text(s.name).font(.headline)
                                Text("\(store.questions.filter { $0.subject == s.rawValue }.count) 题")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 16)
                            .glassSurface(cornerRadius: 14, interactive: true)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 12) {
                    NavigationLink { PaperBrowseView() } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "doc.text").font(.title2)
                            Text("刷试卷").font(.headline)
                            Text("现成整卷直接刷").font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .glassSurface(cornerRadius: 14, interactive: true)
                    }
                    .buttonStyle(.plain)
                    NavigationLink { FormulaPracticeHomeView() } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "function").font(.title2)
                            Text("公式与基础").font(.headline)
                            Text("六科公式卡+基础题").font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .glassSurface(cornerRadius: 14, interactive: true)
                    }
                    .buttonStyle(.plain)
                }
                NavigationLink { Words3500HomeView() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "text.book.closed").font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("英语3500词").font(.headline)
                            Text("共 \(WordsStore.shared.words.count) 词（经典3500与课标词表并集）· 翻卡 · 发音 · 小测").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .glassSurface(cornerRadius: 14, interactive: true)
                }
                .buttonStyle(.plain)
                NavigationLink { SearchView() } label: {
                    Label("搜索题目", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .glassSurface(cornerRadius: 14, interactive: true)
                }
                .buttonStyle(.plain)
            }
            .padding()
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .appGlassBackground()
        .navigationTitle("高考刷题")
        .fullScreenCover(item: $quiz) { cfg in QuizSessionView(config: cfg) }
        .sheet(isPresented: $showPractice) {
            NavigationStack { PracticeView(presetSubject: practiceSubject) }
        }
    }
}

// MARK: 知识点
struct KnowledgeView: View {
    @EnvironmentObject var store: Store
    @State private var subject: Subject = .math
    @State private var quiz: QuizConfig? = nil

    var groups: [KnowledgeGroup] {
        let gs = store.knowledgeGroups.filter { $0.subject == subject.rawValue }
        if !gs.isEmpty { return gs }
        let pts = store.knowledgePoints(subject: subject.rawValue)
        return pts.isEmpty ? [] : [KnowledgeGroup(subject: subject.rawValue, category: "全部知识点", points: pts)]
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("科目", selection: $subject) {
                ForEach(Subject.allCases) { s in Text(s.name).tag(s) }
            }
            .pickerStyle(.segmented)
            .padding()
            if groups.isEmpty {
                ContentUnavailableViewCompat(title: "暂无知识点目录",
                    message: "该科知识点目录尚未随题库提供；刷题筛选里仍可按题目标签练习。")
            } else {
                List {
                    ForEach(groups) { g in
                        Section(g.category) {
                            ForEach(g.points, id: \.self) { point in
                                let m = store.mastery(point: point)
                                Button {
                                    let qs = store.questions.filter {
                                        $0.subject == subject.rawValue && $0.knowledge.contains(point)
                                    }
                                    quiz = QuizConfig(title: point, questionIDs: qs.shuffled().map { $0.id })
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(point).foregroundStyle(.primary)
                                            Text(m.total == 0 ? "暂无题目" : "\(m.total) 题"
                                                 + (m.attempts > 0 ? " · 已做 \(m.attempts) 次" : " · 未练习"))
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if m.attempts > 0 {
                                            let pct = Int(Double(m.correct) / Double(m.attempts) * 100)
                                            VStack(alignment: .trailing, spacing: 3) {
                                                Text("掌握度 \(pct)%").font(.caption)
                                                    .foregroundStyle(pct >= 80 ? .green : (pct >= 50 ? .orange : .red))
                                                ProgressView(value: Double(m.correct), total: Double(m.attempts))
                                                    .frame(width: 70)
                                            }
                                        }
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                    }
                                }
                                .disabled(m.total == 0)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("知识点")
        .fullScreenCover(item: $quiz) { cfg in QuizSessionView(config: cfg) }
    }
}

extension KnowledgeGroup {
    init(subject: String, category: String, points: [String]) {
        self.subject = subject; self.category = category; self.points = points
    }
}

// MARK: 题目列表（错题本 / 收藏 / 搜索结果共用）
struct QuestionListView: View {
    @EnvironmentObject var store: Store
    var title: String
    var questions: [Question]
    var emptyMessage: String
    var removable: Bool = false
    @State private var quiz: QuizConfig? = nil

    var body: some View {
        Group {
            if questions.isEmpty {
                ContentUnavailableViewCompat(title: title, message: emptyMessage)
            } else {
                List {
                    Section {
                        Button {
                            quiz = QuizConfig(title: title, questionIDs: questions.map { $0.id })
                        } label: { Label("刷这 \(questions.count) 题", systemImage: "play.fill") }
                    }
                    ForEach(questions) { q in
                        Button {
                            quiz = QuizConfig(title: title, questionIDs: [q.id])
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(q.metaLine + (store.gradingRecords[q.id] != nil ? " · 有人工智能批改记录" : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                                RichText(text: q.stem, size: 15)
                            }
                        }
                        .swipeActions {
                            if removable {
                                Button(role: .destructive) { store.removeWrong(id: q.id) } label: {
                                    Label("移出错题本", systemImage: "trash")
                                }
                            }
                            Button { store.toggleFavorite(id: q.id) } label: {
                                Label(store.favorites.contains(q.id) ? "取消收藏" : "收藏", systemImage: "star")
                            }
                            Button { store.toggleBasket(id: q.id) } label: {
                                Label(store.inBasket(q.id) ? "移出组卷篮" : "加入组卷", systemImage: "tray")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .fullScreenCover(item: $quiz) { cfg in QuizSessionView(config: cfg) }
    }
}

// MARK: 我的（错题/收藏/统计/搜索/设置入口）
struct MineView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        List {
            Section {
                HStack {
                    VStack(alignment: .leading) {
                        Text("已答 \(store.answeredCount) 题").font(.headline)
                        Text("作答 \(store.totalAttempts) 次 · 正确率 \(Int(store.accuracy * 100))%" + (store.totalPartial > 0 ? " · 部分正确 \(store.totalPartial) 次" : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    ProgressView(value: store.accuracy).frame(width: 90)
                }
            }
            Section {
                NavigationLink {
                    QuestionListView(title: "错题本",
                                     questions: store.questions(ids: Array(store.wrongIDs)),
                                     emptyMessage: "暂无错题。答错的题会自动加入，答对后自动移出；多选漏选为部分正确，不进错题本。",
                                     removable: true)
                } label: { Label("错题本（\(store.wrongIDs.count)）", systemImage: "xmark.circle") }
                NavigationLink {
                    QuestionListView(title: "收藏",
                                     questions: store.questions(ids: Array(store.favorites)),
                                     emptyMessage: "暂无收藏题目，刷题时点「收藏」加入。")
                } label: { Label("收藏（\(store.favorites.count)）", systemImage: "star") }
                NavigationLink { StatsView() } label: { Label("学习统计", systemImage: "chart.bar") }
                NavigationLink { SearchView() } label: { Label("搜索题目", systemImage: "magnifyingglass") }
            }
            Section("组卷与批改") {
                NavigationLink { BasketView() } label: {
                    Label("组卷篮（\(store.basketIDs.count) 题）", systemImage: "tray.full")
                }
                NavigationLink { MyPapersView() } label: {
                    Label("我的试卷（\(store.savedPapers.count) 套）", systemImage: "doc.on.doc")
                }
                NavigationLink { AIGradeView() } label: {
                    Label("人工智能批改（手写识别图片批改）", systemImage: "checkmark.seal")
                }
            }
            Section {
                NavigationLink { UsageView() } label: { Label("人工智能用量", systemImage: "chart.bar.xaxis") }
                NavigationLink { SettingsView() } label: { Label("设置", systemImage: "gearshape") }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("我的")
    }
}

// MARK: 统计
struct StatsView: View {
    @EnvironmentObject var store: Store
    var coverageText: String {
        let total = store.papers.count
        let covered = store.papers.filter { $0.included > 0 }.count
        let incQ = store.papers.reduce(0) { $0 + $1.included }
        let totQ = store.papers.reduce(0) { $0 + $1.totalQuestions }
        if total == 0 { return "papers 审计数据为空，暂无覆盖统计。" }
        return "已收录 \(covered)/\(total) 套试卷，已收题目 \(incQ) 道" + (totQ > 0 ? "（审计总题数 \(totQ)，部分卷总题数待核）" : "") + "，分批收录中，未收全"
    }
    var body: some View {
        List {
            Section("总体") {
                LabeledContent("题库总量", value: "\(store.questions.count) 题")
                LabeledContent("真题 / 模拟题", value: "\(store.realCount) / \(store.mockCount)")
                LabeledContent("已答题目", value: "\(store.answeredCount) 题")
                LabeledContent("作答次数", value: "\(store.totalAttempts) 次")
                LabeledContent("总正确率", value: store.totalAttempts == 0 ? "—" : "\(Int(store.accuracy * 100))%")
                LabeledContent("部分正确", value: "\(store.totalPartial) 次")
                LabeledContent("错题本", value: "\(store.wrongIDs.count) 题")
                LabeledContent("收藏", value: "\(store.favorites.count) 题")
            }
            Section("真题覆盖（papers 审计）") {
                Text(coverageText).font(.subheadline)
                ForEach(store.papers) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(p.year.map { "\($0) " } ?? "")\(p.paper)（\(Subject(rawValue: p.subject)?.name ?? p.subject)）")
                            .font(.subheadline)
                        Text("收录 \(p.included)/\(p.totalQuestions) 题"
                             + (p.residuals.isEmpty ? "" : " · 未收：\(p.residuals.joined(separator: "；"))"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("按科目") {
                ForEach(Subject.allCases) { s in
                    let st = store.subjectStats(s.rawValue)
                    HStack {
                        Text(s.name)
                        Spacer()
                        Text(st.attempts == 0 ? "共 \(st.total) 题 · 未练习"
                             : "共 \(st.total) 题 · 正确率 \(Int(Double(st.correct) / Double(st.attempts) * 100))%（\(st.correct)/\(st.attempts)）")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("按知识点（已练习）") {
                let rows = practicedPoints
                if rows.isEmpty {
                    Text("还没有练习记录。").foregroundStyle(.secondary)
                } else {
                    ForEach(rows, id: \.point) { row in
                        HStack {
                            Text(row.point)
                            Spacer()
                            Text("\(Int(Double(row.correct) / Double(row.attempts) * 100))%（\(row.correct)/\(row.attempts)）")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("学习统计")
    }
    var practicedPoints: [(point: String, attempts: Int, correct: Int)] {
        var map: [String: (Int, Int)] = [:]
        for q in store.questions {
            guard let r = store.records[q.id], r.attempts > 0 else { continue }
            for p in q.knowledge {
                let old = map[p] ?? (0, 0)
                map[p] = (old.0 + r.attempts, old.1 + r.correct)
            }
        }
        return map.map { (point: $0.key, attempts: $0.value.0, correct: $0.value.1) }
            .sorted { Double($0.correct) / Double(max($0.attempts, 1)) < Double($1.correct) / Double(max($1.attempts, 1)) }
    }
}

// MARK: 搜索
struct SearchView: View {
    @EnvironmentObject var store: Store
    @State private var query = ""
    var results: [Question] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return store.questions.filter {
            $0.stem.contains(q) || $0.material.contains(q) || $0.paper.contains(q)
            || $0.knowledge.contains(where: { $0.contains(q) })
            || $0.options.contains(where: { $0.contains(q) })
        }
    }
    var body: some View {
        Group {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                ContentUnavailableViewCompat(title: "搜索题目", message: "输入关键词，搜索题干、材料、选项、知识点或试卷名。")
            } else if results.isEmpty {
                ContentUnavailableViewCompat(title: "无结果", message: "没有找到含「\(query)」的题目。")
            } else {
                QuestionListView(title: "搜索结果（\(results.count)）", questions: results, emptyMessage: "")
            }
        }
        .navigationTitle("搜索")
        .searchable(text: $query, prompt: "题干 / 知识点 / 试卷名")
    }
}

// MARK: 公式手册
struct FormulaHandbookView: View {
    @State private var subject = "math"
    @State private var query = ""
    var items: [FormulaItem] {
        FormulaHandbook.items.filter {
            $0.subject == subject
            && (query.isEmpty || $0.name.contains(query) || $0.category.contains(query) || $0.formula.contains(query))
        }
    }
    var categories: [String] {
        var seen: [String] = []
        for i in items where !seen.contains(i.category) { seen.append(i.category) }
        return seen
    }
    var body: some View {
        VStack(spacing: 0) {
            Picker("科目", selection: $subject) {
                ForEach(Subject.allCases) { s in Text(s.name).tag(s.rawValue) }
            }
            .pickerStyle(.segmented)
            .padding()
            List {
                ForEach(categories, id: \.self) { cat in
                    Section(cat) {
                        ForEach(items.filter { $0.category == cat }) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.name).font(.subheadline.bold())
                                ScrollView(.horizontal, showsIndicators: false) {
                                    RichText(text: item.formula, size: 17)
                                }
                                if !item.note.isEmpty {
                                    RichText(text: item.note, size: 13)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("公式手册")
        .searchable(text: $query, prompt: "搜索公式")
    }
}

// MARK: 设置
struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var provider: AIProvider = .current
    @State private var keyInput = ""
    @State private var hasKey = KeychainStore.load() != nil
    @State private var modelInput = AIProvider.current.model
    @State private var message: String? = nil
    @State private var confirmClear = false
    @State private var testing = false
    @State private var testResult: String? = nil
    @State private var testOK = false
    @State private var deepseekThinking = DeepSeekThinking.enabled
    @State private var deepseekEffort = DeepSeekThinking.effort

    var body: some View {
        Form {
            Section("人工智能服务商（可选，八选一）") {
                Picker("服务商", selection: $provider) {
                    ForEach(AIProvider.allCases) { p in Text(p.displayName).tag(p) }
                }
                .onChange(of: provider) { p in
                    UserDefaults.standard.set(p.rawValue, forKey: "aiProvider")
                    keyInput = ""
                    hasKey = KeychainStore.load(provider: p) != nil
                    modelInput = p.model
                    testResult = nil
                    message = "已切换到 \(p.displayName)，各家 Key 分开保存，切换不丢。"
                }
                if hasKey {
                    Label("已保存 \(provider.displayName) 的 API Key（存于本机 Keychain）", systemImage: "checkmark.shield")
                        .foregroundStyle(.green)
                }
                SecureField(hasKey ? "输入新 Key 可替换" : "粘贴你的 \(provider.displayName) API Key", text: $keyInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: keyInput) { v in
                        // 粘贴清理：去掉空格/换行/引号/Bearer 前缀
                        let cleaned = KeyHygiene.clean(v)
                        if cleaned != v { keyInput = cleaned }
                    }
                HStack {
                    Button("保存 Key") {
                        let k = KeyHygiene.clean(keyInput)
                        if KeychainStore.save(k, provider: provider) {
                            hasKey = true; keyInput = ""
                            message = "\(provider.displayName) 的 Key 已保存到 Keychain。"
                                + (KeyHygiene.warning(for: k, provider: provider).map { " " + $0 } ?? "")
                        } else {
                            message = "保存失败：Key 为空或 Keychain 不可用。"
                        }
                    }
                    .disabled(KeyHygiene.clean(keyInput).isEmpty)
                    if hasKey {
                        Button("删除 Key", role: .destructive) {
                            KeychainStore.delete(provider: provider); hasKey = false
                            message = "\(provider.displayName) 的 Key 已删除，其余服务商的 Key 不受影响，离线刷题不受影响。"
                        }
                    }
                }
                HStack {
                    Text(provider == .doubao ? "模型名/接入点" : "模型名")
                    TextField(provider.defaultModel, text: $modelInput)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Button("保存模型名") {
                    UserDefaults.standard.set(KeyHygiene.clean(modelInput),
                                              forKey: provider.modelDefaultsKey)
                    message = "\(provider.displayName) 模型名已保存：\(provider.model)"
                }
                Button {
                    Task { await testConnection() }
                } label: {
                    if testing { ProgressView() }
                    else { Label("测试连接（验证 Key 与模型）", systemImage: "bolt.horizontal.circle") }
                }
                .disabled(testing || (KeyHygiene.clean(keyInput).isEmpty && !hasKey))
                if let testResult {
                    Label(testResult, systemImage: testOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(testOK ? .green : .red)
                }
                if provider == .deepseek {
                    Toggle("思考模式", isOn: $deepseekThinking)
                        .onChange(of: deepseekThinking) { v in DeepSeekThinking.enabled = v }
                    if deepseekThinking {
                        Picker("思考强度", selection: $deepseekEffort) {
                            Text("低（low）").tag("low")
                            Text("高（high）").tag("high")
                            Text("最高（max）").tag("max")
                        }
                        .onChange(of: deepseekEffort) { v in DeepSeekThinking.effort = v }
                    }
                    Text("思考模式默认开启、强度默认高（high）。开启后讲解/批改会先思考，思维链在结果页「思考过程」里折叠查看，最终答案单独显示；强度越高想得越久、费用也越高。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                if let url = URL(string: provider.keyURL) {
                    Link(destination: url) {
                        Label("获取 \(provider.displayName) Key（官方控制台）", systemImage: "arrow.up.right.square")
                    }
                }
                Text(provider.keySteps)
                    .font(.footnote).foregroundStyle(.secondary)
                Text(provider.setupHint)
                    .font(.footnote).foregroundStyle(.secondary)
                Text("Key 由你自己在 \(provider.company) 平台申请并填入，只保存在本机 Keychain，不上传到任何自有服务器。无 Key 时刷题、公式手册等离线功能照常可用。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("用量") {
                NavigationLink { UsageView() } label: {
                    Label("人工智能用量（本地统计与余额）", systemImage: "chart.bar.xaxis")
                }
            }
            Section("隐私说明") {
                Text("本 App 无账号、无登录，不收集个人信息。刷题记录、错题、收藏、组卷、批改记录、人工智能生成题与本地用量统计只保存在本机。仅当你主动点击「人工智能讲解 / 人工智能批改 / 人工智能出题 / 测试连接 / 刷新余额」时（测试连接只发送一句最小验证文本，不含题目；刷新余额只向 DeepSeek/Kimi 官方接口查询余额），当前题目内容（批改时还包括你的作答、手写草稿图或你选择/拍摄的图片）才会发送给你所选服务商（Gemini / DeepSeek / Kimi / 豆包 / 元宝 / 千问 / ChatGPT / Claude 之一）的接口处理；不点就不联网。相机与相册只用于拍摄/选择手写解答图片供批改。API Key 只存本机 Keychain。")
                    .font(.footnote)
            }
            Section("数据") {
                Button("清除刷题进度（记录/错题/收藏）", role: .destructive) { confirmClear = true }
                    .confirmationDialog("确定清除全部刷题进度？题库与人工智能生成题保留，此操作不可恢复。",
                                        isPresented: $confirmClear, titleVisibility: .visible) {
                        Button("清除", role: .destructive) { store.clearProgress() }
                        Button("取消", role: .cancel) {}
                    }
            }
            Section("关于") {
                LabeledContent("名称", value: "高考刷题")
                LabeledContent("版本", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))")
                Text("题库：2024–2026 年全国各卷高考真题（分批收录中，覆盖情况见学习统计，未收全）与原创模拟题，真题与模拟题分开标注；人工智能生成题单独标注为「人工智能生成模拟题」。每道真题标注年份、试卷与题号，答案核对来源见题目页。公式手册为自编整理。英语3500词词表为经典高考3500口径与普通高中英语课程标准词汇表的并集校订，实际条数见3500词页；音标与简明释义据开源词典 ECDICT（MIT License，Copyright (c) 2025 Linwei）缩写整理，许可全文：Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files, to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies, subject to including the copyright notice and this permission notice in all copies or substantial portions. THE SOFTWARE IS PROVIDED AS IS, WITHOUT WARRANTY OF ANY KIND。人工智能功能由你所选服务商的接口提供（需自填 Key）。本 App 为个人学习工具，与教育考试机构及各服务商无隶属关系。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("设置")
    }

    /// 用当前输入（未保存也可）或已保存的 Key 发最小请求验证。
    private func testConnection() async {
        testing = true; testResult = nil
        let inputKey = KeyHygiene.clean(keyInput)
        let key = inputKey.isEmpty ? (KeychainStore.load(provider: provider) ?? "") : inputKey
        do {
            testResult = try await GeminiClient.testConnection(
                provider: provider, key: key, model: KeyHygiene.clean(modelInput))
            testOK = true
            if !inputKey.isEmpty {
                testResult = (testResult ?? "") + "（这是输入框里未保存的 Key，记得点「保存 Key」。）"
            }
        } catch {
            testOK = false
            testResult = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        testing = false
    }
}
