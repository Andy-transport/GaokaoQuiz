import SwiftUI
import AVFoundation

// MARK: - 英语高考 3500 词
// 词表随包 words3500.json（数据不进公开仓，格式见 README）；进度本机持久化，覆盖安装保留。

struct WordEntry: Codable, Identifiable, Hashable {
    var word: String
    var phonetic: String
    var pos: String
    var meaning: String
    var letter: String
    var unit: Int
    var id: String { word.lowercased() }
}

private struct WordsFile: Codable {
    var source: String?
    var words: [WordEntry]
}

struct WordProgress: Codable {
    var status: Int = 0          // 0 未学 1 不认识 2 认识（已掌握）
    var favorite: Bool = false
    var reviewCount: Int = 0
    var quizCorrect: Int = 0
    var quizWrong: Int = 0
    var lastReview: Date? = nil
}

final class WordsStore: ObservableObject {
    static let shared = WordsStore()
    @Published private(set) var words: [WordEntry] = []
    @Published private(set) var sourceNote: String = ""
    @Published var progress: [String: WordProgress] = [:] {
        didSet { saveProgress() }
    }
    @Published var dailyGoal: Int {
        didSet { UserDefaults.standard.set(dailyGoal, forKey: "words3500DailyGoal") }
    }
    @Published private(set) var todayDone: Int = 0
    private var todayKey: String = ""

    private init() {
        dailyGoal = max(5, UserDefaults.standard.integer(forKey: "words3500DailyGoal") == 0
                        ? 30 : UserDefaults.standard.integer(forKey: "words3500DailyGoal"))
        loadWords()
        loadProgress()
        refreshToday()
    }

    private func loadWords() {
        guard let url = Bundle.main.url(forResource: "words3500", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(WordsFile.self, from: data) else { return }
        var seen = Set<String>()
        words = file.words.filter { seen.insert($0.id).inserted }
            .sorted { $0.id < $1.id }
        sourceNote = file.source ?? ""
    }

    private func loadProgress() {
        guard let data = UserDefaults.standard.data(forKey: "words3500Progress"),
              let decoded = try? JSONDecoder().decode([String: WordProgress].self, from: data)
        else { return }
        progress = decoded
    }

    private func saveProgress() {
        if let data = try? JSONEncoder().encode(progress) {
            UserDefaults.standard.set(data, forKey: "words3500Progress")
        }
    }

    private func refreshToday() {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        todayKey = f.string(from: Date())
        if UserDefaults.standard.string(forKey: "words3500TodayKey") == todayKey {
            todayDone = UserDefaults.standard.integer(forKey: "words3500TodayDone")
        } else {
            todayDone = 0
            UserDefaults.standard.set(todayKey, forKey: "words3500TodayKey")
            UserDefaults.standard.set(0, forKey: "words3500TodayDone")
        }
    }

    func state(of w: WordEntry) -> WordProgress { progress[w.id] ?? WordProgress() }

    func mark(_ w: WordEntry, known: Bool) {
        refreshToday()
        var p = state(of: w)
        let firstTimeToday = p.lastReview.map {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
            return !cal.isDateInToday($0)
        } ?? true
        p.status = known ? 2 : 1
        p.reviewCount += 1
        p.lastReview = Date()
        progress[w.id] = p
        if firstTimeToday {
            todayDone += 1
            UserDefaults.standard.set(todayDone, forKey: "words3500TodayDone")
        }
    }

    func toggleFavorite(_ w: WordEntry) {
        var p = state(of: w)
        p.favorite.toggle()
        progress[w.id] = p
    }

    func recordQuiz(_ w: WordEntry, correct: Bool) {
        var p = state(of: w)
        if correct { p.quizCorrect += 1; if p.status == 0 { p.status = 2 } }
        else { p.quizWrong += 1; p.status = 1 }
        p.lastReview = Date()
        progress[w.id] = p
    }

    var learnedCount: Int { words.filter { state(of: $0).status != 0 }.count }
    var masteredCount: Int { words.filter { state(of: $0).status == 2 }.count }
    var unknownCount: Int { words.filter { state(of: $0).status == 1 }.count }
    var favoriteWords: [WordEntry] { words.filter { state(of: $0).favorite } }
    var letters: [String] { Array(Set(words.map { $0.letter })).sorted() }
    var units: [Int] { Array(Set(words.map { $0.unit })).sorted() }

    /// 复习队列：不认识优先（最久未复习在前），其次未学。
    func reviewQueue(limit: Int) -> [WordEntry] {
        let unknown = words.filter { state(of: $0).status == 1 }
            .sorted { (state(of: $0).lastReview ?? .distantPast) < (state(of: $1).lastReview ?? .distantPast) }
        let unseen = words.filter { state(of: $0).status == 0 }
        return Array((unknown + unseen).prefix(limit))
    }

    /// 今日计划队列：先清不认识，再学新词，凑满每日目标。
    func todayQueue() -> [WordEntry] { reviewQueue(limit: dailyGoal) }
}

// MARK: 发音（系统 TTS）
final class WordSpeaker {
    static let shared = WordSpeaker()
    private let synth = AVSpeechSynthesizer()
    func speak(_ word: String) {
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: word)
        u.voice = AVSpeechSynthesisVoice(language: "en-US")
        u.rate = 0.45
        synth.speak(u)
    }
}

// MARK: 首页
struct Words3500HomeView: View {
    @ObservedObject var store = WordsStore.shared
    @State private var session: WordSession? = nil
    @State private var showQuiz = false
    @State private var browseMode = 0   // 0 字母 1 单元 2 收藏 3 不认识
    @State private var search = ""

    struct WordSession: Identifiable {
        let id = UUID()
        var title: String
        var words: [WordEntry]
    }

    var filtered: [WordEntry] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return store.words }
        return store.words.filter {
            $0.id.contains(q) || $0.meaning.contains(search.trimmingCharacters(in: .whitespaces))
        }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("已掌握 \(store.masteredCount)").font(.title3.bold())
                        Text("/ \(store.words.count) 词").foregroundStyle(.secondary)
                        Spacer()
                        Text("已学 \(store.learnedCount) · 不认识 \(store.unknownCount)")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(store.masteredCount),
                                 total: Double(max(store.words.count, 1)))
                    HStack {
                        Text("每日计划 \(store.dailyGoal) 词 · 今日已完成 \(store.todayDone)")
                            .font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        Stepper("", value: $store.dailyGoal, in: 5...200, step: 5)
                            .labelsHidden()
                    }
                    Text("经典高考3500口径与课标词汇表并集校订，实际 \(store.words.count) 词，不凑数；音标释义据开源词典 ECDICT（MIT）整理，缺音标的词条留空。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)

                Button {
                    session = WordSession(title: "今日计划", words: store.todayQueue())
                } label: { Label("开始今日计划", systemImage: "calendar.badge.clock") }
                .disabled(store.words.isEmpty)
                Button {
                    session = WordSession(title: "复习队列", words: store.reviewQueue(limit: 50))
                } label: { Label("复习队列（不认识优先）", systemImage: "arrow.counterclockwise") }
                .disabled(store.words.isEmpty)
                Button { showQuiz = true } label: {
                    Label("单词小测", systemImage: "checkmark.circle")
                }
                .disabled(store.words.count < 4)
            }

            if store.words.isEmpty {
                Section {
                    Text("词表数据未随包提供。").foregroundStyle(.secondary)
                }
            } else if !search.isEmpty {
                Section("搜索结果 \(filtered.count)") {
                    ForEach(filtered) { w in WordRow(word: w) }
                }
            } else {
                Section {
                    Picker("浏览方式", selection: $browseMode) {
                        Text("按字母").tag(0)
                        Text("按单元").tag(1)
                        Text("收藏").tag(2)
                        Text("不认识").tag(3)
                    }
                    .pickerStyle(.segmented)
                }
                if browseMode == 0 {
                    ForEach(store.letters, id: \.self) { letter in
                        Section(letter) {
                            ForEach(store.words.filter { $0.letter == letter }) { w in WordRow(word: w) }
                        }
                    }
                } else if browseMode == 1 {
                    ForEach(store.units, id: \.self) { unit in
                        Section("单元 \(unit)") {
                            ForEach(store.words.filter { $0.unit == unit }) { w in WordRow(word: w) }
                        }
                    }
                } else if browseMode == 2 {
                    Section("收藏 \(store.favoriteWords.count)") {
                        if store.favoriteWords.isEmpty {
                            Text("还没有收藏的词，点词条右侧星标收藏。").foregroundStyle(.secondary)
                        }
                        ForEach(store.favoriteWords) { w in WordRow(word: w) }
                    }
                } else {
                    Section("不认识 \(store.unknownCount)") {
                        if store.unknownCount == 0 {
                            Text("暂无标记为不认识的词。").foregroundStyle(.secondary)
                        }
                        ForEach(store.words.filter { store.state(of: $0).status == 1 }) { w in
                            WordRow(word: w)
                        }
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "搜索单词或中文释义")
        .navigationTitle("3500词")
        .fullScreenCover(item: $session) { s in
            WordCardSessionView(title: s.title, words: s.words)
        }
        .sheet(isPresented: $showQuiz) { NavigationStack { WordQuizView() } }
    }
}

struct WordRow: View {
    @ObservedObject var store = WordsStore.shared
    var word: WordEntry
    var body: some View {
        let p = store.state(of: word)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(word.word).font(.headline)
                    if !word.phonetic.isEmpty {
                        Text("/\(word.phonetic)/").font(.caption).foregroundStyle(.secondary)
                    }
                    if p.status == 2 {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.caption)
                    } else if p.status == 1 {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.orange).font(.caption)
                    }
                }
                Text((word.pos.isEmpty ? "" : word.pos + " ") + word.meaning)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button { WordSpeaker.shared.speak(word.word) } label: {
                Image(systemName: "speaker.wave.2")
            }
            .buttonStyle(.borderless)
            Button { store.toggleFavorite(word) } label: {
                Image(systemName: p.favorite ? "star.fill" : "star")
                    .foregroundStyle(p.favorite ? .yellow : .secondary)
            }
            .buttonStyle(.borderless)
        }
    }
}

// MARK: 翻卡学习
struct WordCardSessionView: View {
    @ObservedObject var store = WordsStore.shared
    @Environment(\.dismiss) var dismiss
    var title: String
    var words: [WordEntry]
    @State private var index = 0
    @State private var flipped = false
    @State private var knownCount = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if words.isEmpty {
                    Text("队列为空，今天的词都学完了。").foregroundStyle(.secondary)
                    Button("完成") { dismiss() }
                } else if index >= words.count {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill").font(.largeTitle).foregroundStyle(.green)
                        Text("本组完成").font(.title2.bold())
                        Text("认识 \(knownCount) / \(words.count)，不认识的已进复习队列。")
                            .foregroundStyle(.secondary)
                        Button("完成") { dismiss() }.buttonStyle(.borderedProminent)
                    }
                } else {
                    let w = words[index]
                    ProgressView(value: Double(index), total: Double(words.count))
                    Text("\(index + 1) / \(words.count)").font(.footnote).foregroundStyle(.secondary)
                    ZStack {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                        VStack(spacing: 14) {
                            HStack {
                                Spacer()
                                Button { store.toggleFavorite(w) } label: {
                                    Image(systemName: store.state(of: w).favorite ? "star.fill" : "star")
                                        .foregroundStyle(store.state(of: w).favorite ? .yellow : .secondary)
                                }
                            }
                            Text(w.word).font(.system(size: 40, weight: .bold))
                            if !w.phonetic.isEmpty {
                                Text("/\(w.phonetic)/").foregroundStyle(.secondary)
                            }
                            Button { WordSpeaker.shared.speak(w.word) } label: {
                                Label("发音", systemImage: "speaker.wave.2.fill")
                            }
                            .buttonStyle(.bordered)
                            if flipped {
                                Divider()
                                Text((w.pos.isEmpty ? "" : w.pos + " ") + w.meaning)
                                    .font(.title3).multilineTextAlignment(.center)
                            } else {
                                Text("点卡片看释义").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .padding(24)
                    }
                    .frame(maxHeight: 380)
                    .onTapGesture { withAnimation { flipped.toggle() } }
                    HStack(spacing: 16) {
                        Button {
                            store.mark(w, known: false); advance()
                        } label: {
                            Label("不认识", systemImage: "xmark").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered).tint(.orange).controlSize(.large)
                        Button {
                            store.mark(w, known: true); knownCount += 1; advance()
                        } label: {
                            Label("认识", systemImage: "checkmark").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    }
                }
                Spacer()
            }
            .padding()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("退出") { dismiss() }
                }
            }
        }
    }

    private func advance() {
        flipped = false
        index += 1
    }
}

// MARK: 小测
struct WordQuizView: View {
    @ObservedObject var store = WordsStore.shared
    @Environment(\.dismiss) var dismiss
    @State private var mode = 0   // 0 看词选义 1 看义选词
    @State private var questions: [WordEntry] = []
    @State private var options: [WordEntry] = []
    @State private var index = 0
    @State private var picked: String? = nil
    @State private var score = 0
    @State private var finished = false

    var body: some View {
        VStack(spacing: 18) {
            Picker("小测方式", selection: $mode) {
                Text("看词选义").tag(0)
                Text("看义选词").tag(1)
            }
            .pickerStyle(.segmented)
            .onChange(of: mode) { _ in start() }

            if finished {
                Spacer()
                Image(systemName: "checkmark.seal.fill").font(.largeTitle).foregroundStyle(.green)
                Text("小测完成").font(.title2.bold())
                Text("答对 \(score) / \(questions.count)，答错的词已进复习队列。")
                    .foregroundStyle(.secondary)
                Button("再测一组") { start() }.buttonStyle(.borderedProminent)
                Button("完成") { dismiss() }
                Spacer()
            } else if index < questions.count {
                let w = questions[index]
                ProgressView(value: Double(index), total: Double(max(questions.count, 1)))
                Text("\(index + 1) / \(questions.count) · 已答对 \(score)")
                    .font(.footnote).foregroundStyle(.secondary)
                if mode == 0 {
                    HStack(spacing: 10) {
                        Text(w.word).font(.system(size: 34, weight: .bold))
                        Button { WordSpeaker.shared.speak(w.word) } label: {
                            Image(systemName: "speaker.wave.2.fill")
                        }
                    }
                    if !w.phonetic.isEmpty {
                        Text("/\(w.phonetic)/").foregroundStyle(.secondary)
                    }
                } else {
                    Text(w.meaning).font(.title3.bold()).multilineTextAlignment(.center)
                }
                VStack(spacing: 10) {
                    ForEach(options) { opt in
                        let isAnswer = opt.id == w.id
                        let isPicked = picked == opt.id
                        Button {
                            guard picked == nil else { return }
                            picked = opt.id
                            let correct = isAnswer
                            if correct { score += 1 }
                            store.recordQuiz(w, correct: correct)
                        } label: {
                            HStack {
                                Text(mode == 0 ? opt.meaning : opt.word)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                if picked != nil && isAnswer {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                } else if isPicked {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .glassSurface(cornerRadius: 14,
                                          tint: picked == nil ? nil
                                              : (isAnswer ? .green : (isPicked ? .red : nil)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if picked != nil {
                    Text("\(w.word)  \(w.pos) \(w.meaning)").font(.subheadline).foregroundStyle(.secondary)
                    Button(index + 1 >= questions.count ? "看结果" : "下一题") { next() }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
                Spacer()
            } else {
                Spacer()
                Text("词表不足，无法出题。").foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding()
        .navigationTitle("单词小测")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("退出") { dismiss() } }
        }
        .onAppear { if questions.isEmpty { start() } }
    }

    private func start() {
        // 优先测不认识与已学的词，不足时从全表补
        var pool = store.words.filter { store.state(of: $0).status != 0 }
        if pool.count < 10 { pool += store.words.filter { store.state(of: $0).status == 0 }.shuffled() }
        questions = Array(pool.shuffled().prefix(10))
        index = 0; score = 0; finished = false
        makeOptions()
    }

    private func makeOptions() {
        picked = nil
        guard index < questions.count else { return }
        let w = questions[index]
        var distractors: [WordEntry] = []
        var seenMeaning = Set([w.meaning])
        for cand in store.words.shuffled() where cand.id != w.id {
            if mode == 0 && seenMeaning.contains(cand.meaning) { continue }
            seenMeaning.insert(cand.meaning)
            distractors.append(cand)
            if distractors.count == 3 { break }
        }
        options = (distractors + [w]).shuffled()
    }

    private func next() {
        if index + 1 >= questions.count { finished = true }
        else { index += 1; makeOptions() }
    }
}
