import Foundation

enum Subject: String, CaseIterable, Codable, Identifiable {
    case chinese, math, english, physics, chemistry, geography
    var id: String { rawValue }
    var name: String {
        switch self {
        case .chinese: return "语文"
        case .math: return "数学"
        case .english: return "英语"
        case .physics: return "物理"
        case .chemistry: return "化学"
        case .geography: return "地理"
        }
    }
    var icon: String {
        switch self {
        case .chinese: return "character.book.closed"
        case .math: return "function"
        case .english: return "textformat.abc"
        case .physics: return "atom"
        case .chemistry: return "flask"
        case .geography: return "globe.asia.australia"
        }
    }
}

enum AnswerIndex: Codable, Hashable {
    case single(Int)
    case multiple([Int])
    case none
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .none }
        else if let v = try? c.decode(Int.self) { self = .single(v) }
        else if let v = try? c.decode([Int].self) { self = .multiple(v) }
        else { self = .none }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .single(let v): try c.encode(v)
        case .multiple(let v): try c.encode(v)
        case .none: try c.encodeNil()
        }
    }
    var indices: Set<Int> {
        switch self {
        case .single(let v): return [v]
        case .multiple(let v): return Set(v)
        case .none: return []
        }
    }
}

struct Question: Codable, Identifiable, Hashable {
    var id: String
    var subject: String
    var kind: String            // real | mock
    var year: Int?
    var paper: String
    var number: String
    var type: String            // single|multiple|fill|subjective
    var material: String
    var stem: String
    var options: [String]
    var answerIndex: AnswerIndex
    var answerText: String
    var explanation: String
    var knowledge: [String]
    var difficulty: Int
    var figureNote: String
    var figure: String = ""        // 原卷真实图文件名（包内 figures/）或 mock-diagram:* 模拟示意图
    var score: Int = 0             // 模拟卷分值（0=按题型预估）
    var source: String

    enum CodingKeys: String, CodingKey {
        case id, subject, kind, year, paper, number, type, material, stem, options
        case answerIndex, answerText, explanation, knowledge, difficulty, figureNote, figure, score, source
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        subject = (try? c.decode(String.self, forKey: .subject)) ?? "math"
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "mock"
        year = try? c.decodeIfPresent(Int.self, forKey: .year)
        paper = (try? c.decode(String.self, forKey: .paper)) ?? ""
        number = (try? c.decode(String.self, forKey: .number)) ?? ""
        type = (try? c.decode(String.self, forKey: .type)) ?? "single"
        material = (try? c.decode(String.self, forKey: .material)) ?? ""
        stem = (try? c.decode(String.self, forKey: .stem)) ?? ""
        options = (try? c.decode([String].self, forKey: .options)) ?? []
        answerIndex = (try? c.decode(AnswerIndex.self, forKey: .answerIndex)) ?? .none
        answerText = (try? c.decode(String.self, forKey: .answerText)) ?? ""
        explanation = (try? c.decode(String.self, forKey: .explanation)) ?? ""
        knowledge = (try? c.decode([String].self, forKey: .knowledge)) ?? []
        difficulty = (try? c.decode(Int.self, forKey: .difficulty)) ?? 3
        figureNote = (try? c.decode(String.self, forKey: .figureNote)) ?? ""
        figure = (try? c.decode(String.self, forKey: .figure)) ?? ""
        score = (try? c.decode(Int.self, forKey: .score)) ?? 0
        source = (try? c.decode(String.self, forKey: .source)) ?? ""
    }
    init(id: String, subject: String, kind: String, year: Int?, paper: String, number: String,
         type: String, material: String, stem: String, options: [String], answerIndex: AnswerIndex,
         answerText: String, explanation: String, knowledge: [String], difficulty: Int,
         figureNote: String, source: String) {
        self.id = id; self.subject = subject; self.kind = kind; self.year = year
        self.paper = paper; self.number = number; self.type = type; self.material = material
        self.stem = stem; self.options = options; self.answerIndex = answerIndex
        self.answerText = answerText; self.explanation = explanation; self.knowledge = knowledge
        self.difficulty = difficulty; self.figureNote = figureNote; self.source = source
    }
    var subjectName: String { Subject(rawValue: subject)?.name ?? subject }
    var kindName: String { kind == "real" ? "真题" : "模拟题" }
    var typeName: String {
        switch type {
        case "single": return "单选"
        case "multiple": return "多选"
        case "fill": return "填空"
        case "subjective": return "主观题"
        default: return type
        }
    }
    var metaLine: String {
        var parts = [subjectName, kindName, typeName]
        if let y = year { parts.append("\(y)年") }
        if !paper.isEmpty { parts.append(paper) }
        if !number.isEmpty { parts.append("第\(number)题") }
        return parts.joined(separator: " · ")
    }
}

struct KnowledgeGroup: Codable, Identifiable, Hashable {
    var subject: String
    var category: String
    var points: [String]
    var id: String { subject + "|" + category }
    enum CodingKeys: String, CodingKey { case subject, category, points }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subject = (try? c.decode(String.self, forKey: .subject)) ?? ""
        category = (try? c.decode(String.self, forKey: .category)) ?? ""
        points = (try? c.decode([String].self, forKey: .points)) ?? []
    }
}

struct PaperAudit: Codable, Identifiable, Hashable {
    var subject: String
    var year: Int?
    var paper: String
    var totalQuestions: Int
    var included: Int
    var residuals: [String]
    var source: String
    var id: String { subject + "|" + paper }
    enum CodingKeys: String, CodingKey { case subject, year, paper, totalQuestions, included, residuals, source }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subject = (try? c.decode(String.self, forKey: .subject)) ?? ""
        year = try? c.decodeIfPresent(Int.self, forKey: .year)
        paper = (try? c.decode(String.self, forKey: .paper)) ?? ""
        totalQuestions = (try? c.decode(Int.self, forKey: .totalQuestions)) ?? 0
        included = (try? c.decode(Int.self, forKey: .included)) ?? 0
        residuals = (try? c.decode([String].self, forKey: .residuals)) ?? []
        source = (try? c.decode(String.self, forKey: .source)) ?? ""
    }
}

struct QuestionBank: Codable {
    var questions: [Question]
    var knowledge: [KnowledgeGroup]
    var papers: [PaperAudit]
    enum CodingKeys: String, CodingKey { case questions, knowledge, papers }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        questions = (try? c.decode([Question].self, forKey: .questions)) ?? []
        knowledge = (try? c.decode([KnowledgeGroup].self, forKey: .knowledge)) ?? []
        papers = (try? c.decode([PaperAudit].self, forKey: .papers)) ?? []
    }
    init(questions: [Question], knowledge: [KnowledgeGroup], papers: [PaperAudit]) {
        self.questions = questions; self.knowledge = knowledge; self.papers = papers
    }
}

/// 判分结果：多选/不定项漏选不错选 = 部分正确（高考给部分分），不算答错、不进错题本。
enum JudgeResult: Equatable {
    case correct
    case partial   // 漏选但没错选
    case wrong     // 错选任一 / 单选填空答错
}

extension Question {
    /// 选择题判分（刷题/整卷/组卷统一口径）。
    func judge(selected: Set<Int>) -> JudgeResult {
        let answer = answerIndex.indices
        if selected == answer { return .correct }
        if type == "multiple", !selected.isEmpty, selected.isSubset(of: answer) { return .partial }
        return .wrong
    }
}

struct AnswerRecord: Codable {
    var attempts: Int = 0
    var correct: Int = 0
    var partial: Int = 0
    var lastCorrect: Bool = false
    var lastPartial: Bool = false
    enum CodingKeys: String, CodingKey { case attempts, correct, partial, lastCorrect, lastPartial }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        attempts = (try? c.decode(Int.self, forKey: .attempts)) ?? 0
        correct = (try? c.decode(Int.self, forKey: .correct)) ?? 0
        partial = (try? c.decode(Int.self, forKey: .partial)) ?? 0
        lastCorrect = (try? c.decode(Bool.self, forKey: .lastCorrect)) ?? false
        lastPartial = (try? c.decode(Bool.self, forKey: .lastPartial)) ?? false
    }
}

struct QuizConfig: Identifiable {
    let id = UUID()
    var title: String
    var questionIDs: [String]
    var startIndex: Int = 0
}
