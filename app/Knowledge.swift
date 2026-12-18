import SwiftUI
import UIKit

// MARK: - 知识点（独立功能：目录树/搜索/收藏/掌握度/详情/手册PDF）
struct KnowledgeDetail: Codable, Identifiable {
var subject: String
var point: String
var concept: String
var method: String
var pitfalls: String
var formulas: [String]
var id: String { subject + "|" + point}
enum CodingKeys: String, CodingKey { case subject, point, concept, method, pitfalls, formulas}
init(from decoder: Decoder) throws {
let c = try decoder.container(keyedBy: CodingKeys.self)
subject = (try? c.decode(String.self, forKey: .subject)) ?? ""
point = (try? c.decode(String.self, forKey: .point)) ?? ""
concept = (try? c.decode(String.self, forKey: .concept)) ?? ""
method = (try? c.decode(String.self, forKey: .method)) ?? ""
pitfalls = (try? c.decode(String.self, forKey: .pitfalls)) ?? ""
formulas = (try? c.decode([String].self, forKey: .formulas)) ?? []
}
}

enum KnowledgeDetailLoader {
static let all: [KnowledgeDetail] = {
guard let url = Bundle.main.url(forResource: "knowledge-detail", withExtension: "json"),
let data = try? Data(contentsOf: url),
let decoded = try? JSONDecoder().decode([KnowledgeDetail].self, from: data)
else { return []}
return decoded
}()
static func detail(subject: String, point: String) -> KnowledgeDetail? {
all.first { $0.subject == subject && $0.point == point}
}
}

private func masteryLine(_ m: (attempts: Int, correct: Int, total: Int)) -> String {
    let a = m.total == 0 ? "暂无题目" : "\(m.total) 题"
    let b = m.attempts > 0 ? " · 已做 \(m.attempts) 次" : " · 未练习"
    return a + b
}

struct KnowledgeHomeView: View {
@EnvironmentObject var store: Store
@State private var subject: Subject = .math
@State private var query = ""
@State private var favorites: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "knowledgeFavorites") ?? [])
@State private var showExport = false

var groups: [KnowledgeGroup] {
store.knowledgeGroups.filter { $0.subject == subject.rawValue}
}
func matches(_ point: String) -> Bool {
query.isEmpty || point.contains(query)
|| (KnowledgeDetailLoader.detail(subject: subject.rawValue, point: point)?.concept.contains(query) ?? false)
}
var body: some View {
VStack(spacing: 0) {
Picker("科目", selection: $subject) {
ForEach(Subject.allCases) { s in Text(s.name).tag(s)}
}
.pickerStyle(.segmented)
.padding()
List {
Section {
HStack {
Text("\(subject.name)知识点 \(store.knowledgePoints(subject: subject.rawValue).count) 个 · 已收藏 \(favorites.filter { $0.hasPrefix(subject.rawValue + "|")}.count) 个")
.font(.footnote).foregroundStyle(.secondary)
Spacer()
GlassButton(action: { showExport = true}) {
Label("手册 PDF", systemImage: "printer")
}
}
}
if !favorites.isEmpty {
Section("收藏的知识点") {
ForEach(Array(favorites).sorted(), id: \.self) { key in
let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
if parts.count == 2, let s = Subject(rawValue: parts[0]) {
NavigationLink {
KnowledgeDetailView(subject: s, point: parts[1])
} label: { Text("\(s.name) · \(parts[1])")}
}
}
}
}
ForEach(groups) { g in
let points = g.points.filter { matches($0)}
if !points.isEmpty {
Section(g.category) {
ForEach(points, id: \.self) { point in
let m = store.mastery(point: point)
NavigationLink {
KnowledgeDetailView(subject: subject, point: point)
} label: {
HStack {
VStack(alignment:.leading, spacing: 3) {
Text(point)
Text(masteryLine(m))
.font(.caption).foregroundStyle(.secondary)
}
Spacer()
if favorites.contains(subject.rawValue + "|" + point) {
Image(systemName: "star.fill").foregroundStyle(.orange)
}
if m.attempts > 0 {
let pct = Int(Double(m.correct) / Double(m.attempts) * 100)
Text("掌握度 \(pct)%").font(.caption.bold())
.foregroundStyle(pct >= 80 ? .green : (pct >= 50 ? .orange : .red))
}
}
}
.swipeActions {
Button { toggleFavorite(point)} label: {
Label(favorites.contains(subject.rawValue + "|" + point) ? "取消收藏": "收藏",
systemImage: "star")
}
}
}
}
}
}
}
}
.scrollContentBackground(.hidden)
.appGlassBackground()
.navigationTitle("知识点")
.searchable(text: $query, prompt: "搜索知识点")
.sheet(isPresented: $showExport) {
KnowledgeExportView(subject: subject)
}
}
private func toggleFavorite(_ point: String) {
let key = subject.rawValue + "|" + point
if favorites.contains(key) { favorites.remove(key)} else { favorites.insert(key)}
UserDefaults.standard.set(Array(favorites), forKey: "knowledgeFavorites")
}
}

struct KnowledgeDetailView: View {
@EnvironmentObject var store: Store
let subject: Subject
let point: String
@State private var quiz: QuizConfig? = nil
@State private var aiText: String? = nil
@State private var aiReasoning: String = ""
@State private var aiLoading = false
@State private var aiError: String? = nil
@State private var favorites: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "knowledgeFavorites") ?? [])

var detail: KnowledgeDetail? { KnowledgeDetailLoader.detail(subject: subject.rawValue, point: point)}
var examples: [Question] {
let qs = store.questions.filter { $0.subject == subject.rawValue && $0.knowledge.contains(point)}
return Array(qs.filter { $0.kind == "real"}.prefix(5) + qs.filter { $0.kind != "real"}.prefix(2))
}
var relatedFormulas: [FormulaItem] {
FormulaHandbook.items.filter { $0.subject == subject.rawValue
&& (point.contains($0.category) || $0.name.contains(point)
|| point.split(separator: "-").contains { $0.count >= 2 && $0 == Substring($0) && $0 == $0})}
}
var body: some View {
ScrollView {
VStack(alignment:.leading, spacing: 16) {
HStack {
VStack(alignment:.leading, spacing: 4) {
Text(point).font(.title2.bold())
let m = store.mastery(point: point)
Text("\(subject.name) · 题库 \(m.total) 题"
+ (m.attempts > 0 ? " · 掌握度 \(Int(Double(m.correct) / Double(m.attempts) * 100))%（\(m.correct)/\(m.attempts)）": " · 未练习"))
.font(.subheadline).foregroundStyle(.secondary)
}
Spacer()
GlassButton(action: { toggleFavorite()}) {
Label(favorites.contains(subject.rawValue + "|" + point) ? "已收藏": "收藏",
systemImage: favorites.contains(subject.rawValue + "|" + point) ? "star.fill": "star")
}
}
.padding(16)
.glassSurface(cornerRadius: 18)
if let d = detail {
sectionCard("核心概念", d.concept)
sectionCard("解题方法 / 答题模板", d.method)
sectionCard("易错易混点", d.pitfalls)
if !d.formulas.isEmpty {
VStack(alignment:.leading, spacing: 8) {
Text("相关公式").font(.headline)
ForEach(d.formulas, id: \.self) { f in RichText(text: f, size: 17)}
}
.padding(16)
.frame(maxWidth:.infinity, alignment:.leading)
.glassSurface(cornerRadius: 18)
}
} else {
sectionCard("核心概念", "该知识点讲解正在补写中（残留）。先用下面真题例题与「练这个知识点」练习，或点人工智能讲解。")
}
HStack(spacing: 10) {
GlassButton(prominent: true, action: {
let qs = store.questions.filter { $0.subject == subject.rawValue && $0.knowledge.contains(point)}
quiz = QuizConfig(title: point, questionIDs: qs.shuffled().map { $0.id})
}) { Label("练这个知识点", systemImage: "pencil.and.list.clipboard")}
GlassButton(action: { Task { await explain()}}) {
if aiLoading { ProgressView()}
else { Label("人工智能讲解", systemImage: "sparkles")}
}
.disabled(aiLoading)
}
if let aiError { Text(aiError).font(.footnote).foregroundStyle(.red)}
if let aiText {
VStack(alignment:.leading, spacing: 8) {
ReasoningDisclosureView(reasoning: aiReasoning)
sectionCard("人工智能讲解（仅供参考）", aiText)
}
}
if !examples.isEmpty {
VStack(alignment:.leading, spacing: 10) {
Text("典型例题（优先真题）").font(.headline)
ForEach(examples) { q in
Button {
quiz = QuizConfig(title: point, questionIDs: [q.id])
} label: {
VStack(alignment:.leading, spacing: 4) {
Text(q.metaLine).font(.caption).foregroundStyle(.secondary)
RichText(text: q.stem, size: 15)
}
.frame(maxWidth:.infinity, alignment:.leading)
}
.buttonStyle(.plain)
.padding(12)
.glassSurface(cornerRadius: 14, interactive: true)
}
}
}
}
.padding()
.frame(maxWidth: 820)
.frame(maxWidth:.infinity)
}
.appGlassBackground()
.navigationTitle("知识点详情")
.navigationBarTitleDisplayMode(.inline)
.fullScreenCover(item: $quiz) { cfg in QuizSessionView(config: cfg)}
}
@ViewBuilder
private func sectionCard(_ title: String, _ text: String) -> some View {
VStack(alignment:.leading, spacing: 8) {
Text(title).font(.headline)
RichText(text: text, size: 16)
}
.padding(16)
.frame(maxWidth:.infinity, alignment:.leading)
.glassSurface(cornerRadius: 18)
}
private func toggleFavorite() {
let key = subject.rawValue + "|" + point
if favorites.contains(key) { favorites.remove(key)} else { favorites.insert(key)}
UserDefaults.standard.set(Array(favorites), forKey: "knowledgeFavorites")
}
private func explain() async {
aiLoading = true; aiError = nil
do {
let r = try await GeminiClient.generateResult(prompt: """
你是高考\(subject.name)老师，讲解知识点「\(point)」：核心概念、解题方法/答题模板、易错易混点、一个小例子。用中文，公式用 $...$ 包裹，不要 Markdown 表格。结尾注明人工智能讲解仅供参考。
""", feature: .explain)
aiText = r.content; aiReasoning = r.reasoning
} catch {
aiError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
}
aiLoading = false
}
}

// MARK: 知识点手册 PDF（与组卷同管线：A4 原生生成、预览/分享/打印）
struct KnowledgeExportView: View {
@EnvironmentObject var store: Store
let subject: Subject
@Environment(\.dismiss) private var dismiss
@State private var pdfData: Data? = nil
@State private var fileURL: URL? = nil
var body: some View {
NavigationStack {
VStack(spacing: 0) {
Form {
Section {
Text("\(subject.name)知识点手册：\(store.knowledgePoints(subject: subject.rawValue).count) 个知识点，含概念/方法/易错点/公式。")
.font(.footnote).foregroundStyle(.secondary)
if let pdfData, let fileURL {
ShareLink(item: fileURL) {
Label("分享 / 存文件（\(fileURL.lastPathComponent)）", systemImage: "square.and.arrow.up")
}
Button { PrintHelper.printPDF(data: pdfData, jobName: "\(subject.name)知识点手册")} label: {
Label("打印", systemImage: "printer")
}
}
}
}
.frame(maxHeight: 220)
if let pdfData {
PDFPreviewView(data: pdfData)
} else {
ContentUnavailableViewCompat(title: "生成中", message: "正在生成知识点手册 PDF…")
}
}
.navigationTitle("知识点手册 PDF")
.navigationBarTitleDisplayMode(.inline)
.toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss()}}}
.onAppear { generate()}
}
}
private func generate() {
let groups = store.knowledgeGroups.filter { $0.subject == subject.rawValue}
var lines: [String] = []
for g in groups {
lines.append("")
for point in g.points {
lines.append("■ \(point)")
if let d = KnowledgeDetailLoader.detail(subject: subject.rawValue, point: point) {
lines.append("概念：\(d.concept)")
lines.append("方法：\(d.method)")
lines.append("易错：\(d.pitfalls)")
if !d.formulas.isEmpty { lines.append("公式：\(d.formulas.joined(separator: "；"))")}
} else {
lines.append("（讲解补写中）")
}
lines.append("")
}
}
let title = "\(subject.name)知识点手册"
let data = PaperPDF.makeTextPDF(title: title, lines: lines)
pdfData = data
let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(title).pdf")
try? data.write(to: url, options:.atomic)
fileURL = url
}
}
