import SwiftUI

// MARK: - 公式与基础（六科：公式卡/基础卡翻面背诵、填空选择、手写默写、基础题）
struct FormulaPracticeHomeView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        List {
            Section("公式与基础卡（六科）") {
                ForEach(Subject.allCases) { s in
                    let cards = FormulaHandbook.items.filter { $0.subject == s.rawValue }
                    NavigationLink { FormulaCardView(subject: s) } label: {
                        HStack {
                            Label(s.name + cardKindName(s), systemImage: s.icon)
                            Spacer()
                            Text("\(cards.count) 张卡").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("基础题练习（只抽基础难度）") {
                NavigationLink { BasicPracticeView() } label: {
                    Label("按科目+知识点练基础题", systemImage: "leaf")
                }
            }
            Section("公式手册") {
                NavigationLink { FormulaHandbookView() } label: {
                    Label("查看全部公式/基础卡", systemImage: "function")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("公式与基础")
    }
    func cardKindName(_ s: Subject) -> String {
        switch s {
        case .math, .physics, .chemistry, .geography: return "公式"
        case .chinese, .english: return "基础卡"
        }
    }
}

// 间隔重复状态：key -> (level, dueTimestamp)
enum FormulaSRS {
    static func load() -> [String: [Double]] {
        UserDefaults.standard.dictionary(forKey: "formulaSRS") as? [String: [Double]] ?? [:]
    }
    static func mark(key: String, remembered: Bool) {
        var all = load()
        let level = remembered ? min((all[key]?[0] ?? 0) + 1, 5) : 0
        let days: Double = remembered ? [1, 2, 4, 7, 15][Int(level)] : 0
        all[key] = [level, Date().timeIntervalSince1970 + days * 86400]
        UserDefaults.standard.set(all, forKey: "formulaSRS")
    }
    static func isDue(key: String) -> Bool {
        guard let v = load()[key] else { return true }
        return Date().timeIntervalSince1970 >= v[1]
    }
}

struct FormulaCardView: View {
    @EnvironmentObject var store: Store
    let subject: Subject
    @State private var mode = "card"   // card 翻面 | quiz 填空选择 | write 手写默写
    @State private var index = 0
    @State private var flipped = false
    @State private var showGrade = false
    @State private var onlyDue = false

    var cards: [FormulaItem] {
        let all = FormulaHandbook.items.filter { $0.subject == subject.rawValue }
        return onlyDue ? all.filter { FormulaSRS.isDue(key: key($0)) } : all
    }
    func key(_ item: FormulaItem) -> String { item.subject + "|" + item.name }
    var current: FormulaItem? { cards.indices.contains(index) ? cards[index] : nil }

    var body: some View {
        VStack(spacing: 14) {
            Picker("模式", selection: $mode) {
                Text("翻面背诵").tag("card")
                Text("填空选择").tag("quiz")
                Text("手写默写").tag("write")
            }
            .pickerStyle(.segmented)
            Toggle("只看到期/不熟的卡", isOn: $onlyDue)
                .onChange(of: onlyDue) { _ in index = 0; flipped = false }
            if cards.isEmpty {
                ContentUnavailableViewCompat(title: "没有到期的卡",
                    message: "这一科的卡都记住了且未到期。关掉「只看到期」可全部复习。")
            } else if mode == "quiz" {
                FormulaQuizView(subject: subject)
            } else if let item = current {
                ScrollView {
                    VStack(spacing: 14) {
                        Text("\(index + 1)/\(cards.count) · \(item.category)")
                            .font(.caption).foregroundStyle(.secondary)
                        VStack(spacing: 14) {
                            Text(item.name).font(.title3.bold())
                            if flipped || mode == "write" {
                                if mode == "card" {
                                    RichText(text: item.formula, size: 20)
                                    if !item.note.isEmpty {
                                        RichText(text: "适用条件/易错点：" + item.note, size: 14)
                                            .foregroundStyle(.secondary)
                                    }
                                } else {
                                    Text("先在草稿板手写默写，再送人工智能识别批改；没填 Key 时翻面对照自评。")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    if flipped {
                                        RichText(text: item.formula, size: 20)
                                        if !item.note.isEmpty {
                                            RichText(text: item.note, size: 14).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            } else {
                                Text("默想公式/内容，点下面翻面核对")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity)
                        .glassSurface(cornerRadius: 20, interactive: true)
                        .onTapGesture { withAnimation { flipped.toggle() } }
                        HStack(spacing: 10) {
                            GlassButton(action: { index = max(0, index - 1); flipped = false }) {
                                Label("上一张", systemImage: "chevron.left")
                            }.disabled(index == 0)
                            GlassButton(prominent: true, action: { withAnimation { flipped.toggle() } }) {
                                Label(flipped ? "盖住" : "翻面看答案", systemImage: "rectangle.on.rectangle.angled")
                            }
                            GlassButton(action: { index = min(cards.count - 1, index + 1); flipped = false }) {
                                Label("下一张", systemImage: "chevron.right")
                            }.disabled(index >= cards.count - 1)
                        }
                        if mode == "write" {
                            GlassButton(prominent: true, action: { showGrade = true }) {
                                Label("手写默写送人工智能批改", systemImage: "pencil.and.scribble")
                            }
                        }
                        HStack(spacing: 10) {
                            GlassButton(action: {
                                FormulaSRS.mark(key: key(item), remembered: false)
                                next()
                            }) { Label("还不熟", systemImage: "arrow.counterclockwise") }
                            GlassButton(action: {
                                FormulaSRS.mark(key: key(item), remembered: true)
                                next()
                            }) { Label("记住了", systemImage: "checkmark") }
                        }
                    }
                    .padding()
                }
            }
        }
        .padding(.horizontal)
        .appGlassBackground()
        .navigationTitle(subject.name + (subject == .chinese || subject == .english ? "基础卡" : "公式练习"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showGrade) {
            if let item = current {
                AIGradeView(question: syntheticQuestion(item), initialAnswer: "")
            }
        }
    }
    private func next() {
        flipped = false
        if index + 1 < cards.count { index += 1 }
    }
    private func syntheticQuestion(_ item: FormulaItem) -> Question {
        Question(id: "formula-\(item.subject)-\(item.name)", subject: item.subject, kind: "mock",
                 year: nil, paper: "公式默写", number: "", type: "subjective", material: "",
                 stem: "默写：\(item.name)", options: [], answerIndex: .none,
                 answerText: item.formula + (item.note.isEmpty ? "" : "（\(item.note)）"),
                 explanation: "", knowledge: [], difficulty: 1, figureNote: "", source: "公式手册")
    }
}

// 公式填空/选择：选对公式、挖空关键部分
struct FormulaQuizView: View {
    @EnvironmentObject var store: Store
    let subject: Subject
    @State private var round: [(item: FormulaItem, options: [String], answer: Int, cloze: Bool)] = []
    @State private var index = 0
    @State private var picked: Int? = nil
    @State private var correctCount = 0
    @State private var finished = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if round.isEmpty {
                    GlassButton(prominent: true, action: { start() }) {
                        Label("开始一组（10 题）", systemImage: "play.fill")
                    }
                } else if finished {
                    Text("本组完成：答对 \(correctCount)/\(round.count)")
                        .font(.headline)
                    GlassButton(prominent: true, action: { start() }) {
                        Label("再来一组", systemImage: "arrow.counterclockwise")
                    }
                } else {
                    let entry = round[index]
                    Text("\(index + 1)/\(round.count) · \(entry.cloze ? "填空：选出挖空部分" : "选择：选对公式/内容")")
                        .font(.caption).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(entry.item.name).font(.headline)
                        if entry.cloze {
                            RichText(text: clozeText(entry.item), size: 18)
                        } else {
                            Text("下面哪一项是它的正确公式/内容？").foregroundStyle(.secondary)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassSurface(cornerRadius: 18)
                    ForEach(Array(entry.options.enumerated()), id: \.offset) { i, opt in
                        Button {
                            guard picked == nil else { return }
                            picked = i
                            if i == entry.answer {
                                correctCount += 1
                                FormulaSRS.mark(key: entry.item.subject + "|" + entry.item.name,
                                                remembered: true)
                            } else {
                                FormulaSRS.mark(key: entry.item.subject + "|" + entry.item.name,
                                                remembered: false)
                                store.addPracticeQuestion(entry.item)
                            }
                        } label: {
                            HStack {
                                Text(GeminiClient.letter(i)).font(.headline)
                                RichText(text: opt, size: 16)
                                Spacer()
                                if let picked {
                                    if i == entry.answer {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                    } else if i == picked {
                                        Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                                    }
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .optionGlassSurface(cornerRadius: 14,
                                      tint: picked != nil && i == entry.answer ? .green
                                          : (picked == i ? .red : nil),
                                      interactive: picked == nil)
                    }
                    if picked != nil {
                        VStack(alignment: .leading, spacing: 6) {
                            RichText(text: "正确：" + entry.item.formula, size: 16)
                            if !entry.item.note.isEmpty {
                                RichText(text: entry.item.note, size: 14).foregroundStyle(.secondary)
                            }
                            if picked != entry.answer {
                                Text("答错已加入错题本（公式练习题）。").font(.footnote).foregroundStyle(.red)
                            }
                        }
                        .padding(12)
                        .glassSurface(cornerRadius: 14)
                        GlassButton(prominent: true, action: {
                            picked = nil
                            if index + 1 < round.count { index += 1 } else { finished = true }
                        }) { Text(index + 1 < round.count ? "下一题" : "完成") }
                    }
                }
            }
            .padding()
        }
        .onAppear { if round.isEmpty { start() } }
    }
    private func clozeText(_ item: FormulaItem) -> String {
        // 挖空等号右侧（无等号则挖空后半）
        let f = item.formula
        if let eq = f.firstIndex(of: "=") {
            return String(f[...eq]) + " ____"
        }
        return "____（\(item.category)）"
    }
    private func clozeAnswer(_ item: FormulaItem) -> String {
        let f = item.formula
        if let eq = f.firstIndex(of: "=") {
            return String(f[f.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
        }
        return f
    }
    private func start() {
        let pool = FormulaHandbook.items.filter { $0.subject == subject.rawValue }.shuffled()
        let pickedItems = Array(pool.prefix(10))
        round = pickedItems.enumerated().map { idx, item in
            let cloze = idx % 2 == 1
            let correct = cloze ? clozeAnswer(item) : item.formula
            var distractors = pool.filter { $0.name != item.name }
                .map { cloze ? clozeAnswer($0) : $0.formula }
                .filter { $0 != correct }
            distractors = Array(Set(distractors)).shuffled()
            var options = Array(distractors.prefix(3)) + [correct]
            options.shuffle()
            return (item: item, options: options, answer: options.firstIndex(of: correct) ?? 0, cloze: cloze)
        }
        index = 0; picked = nil; correctCount = 0; finished = false
    }
}

// MARK: 基础题练习
struct BasicPracticeView: View {
    @EnvironmentObject var store: Store
    @State private var subject: Subject = .math
    @State private var point = "all"
    @State private var count = 10
    @State private var quiz: QuizConfig? = nil
    @State private var showGenerate = false

    var basicPool: [Question] {
        store.questions.filter { $0.subject == subject.rawValue && $0.difficulty <= 2
            && (point == "all" || $0.knowledge.contains(point)) }
    }
    func pointStats(_ point: String) -> (total: Int, attempts: Int, correct: Int) {
        let qs = store.questions.filter { $0.subject == subject.rawValue
            && $0.difficulty <= 2 && $0.knowledge.contains(point) }
        var a = 0, c = 0
        for q in qs { if let r = store.records[q.id] { a += r.attempts; c += r.correct } }
        return (qs.count, a, c)
    }
    var body: some View {
        Form {
            Section("基础题条件（只抽难度 1-2 星，不拿难题凑）") {
                Picker("科目", selection: $subject) {
                    ForEach(Subject.allCases) { s in Text(s.name).tag(s) }
                }
                .onChange(of: subject) { _ in point = "all" }
                Picker("知识点", selection: $point) {
                    Text("全部知识点").tag("all")
                    ForEach(store.knowledgePoints(subject: subject.rawValue), id: \.self) { p in
                        Text("\(p)（基础题 \(pointStats(p).total)）").tag(p)
                    }
                }
                Picker("每组题量", selection: $count) {
                    Text("10 题").tag(10); Text("20 题").tag(20)
                }
                .pickerStyle(.segmented)
                Text("符合条件的基础题共 \(basicPool.count) 道（真题 \(basicPool.filter { $0.kind == "real" }.count) · 模拟 \(basicPool.filter { $0.kind != "real" }.count)，题内标清真题/模拟）"
                     + (basicPool.count < count ? "，不足 \(count) 题就练这 \(basicPool.count) 题，不拿难题凑。" : ""))
                    .font(.footnote).foregroundStyle(.secondary)
                GlassButton(prominent: true, action: {
                    let picked = Array(basicPool.shuffled().prefix(count))
                    quiz = QuizConfig(title: "\(subject.name)基础题", questionIDs: picked.map { $0.id })
                }) { Label("开始基础题练习", systemImage: "play.fill") }
                .disabled(basicPool.isEmpty)
                GlassButton(action: { showGenerate = true }) {
                    Label("人工智能生成基础模拟题补题", systemImage: "sparkles")
                }
            }
            Section("各知识点基础题正确率（薄弱标红，优先练）") {
                ForEach(store.knowledgePoints(subject: subject.rawValue), id: \.self) { p in
                    let st = pointStats(p)
                    HStack {
                        Text(p)
                        Spacer()
                        if st.total == 0 {
                            Text("暂无基础题").font(.caption).foregroundStyle(.orange)
                        } else if st.attempts == 0 {
                            Text("\(st.total) 题 · 未练习").font(.caption).foregroundStyle(.secondary)
                        } else {
                            let pct = Int(Double(st.correct) / Double(st.attempts) * 100)
                            Text("\(pct)%（\(st.correct)/\(st.attempts)）")
                                .font(.caption.bold())
                                .foregroundStyle(pct < 60 ? .red : (pct < 80 ? .orange : .green))
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { point = p }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("基础题练习")
        .fullScreenCover(item: $quiz) { cfg in QuizSessionView(config: cfg) }
        .sheet(isPresented: $showGenerate) {
            AIGenerateView(presetSubject: subject, presetPoint: point == "all" ? "" : point)
        }
    }
}
