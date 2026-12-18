import SwiftUI

// MARK: 刷题筛选（年份/科目/试卷动态生成，后续分批加卷不改代码）
struct PracticeView: View {
    @EnvironmentObject var store: Store
    @State private var subject: String = "all"
    @State private var kind: String = "all"
    @State private var type: String = "all"
    @State private var year: Int = 0          // 0 = 全部年份
    @State private var paper: String = "all"
    @State private var point: String = "all"
    @State private var count: Int = 10
    @State private var quiz: QuizConfig? = nil
    @State private var showAI = false

    init(presetSubject: String? = nil) {
        _subject = State(initialValue: presetSubject ?? "all")
    }

    /// 试卷列表：从 papers 审计与 questions 动态合并生成（后续分批加卷不改代码）。
    /// questions 中有题的试卷标注题数；仅在 papers 审计中、尚无题目的标注「未收录」。
    var paperOptions: [(name: String, label: String)] {
        var counts: [String: Int] = [:]
        for q in store.questions where (subject == "all" || q.subject == subject)
            && (year == 0 || q.year == year) && !q.paper.isEmpty {
            counts[q.paper, default: 0] += 1
        }
        var auditOnly = Set<String>()
        for p in store.papers where (subject == "all" || p.subject == subject)
            && (year == 0 || p.year == year) && !p.paper.isEmpty && counts[p.paper] == nil {
            auditOnly.insert(p.paper)
        }
        let withQuestions = counts.keys.sorted().map { (name: $0, label: "\($0)（\(counts[$0] ?? 0) 题）") }
        let without = auditOnly.sorted().map { (name: $0, label: "\($0)（未收录）") }
        return withQuestions + without
    }
    var yearOptions: [Int] {
        var ys = Set<Int>()
        for p in store.papers { if let y = p.year { ys.insert(y) } }
        for q in store.questions { if let y = q.year { ys.insert(y) } }
        return ys.sorted(by: >)
    }
    var pointOptions: [String] {
        subject == "all" ? [] : store.knowledgePoints(subject: subject)
    }
    var filtered: [Question] {
        store.questions.filter { q in
            (subject == "all" || q.subject == subject)
            && (kind == "all" || q.kind == kind)
            && (type == "all" || q.type == type)
            && (year == 0 || q.year == year)
            && (paper == "all" || q.paper == paper)
            && (point == "all" || q.knowledge.contains(point))
        }
    }

    var body: some View {
        Form {
            if let err = store.loadError {
                Section { Label(err, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            Section("筛选") {
                Picker("科目", selection: $subject) {
                    Text("全部科目").tag("all")
                    ForEach(Subject.allCases) { s in Text(s.name).tag(s.rawValue) }
                }
                .onChange(of: subject) { _ in point = "all"; paper = "all" }
                Picker("真题 / 模拟", selection: $kind) {
                    Text("全部").tag("all"); Text("真题").tag("real"); Text("模拟题").tag("mock")
                }
                Picker("年份", selection: $year) {
                    Text("全部年份").tag(0)
                    ForEach(yearOptions, id: \.self) { y in Text("\(y) 年").tag(y) }
                }
                .onChange(of: year) { _ in paper = "all" }
                Picker("试卷（地区）", selection: $paper) {
                    Text("全部试卷").tag("all")
                    ForEach(paperOptions, id: \.name) { p in Text(p.label).tag(p.name) }
                }
                Picker("题型", selection: $type) {
                    Text("全部题型").tag("all")
                    Text("单选").tag("single"); Text("多选").tag("multiple")
                    Text("填空").tag("fill"); Text("主观题").tag("subjective")
                }
                if subject != "all" {
                    Picker("知识点", selection: $point) {
                        Text("全部知识点").tag("all")
                        ForEach(pointOptions, id: \.self) { p in Text(p).tag(p) }
                    }
                }
                Stepper("题量：\(count) 题", value: $count, in: 1...50)
            }
            Section {
                Text("符合条件的题目共 \(filtered.count) 道")
                    .foregroundStyle(.secondary)
                GlassButton(prominent: true, action: {
                    let picked = Array(filtered.shuffled().prefix(count))
                    quiz = QuizConfig(title: "刷题练习", questionIDs: picked.map { $0.id })
                }) {
                    Label("开始刷题", systemImage: "play.fill").font(.headline)
                }
                .disabled(filtered.isEmpty)
                GlassButton(action: { store.addToBasket(ids: filtered.map { $0.id }) }) {
                    Label("符合条件的 \(filtered.count) 题全部加入组卷篮", systemImage: "tray.and.arrow.down")
                }
                .disabled(filtered.isEmpty)
            }
            Section("自己组卷") {
                NavigationLink { BasketView() } label: {
                    Label("组卷篮（\(store.basketIDs.count) 题）", systemImage: "tray.full")
                }
                NavigationLink { SmartComposeView() } label: {
                    Label("智能组卷（按条件抽题）", systemImage: "wand.and.stars")
                }
                NavigationLink { MyPapersView() } label: {
                    Label("我的试卷（\(store.savedPapers.count) 套）", systemImage: "doc.on.doc")
                }
            }
            Section("人工智能生成模拟题") {
                Text("按科目与知识点用所选服务商生成模拟题，预览确认后加入题库（标注为人工智能生成模拟题）。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button { showAI = true } label: { Label("人工智能出题", systemImage: "sparkles") }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("刷题")
        .fullScreenCover(item: $quiz) { cfg in QuizSessionView(config: cfg) }
        .sheet(isPresented: $showAI) { AIGenerateView() }
    }
}

// MARK: AI 出题（预览确认再入库）
struct AIGenerateView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var subject: Subject = .math
    @State private var point: String = ""
    @State private var count: Int = 5
    @State private var loading = false
    @State private var error: String? = nil
    @State private var preview: [Question] = []
    init(presetSubject: Subject = .math, presetPoint: String = "") {
        _subject = State(initialValue: presetSubject)
        _point = State(initialValue: presetPoint)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // 出题条件（header 见下，带顶部间距防导航栏遮挡）
                    Picker("科目", selection: $subject) {
                        ForEach(Subject.allCases) { s in Text(s.name).tag(s) }
                    }
                    let pts = store.knowledgePoints(subject: subject.rawValue)
                    if !pts.isEmpty {
                        Picker("知识点", selection: $point) {
                            Text("请选择").tag("")
                            ForEach(pts, id: \.self) { p in Text(p).tag(p) }
                        }
                    }
                    TextField("或手动输入知识点", text: $point)
                    Stepper("题量：\(count) 题", value: $count, in: 1...10)
                } header: {
                    Text("出题条件")
                        .padding(.top, 14)
                }
                if !GeminiClient.hasKey {
                    Section {
                        Label("还没填 \(AIProvider.current.displayName) 的 API Key，请先到「我的 → 设置」填入你自己的 Key。", systemImage: "key")
                            .foregroundStyle(.orange)
                    }
                }
                Section {
                    Button {
                        Task { await generate() }
                    } label: {
                        if loading { ProgressView() } else { Label("生成题目", systemImage: "sparkles") }
                    }
                    .disabled(loading || point.trimmingCharacters(in: .whitespaces).isEmpty)
                    Text("当前服务商：\(AIProvider.current.displayName) · 模型：\(AIProvider.current.model)。报 Key 无效时，先到「我的 → 设置」确认服务商与 Key 同一家，再点「测试连接」验证。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let error { Text(error).foregroundStyle(.red).font(.footnote) }
                }
                if !preview.isEmpty {
                    Section("预览（确认后加入题库，标注人工智能生成模拟题）") {
                        ForEach(preview) { q in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(q.metaLine).font(.caption).foregroundStyle(.secondary)
                                RichText(text: q.stem, size: 15)
                                Text("答案：\(q.answerText)").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Button {
                            store.addAIQuestions(preview)
                            dismiss()
                        } label: { Label("确认加入题库（\(preview.count) 题）", systemImage: "checkmark.circle.fill") }
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 6) }
            .navigationTitle("人工智能出题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
    }
    private func generate() async {
        loading = true; error = nil; preview = []
        do {
            preview = try await GeminiClient.generateMockQuestions(
                subject: subject, knowledge: point.trimmingCharacters(in: .whitespaces), count: count)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }
}

// MARK: 刷题会话
struct QuizSessionView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let config: QuizConfig
    @State private var index: Int
    @State private var finished = false
    @State private var sessionCorrect = 0
    @State private var sessionPartial = 0
    @State private var sessionAnswered = 0

    init(config: QuizConfig) {
        self.config = config
        _index = State(initialValue: config.startIndex)
    }
    var questions: [Question] { store.questions(ids: config.questionIDs) }

    var body: some View {
        NavigationStack {
            Group {
                if questions.isEmpty {
                    ContentUnavailableViewCompat(title: "暂无题目", message: "这组题目为空或题库尚未加载。")
                } else if finished {
                    VStack(spacing: 16) {
                        Image(systemName: "flag.checkered").font(.system(size: 44)).foregroundStyle(.tint)
                        Text("本组完成").font(.title2.bold())
                        Text("共 \(sessionAnswered) 题，答对 \(sessionCorrect) 题"
                             + (sessionPartial > 0 ? "，部分正确 \(sessionPartial) 题" : "")
                             + (sessionAnswered > 0 ? "，正确率 \(Int(Double(sessionCorrect) / Double(sessionAnswered) * 100))%" : ""))
                            .foregroundStyle(.secondary)
                        GlassButton(prominent: true, action: { dismiss() }) { Text("返回") }
                    }
                    .padding()
                } else {
                    QuestionView(question: questions[min(index, questions.count - 1)],
                                 isLast: index >= questions.count - 1) { result in
                        sessionAnswered += 1
                        if result == .correct { sessionCorrect += 1 }
                        if result == .partial { sessionPartial += 1 }
                        if index + 1 < questions.count {
                            index += 1
                            store.saveLastQuiz(title: config.title, ids: config.questionIDs, index: index)
                        } else {
                            finished = true
                        }
                    }
                    .id(questions[min(index, questions.count - 1)].id + "-\(index)")
                }
            }
            .navigationTitle(config.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("退出") { dismiss() } }
                if !questions.isEmpty && !finished {
                    ToolbarItem(placement: .principal) {
                        Text("\(min(index + 1, questions.count)) / \(questions.count)")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .appGlassBackground()
            .safeAreaInset(edge: .top) {
                if !questions.isEmpty && !finished {
                    ProgressView(value: Double(index), total: Double(max(questions.count, 1)))
                        .padding(.horizontal)
                }
            }
        }
        .onAppear {
            store.saveLastQuiz(title: config.title, ids: config.questionIDs, index: index)
        }
    }
}

struct ContentUnavailableViewCompat: View {
    var title: String
    var message: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray").font(.system(size: 40)).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: 单题作答
struct QuestionView: View {
    @EnvironmentObject var store: Store
    let question: Question
    var isLast: Bool
    var onNext: (JudgeResult) -> Void

    @State private var selected: Set<Int> = []
    @State private var fillText: String = ""
    @State private var subjectiveText: String = ""
    @State private var submitted = false
    @State private var judgedResult: JudgeResult? = nil
    @State private var showScratch = false
    @State private var aiResult: AIResult? = nil
    @State private var aiTitle = ""
    @State private var aiLoading = false
    @State private var aiError: String? = nil
    @State private var showAIResult = false
    @State private var showGrade = false
    @State private var knowledgePoint: String? = nil

    var isChoice: Bool { question.type == "single" || question.type == "multiple" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(question.metaLine).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(String(repeating: "★", count: min(max(question.difficulty, 1), 5)))
                        .font(.caption).foregroundStyle(.orange)
                }
                if !question.knowledge.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(question.knowledge, id: \.self) { k in
                                Button { knowledgePoint = k } label: {
                                    Text(k).font(.caption)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                }
                                .buttonStyle(.plain)
                                .glassCapsule(interactive: true)
                            }
                        }
                    }
                }
                if !question.material.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("材料").font(.subheadline.bold())
                        RichText(text: question.material, size: 16)
                    }
                    .padding(12)
                    .glassSurface(cornerRadius: 12)
                }
                RichText(text: question.stem, size: 18)
                QuestionFigureView(question: question)
                if !question.figureNote.isEmpty {
                    Label(question.figureNote, systemImage: "photo")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                if isChoice { choiceOptions }
                else if question.type == "fill" {
                    TextField("输入你的答案", text: $fillText)
                        .textFieldStyle(.roundedBorder)
                        .disabled(submitted)
                } else {
                    TextEditor(text: $subjectiveText)
                        .frame(minHeight: 140)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                        .disabled(submitted)
                    Text("写完后提交，对照参考要点自评；也可以让人工智能批改。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                if submitted { resultSection }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .sheet(isPresented: $showScratch) { ScratchPadView() }
        .sheet(item: Binding(get: { knowledgePoint.map { KnowledgeSheetItem(point: $0) } },
                             set: { knowledgePoint = $0?.point })) { item in
            NavigationStack {
                KnowledgeDetailView(subject: Subject(rawValue: question.subject) ?? .math,
                                    point: item.point)
            }
        }
        .sheet(isPresented: $showAIResult) {
            NavigationStack {
                ScrollView {
                    if aiLoading {
                        VStack(spacing: 12) { ProgressView(); Text("人工智能思考中…").foregroundStyle(.secondary) }
                            .padding(.top, 60)
                    } else if let aiError {
                        Text(aiError).foregroundStyle(.red).padding()
                    } else if let aiResult {
                        VStack(alignment: .leading, spacing: 12) {
                            ReasoningDisclosureView(reasoning: aiResult.reasoning)
                            RichText(text: aiResult.content, size: 16)
                        }.padding()
                    }
                }
                .navigationTitle(aiTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { showAIResult = false }
                    }
                }
            }
        }
    }

    private var choiceOptions: some View {
        VStack(spacing: 10) {
            ForEach(Array(question.options.enumerated()), id: \.offset) { i, opt in
                Button {
                    guard !submitted else { return }
                    if question.type == "single" { selected = [i] }
                    else if selected.contains(i) { selected.remove(i) } else { selected.insert(i) }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Text(GeminiClient.letter(i))
                            .font(.headline)
                            .frame(width: 28, height: 28)
                            .background(optionBadgeColor(i), in: Circle())
                            .foregroundStyle(selected.contains(i) || (submitted && question.answerIndex.indices.contains(i)) ? .white : .primary)
                        RichText(text: opt, size: 16)
                        Spacer()
                        if submitted && question.answerIndex.indices.contains(i) && selected.contains(i) {
                            // 部分正确时选对项黄色对号，全对绿色对号
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(judgedResult == .partial ? .yellow : .green)
                        } else if submitted && question.answerIndex.indices.contains(i) {
                            // 漏选的正确项：部分正确时橙色漏选标记，其余绿色对号
                            Image(systemName: judgedResult == .partial ? "minus.circle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(judgedResult == .partial ? .orange : .green)
                        } else if submitted && selected.contains(i) {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                    .optionGlassSurface(cornerRadius: 14,
                                        tint: submitted && question.answerIndex.indices.contains(i)
                                            ? (judgedResult == .partial
                                                ? (selected.contains(i) ? .yellow : .orange) : .green)
                                            : (submitted && selected.contains(i) ? .red
                                               : (selected.contains(i) ? .accentColor : nil)),
                                        interactive: !submitted)
                }
                .buttonStyle(.plain)
            }
        }
    }
    private func optionBadgeColor(_ i: Int) -> Color {
        if submitted && question.answerIndex.indices.contains(i) {
            if judgedResult == .partial { return selected.contains(i) ? .yellow : .orange }
            return .green
        }
        if submitted && selected.contains(i) { return .red }
        if selected.contains(i) { return .accentColor }
        return Color.secondary.opacity(0.2)
    }

    private var canSubmit: Bool {
        if isChoice { return !selected.isEmpty }
        if question.type == "fill" { return !fillText.trimmingCharacters(in: .whitespaces).isEmpty }
        return true
    }

    /// 底部固定栏：五工具等宽单行（图标+短标签不折行）+ 提交答案完整可见，
    /// 内容区在栏上方滚动不遮挡（2026-12-18 真机截图修复）。
    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                toolCell(icon: "pencil.and.scribble", title: "草稿", label: "草稿板") {
                    showScratch = true
                }
                toolCell(icon: store.favorites.contains(question.id) ? "star.fill" : "star",
                         title: store.favorites.contains(question.id) ? "已收藏" : "收藏",
                         label: "收藏",
                         active: store.favorites.contains(question.id)) {
                    store.toggleFavorite(id: question.id)
                }
                toolCell(icon: "sparkles", title: "讲解", label: "人工智能讲解") {
                    Task { await runAI(title: "人工智能讲解") { try await GeminiClient.explain(question: question) } }
                }
                toolCell(icon: "checkmark.seal", title: "批改", label: "人工智能批改") {
                    showGrade = true
                }
                toolCell(icon: store.inBasket(question.id) ? "tray.full.fill" : "tray.and.arrow.down",
                         title: store.inBasket(question.id) ? "已加入" : "组卷",
                         label: "加入组卷",
                         active: store.inBasket(question.id)) {
                    store.toggleBasket(id: question.id)
                }
            }
            if !submitted {
                GlassButton(prominent: true, action: { submit() }) {
                    Text("提交答案").font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .disabled(!canSubmit)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .sheet(isPresented: $showGrade) {
            AIGradeView(question: question,
                        initialAnswer: isChoice
                            ? selected.sorted().map { GeminiClient.letter($0) }.joined()
                            : (question.type == "fill" ? fillText : subjectiveText))
        }
    }

    private func toolCell(icon: String, title: String, label: String,
                          active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 17))
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(active ? Color.accentColor : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(RoundedRectangle(cornerRadius: 14))
            .toolGlassCell(active: active)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func submit() {
        submitted = true
        if isChoice {
            let result = question.judge(selected: selected)
            judgedResult = result
            store.recordAnswer(id: question.id, result: result)
        } else if question.type == "fill" {
            let result: JudgeResult = normalize(fillText) == normalize(question.answerText) ? .correct : .wrong
            judgedResult = result
            store.recordAnswer(id: question.id, result: result)
        }
        // 主观题等自评后再记
    }
    private func normalize(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "。", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ViewBuilder
    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let judgedResult {
                switch judgedResult {
                case .correct:
                    Label("答对了", systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(.green)
                case .partial:
                    Label("部分正确（漏选，没错选）· \(PaperScoring.partialScoreText(question, selected: selected))，不进错题本",
                          systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(.yellow)
                    Text("黄色对号是你选对的，橙色标记是漏选的正确项。高考多选/不定项漏选给部分分，错选才不得分。")
                        .font(.footnote).foregroundStyle(.secondary)
                case .wrong:
                    Label("答错了，已加入错题本", systemImage: "xmark.circle.fill")
                        .font(.headline).foregroundStyle(.red)
                }
            }
            Text("参考答案").font(.subheadline.bold())
            RichText(text: question.answerText.isEmpty ? "（无）" : question.answerText, size: 16)
            if !question.explanation.isEmpty {
                Text("解析").font(.subheadline.bold())
                RichText(text: question.explanation, size: 16)
            }
            if !question.source.isEmpty {
                Text("来源：\(question.source)").font(.caption).foregroundStyle(.secondary)
            }
            if question.type == "subjective" && judgedResult == nil {
                HStack(spacing: 10) {
                    Button {
                        judgedResult = .correct
                        store.recordAnswer(id: question.id, result: .correct)
                    } label: { Label("我答对了", systemImage: "checkmark") }
                    .glassButtonStyle()
                    Button {
                        judgedResult = .wrong
                        store.recordAnswer(id: question.id, result: .wrong)
                    } label: { Label("我答错了", systemImage: "xmark") }
                    .glassButtonStyle()
                }
            }
            if let saved = store.gradingRecords[question.id] {
                Text("人工智能批改（本地回看）").font(.subheadline.bold())
                RichText(text: saved.text, size: 14)
            }
            GlassButton(prominent: true, action: { onNext(judgedResult ?? .wrong) }) {
                Text(isLast ? "完成本组" : "下一题").font(.headline).frame(maxWidth: .infinity)
            }
            .disabled(question.type == "subjective" && judgedResult == nil)
        }
        .padding(12)
        .glassSurface(cornerRadius: 12)
    }

    private func runAI(title: String, _ work: @escaping () async throws -> AIResult) async {
        aiTitle = title; aiResult = nil; aiError = nil; aiLoading = true; showAIResult = true
        do { aiResult = try await work() }
        catch { aiError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
        aiLoading = false
    }
}

struct KnowledgeSheetItem: Identifiable { var point: String; var id: String { point } }
