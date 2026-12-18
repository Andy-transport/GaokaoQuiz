import SwiftUI
import UIKit
import PDFKit

// MARK: - 组卷模型
struct SavedPaper: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var questionIDs: [String]
    var orderMode: String = "added"   // added=加入顺序 | type=按题型分组
    var createdAt: Double = Date().timeIntervalSince1970
}

enum PaperScoring {
    static func score(_ q: Question) -> Int {
        if q.score > 0 { return q.score }
        switch q.type {
        case "single": return 5
        case "multiple": return 6
        case "fill": return 5
        case "subjective": return 12
        default: return 5
        }
    }
    static func minutes(_ q: Question) -> Int {
        switch q.type {
        case "single": return 2
        case "multiple": return 3
        case "fill": return 3
        case "subjective": return 12
        default: return 3
        }
    }
    /// 部分正确约得分：按选对比例折算（如参考 BCD 只选 1 个，6 分题约得 2/6）。
    /// 题库有真实分值用真实满分；没有按题型常规分值估，文案标「约/预估」。
    static func partialEarned(_ q: Question, selected: Set<Int>) -> Int {
        let full = score(q)
        let total = max(q.answerIndex.indices.count, 1)
        let hit = selected.intersection(q.answerIndex.indices).count
        return min(full - 1, max(1, Int((Double(full) * Double(hit) / Double(total)).rounded())))
    }
    static func partialScoreText(_ q: Question, selected: Set<Int>) -> String {
        let earned = partialEarned(q, selected: selected)
        return q.score > 0 ? "约得 \(earned)/\(score(q)) 分"
                           : "约得 \(earned)/\(score(q)) 分（预估）"
    }
    /// 客观题实际得分（含部分正确折算分）。
    static func earned(_ q: Question, result: JudgeResult?, selected: Set<Int>) -> Int {
        switch result {
        case .correct: return score(q)
        case .partial: return partialEarned(q, selected: selected)
        default: return 0
        }
    }
    static func totalScore(_ qs: [Question]) -> Int { qs.reduce(0) { $0 + score($1) } }
    static func totalMinutes(_ qs: [Question]) -> Int { qs.reduce(0) { $0 + minutes($1) } }
    static func sortedByType(_ qs: [Question]) -> [Question] {
        let order = ["single": 0, "multiple": 1, "fill": 2, "subjective": 3]
        return qs.enumerated().sorted {
            let a = order[$0.element.type] ?? 9, b = order[$1.element.type] ?? 9
            return a == b ? $0.offset < $1.offset : a < b
        }.map { $0.element }
    }
}

// MARK: - TeX 转可读文本（PDF 用：分式/根号/上下标/化学式转 Unicode 可读排版）
enum TeXPlain {
    static let supMap: [Character: Character] = [
        "0":"⁰","1":"¹","2":"²","3":"³","4":"⁴","5":"⁵","6":"⁶","7":"⁷","8":"⁸","9":"⁹",
        "+":"⁺","-":"⁻","=":"⁼","(":"⁽",")":"⁾","n":"ⁿ","i":"ⁱ","x":"ˣ","a":"ᵃ","b":"ᵇ",
        "c":"ᶜ","d":"ᵈ","e":"ᵉ","k":"ᵏ","m":"ᵐ","p":"ᵖ","t":"ᵗ","*":"*","′":"′"]
    static let subMap: [Character: Character] = [
        "0":"₀","1":"₁","2":"₂","3":"₃","4":"₄","5":"₅","6":"₆","7":"₇","8":"₈","9":"₉",
        "+":"₊","-":"₋","=":"₌","(":"₍",")":"₎","a":"ₐ","e":"ₑ","h":"ₕ","i":"ᵢ","j":"ⱼ",
        "k":"ₖ","l":"ₗ","m":"ₘ","n":"ₙ","o":"ₒ","p":"ₚ","r":"ᵣ","s":"ₛ","t":"ₜ","u":"ᵤ",
        "v":"ᵥ","x":"ₓ"]

    /// 把含 $...$ 的富文本转成纯可读文本；公式外文本原样保留。
    static func convert(_ text: String) -> String {
        var out = ""
        var rest = Substring(text)
        while let start = rest.firstIndex(of: "$") {
            out += rest[..<start]
            let after = rest.index(after: start)
            if let end = rest[after...].firstIndex(of: "$") {
                out += convertFormula(String(rest[after..<end]))
                rest = rest[rest.index(after: end)...]
            } else {
                out += rest[start...]
                rest = ""
            }
        }
        out += rest
        return out
    }

    static func convertFormula(_ s: String) -> String {
        var p = PlainParser(s)
        return p.parseAll()
    }

    fileprivate struct PlainParser {
        var chars: [Character]
        var pos = 0
        init(_ s: String) { chars = Array(s) }
        var peek: Character? { pos < chars.count ? chars[pos] : nil }
        mutating func advance() -> Character? {
            guard pos < chars.count else { return nil }
            defer { pos += 1 }
            return chars[pos]
        }
        mutating func parseAll() -> String { parseRow(stopAtBrace: false) }

        mutating func parseRow(stopAtBrace: Bool) -> String {
            var out = ""
            while let ch = peek {
                if ch == "}" {
                    if stopAtBrace { break }
                    _ = advance(); continue
                }
                if ch == "^" || ch == "_" {
                    let isSup = ch == "^"
                    _ = advance()
                    let script = parseGroupOrSingle()
                    out += scripted(script, sup: isSup)
                    continue
                }
                out += parseAtom()
            }
            return out
        }

        func scripted(_ s: String, sup: Bool) -> String {
            let map = sup ? TeXPlain.supMap : TeXPlain.subMap
            var converted = ""
            for ch in s {
                if let m = map[ch] { converted.append(m) }
                else if ch == " " { continue }
                else { return (sup ? "^(" : "_(") + s + ")" }
            }
            return converted.isEmpty ? "" : converted
        }

        mutating func parseGroupOrSingle() -> String {
            while peek == " " { _ = advance() }
            if peek == "{" {
                _ = advance()
                let inner = parseRow(stopAtBrace: true)
                if peek == "}" { _ = advance() }
                return inner
            }
            if peek == nil { return "" }
            return parseAtom()
        }

        mutating func parseAtom() -> String {
            guard let ch = peek else { return "" }
            if ch == "{" {
                _ = advance()
                let inner = parseRow(stopAtBrace: true)
                if peek == "}" { _ = advance() }
                return inner
            }
            if ch == "\\" {
                _ = advance()
                return parseCommand()
            }
            _ = advance()
            return ch == "-" ? "−" : String(ch)
        }

        mutating func parseCommand() -> String {
            if let ch = peek, !ch.isLetter {
                _ = advance()
                switch ch {
                case ",", ";", ":", " ": return " "
                default: return String(ch)
                }
            }
            var name = ""
            while let ch = peek, ch.isLetter { name.append(ch); _ = advance() }
            switch name {
            case "frac", "dfrac", "tfrac":
                let num = parseGroupOrSingle()
                let den = parseGroupOrSingle()
                return "(\(num))/(\(den))"
            case "sqrt":
                var index = ""
                while peek == " " { _ = advance() }
                if peek == "[" {
                    _ = advance()
                    var raw = ""
                    while let ch = peek, ch != "]" { raw.append(ch); _ = advance() }
                    if peek == "]" { _ = advance() }
                    index = scripted(raw, sup: true)
                }
                return "\(index)√(\(parseGroupOrSingle()))"
            case "vec":
                return parseGroupOrSingle() + "\u{20D7}"
            case "sum": return "∑"
            case "int": return "∫"
            case "prod": return "∏"
            case "lim": return "lim"
            case "sin", "cos", "tan", "ln", "log", "lg", "exp", "max", "min",
                 "arcsin", "arccos", "arctan":
                return name
            case "left", "right", "displaystyle", "textstyle", "limits":
                return ""
            case "xrightarrow", "xleftarrow":
                while peek == " " { _ = advance() }
                if peek == "[" { while let ch = advance(), ch != "]" {} }
                let label = parseGroupOrSingle()
                return (name == "xrightarrow" ? "—" : "⟵") + (label.isEmpty ? "" : "(\(label))") + (name == "xrightarrow" ? "→" : "—")
            case "overline", "bar":
                return parseGroupOrSingle() + "\u{0305}"
            case "underline":
                return parseGroupOrSingle() + "\u{0332}"
            case "hat":
                return parseGroupOrSingle() + "\u{0302}"
            case "text", "mathrm", "mathbf", "mathit", "operatorname":
                while peek == " " { _ = advance() }
                if peek == "{" {
                    _ = advance()
                    var s = ""
                    var depth = 1
                    while let ch = advance() {
                        if ch == "{" { depth += 1 }
                        if ch == "}" { depth -= 1; if depth == 0 { break } }
                        s.append(ch)
                    }
                    return s
                }
                return ""
            default:
                if let sym = TeXParser.symbols[name], !sym.isEmpty { return sym }
                return name
            }
        }
    }
}

// MARK: - PDF 导出（A4 原生生成）
enum PDFContentMode: String, CaseIterable, Identifiable {
case questionsOnly = "仅试题"
case withAnswers = "试题+答案解析"
case answersSeparate = "答案单独成页"
var id: String { rawValue}
}

enum PaperPDF {
static let pageSize = CGSize(width: 595.2, height: 841.8) // A4
static let margin: CGFloat = 48

static func makePDF(title: String, questions: [Question], mode: PDFContentMode, reportText: String? = nil) -> Data {
// 两遍渲染：第一遍数页数，第二遍写「第 X / N 页」
var totalPages = 1
_ = render(title: title, questions: questions, mode: mode, totalPages: nil) { totalPages = $0}
return render(title: title, questions: questions, mode: mode, totalPages: totalPages) { _ in}
}

private static func render(title: String, questions: [Question], mode: PDFContentMode,
totalPages: Int?, onPageCount: (Int) -> Void) -> Data {
let format = UIGraphicsPDFRendererFormat()
format.documentInfo = [kCGPDFContextTitle as String: title,
kCGPDFContextCreator as String: "高考刷题"]
let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin:.zero, size: pageSize),
format: format)
var page = 0
let data = renderer.pdfData { ctx in
var y: CGFloat = margin
func newPage() {
ctx.beginPage()
page += 1
y = margin
// 页脚
let footer = totalPages.map { "第 \(page) / \($0) 页"} ?? "第 \(page) 页"
drawText(footer, x: margin, y: pageSize.height - 36,
width: pageSize.width - margin * 2,
font:.systemFont(ofSize: 9), color:.gray, align:.center)
}
func ensure(_ height: CGFloat) {
if y + height > pageSize.height - margin - 12 { newPage()}
}
func block(_ text: String, font: UIFont, color: UIColor = .black,
align: NSTextAlignment = .left, spacingAfter: CGFloat = 6,
x: CGFloat = margin, width: CGFloat = pageSize.width - margin * 2) {
let plain = TeXPlain.convert(text)
let h = textHeight(plain, font: font, width: width, align: align)
// 整块放不下且小于一页时换页，避免题号与题干分离；超长块直接跨页画
if h < pageSize.height - margin * 2 - 40 { ensure(h)}
var remaining = plain
while true {
let avail = pageSize.height - margin - 12 - y
let hh = textHeight(remaining, font: font, width: width, align: align)
if hh <= avail {
drawText(remaining, x: x, y: y, width: width, font: font, color: color, align: align)
y += hh + spacingAfter
break
}
// 按行切分跨页（长材料不断题号：材料块自身跨页，题号在材料之后另起）
let (head, tail) = splitToFit(remaining, font: font, width: width, maxHeight: avail)
if head.isEmpty { newPage(); continue}
drawText(head, x: x, y: y, width: width, font: font, color: color, align: align)
remaining = tail
if remaining.isEmpty { y += spacingAfter; break}
newPage()
}
}

newPage()
// 卷头
block(title, font:.boldSystemFont(ofSize: 20), align:.center, spacingAfter: 8)
let meta = "共 \(questions.count) 题 · 预估总分 \(PaperScoring.totalScore(questions)) 分 · 预估时长 \(PaperScoring.totalMinutes(questions)) 分钟"
block(meta, font:.systemFont(ofSize: 11), color:.darkGray, align:.center, spacingAfter: 10)
block("姓名：____________ 班级：____________ 得分：____________",
font:.systemFont(ofSize: 12), spacingAfter: 14)

var lastMaterial = ""
var currentType = ""
for (i, q) in questions.enumerated() {
if q.type != currentType {
currentType = q.type
ensure(30)
y += 6
block(typeSectionTitle(q.type), font:.boldSystemFont(ofSize: 14), spacingAfter: 8)
lastMaterial = ""
}
if !q.material.isEmpty && q.material != lastMaterial {
block("\n" + q.material, font:.systemFont(ofSize: 11.5), spacingAfter: 8)
lastMaterial = q.material
}
let score = PaperScoring.score(q)
block("\(i + 1). （\(score)分）" + q.stem,
font:.systemFont(ofSize: 12.5), spacingAfter: 4)
if !q.figureNote.isEmpty {
block("（图示说明：\(q.figureNote)）", font:.italicSystemFont(ofSize: 10.5),
color:.darkGray, spacingAfter: 4)
}
for (j, opt) in q.options.enumerated() {
block("\(GeminiClient.letter(j)). \(opt)", font:.systemFont(ofSize: 12),
spacingAfter: 3, x: margin + 18, width: pageSize.width - margin * 2 - 18)
}
if q.type == "subjective" {
// 答题空行
for _ in 0..<6 {
ensure(26)
y += 24
let path = UIBezierPath()
path.move(to: CGPoint(x: margin, y: y))
path.addLine(to: CGPoint(x: pageSize.width - margin, y: y))
UIColor.lightGray.setStroke()
path.lineWidth = 0.6
path.stroke()
}
y += 10
} else {
y += 8
}
if mode == .withAnswers {
block("\(q.answerText)", font:.systemFont(ofSize: 11.5),
color: UIColor(red: 0.1, green: 0.45, blue: 0.15, alpha: 1), spacingAfter: 3)
if !q.explanation.isEmpty {
block("\(q.explanation)", font:.systemFont(ofSize: 11.5),
color:.darkGray, spacingAfter: 10)
}
}
}

if mode == .answersSeparate {
newPage()
block(title + " · 参考答案与解析", font:.boldSystemFont(ofSize: 17),
align:.center, spacingAfter: 14)
for (i, q) in questions.enumerated() {
block("\(i + 1). \(q.answerText)", font:.systemFont(ofSize: 12), spacingAfter: 3)
if !q.explanation.isEmpty {
block("\(q.explanation)", font:.systemFont(ofSize: 11.5),
color:.darkGray, spacingAfter: 8)
}
}
}
}
onPageCount(page)
return data
}

static func typeSectionTitle(_ type: String) -> String {
switch type {
case "single": return "一、单项选择题"
case "multiple": return "二、多项选择题"
case "fill": return "三、填空题"
case "subjective": return "四、主观题"
default: return "题目"
}
}

private static func attributes(font: UIFont, color: UIColor, align: NSTextAlignment) -> [NSAttributedString.Key: Any] {
let style = NSMutableParagraphStyle()
style.alignment = align
style.lineSpacing = 4
style.lineBreakMode = .byWordWrapping
return [.font: font,.foregroundColor: color,.paragraphStyle: style]
}
private static func textHeight(_ text: String, font: UIFont, width: CGFloat,
align: NSTextAlignment = .left) -> CGFloat {
let rect = (text as NSString).boundingRect(
with: CGSize(width: width, height:.greatestFiniteMagnitude),
options: [.usesLineFragmentOrigin,.usesFontLeading],
attributes: attributes(font: font, color:.black, align: align), context: nil)
return ceil(rect.height)
}
private static func drawText(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat,
font: UIFont, color: UIColor, align: NSTextAlignment) {
let h = textHeight(text, font: font, width: width, align: align)
(text as NSString).draw(in: CGRect(x: x, y: y, width: width, height: h + 4),
withAttributes: attributes(font: font, color: color, align: align))
}
/// 把长文本按字符切成能放进 maxHeight 的 head 与剩余 tail（尽量在换行/句号处断）
private static func splitToFit(_ text: String, font: UIFont, width: CGFloat,
maxHeight: CGFloat) -> (String, String) {
if maxHeight < font.lineHeight * 1.5 { return ("", text)}
var lo = 0, hi = text.count
let chars = Array(text)
while lo < hi {
let mid = (lo + hi + 1) / 2
let h = textHeight(String(chars[..<mid]), font: font, width: width)
if h <= maxHeight { lo = mid} else { hi = mid - 1}
}
if lo == 0 { return ("", text)}
// 回退到最近的换行或句号，避免半句跨页（回退不超过 120 字）
var cut = lo
var back = 0
while cut > 1 && back < 120 {
let ch = chars[cut - 1]
if ch == "\n" || ch == "。" || ch == "；" { break}
cut -= 1; back += 1
}
if back >= 120 { cut = lo}
return (String(chars[..<cut]), String(chars[cut...]).trimmingCharacters(in:.whitespacesAndNewlines))
}
}

// MARK: - PDF 预览 / 分享 / 打印
struct PDFPreviewView: UIViewRepresentable {
let data: Data
func makeUIView(context: Context) -> PDFView {
let view = PDFView()
view.document = PDFDocument(data: data)
view.autoScales = true
view.displayMode = .singlePageContinuous
view.displayDirection = .vertical
return view
}
func updateUIView(_ view: PDFView, context: Context) {
if view.document == nil { view.document = PDFDocument(data: data)}
}
}

enum PrintHelper {
static func printPDF(data: Data, jobName: String) {
let controller = UIPrintInteractionController.shared
let info = UIPrintInfo(dictionary: nil)
info.outputType = .general
info.jobName = jobName
controller.printInfo = info
controller.printingItem = data
if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
let window = scene.windows.first(where: { $0.isKeyWindow}) ?? scene.windows.first {
controller.present(from: window.bounds, in: window, animated: true, completionHandler: nil)
} else {
controller.present(animated: true, completionHandler: nil)
}
}
}

struct ExportPDFView: View {
let title: String
let questions: [Question]
var reportText: String? = nil
@Environment(\.dismiss) private var dismiss
@State private var mode: PDFContentMode = .answersSeparate
@State private var pdfData: Data? = nil
@State private var fileURL: URL? = nil
@State private var includeReport = false

var body: some View {
NavigationStack {
VStack(spacing: 0) {
Form {
Section("导出内容") {
Picker("内容", selection: $mode) {
ForEach(PDFContentMode.allCases) { m in Text(m.rawValue).tag(m)}
}
.pickerStyle(.segmented)
.onChange(of: mode) { _ in pdfData = nil; fileURL = nil}
if reportText != nil {
Toggle("附带人工智能整卷批改报告", isOn: $includeReport)
.onChange(of: includeReport) { _ in pdfData = nil; fileURL = nil}
}
Text("A4 版式，含姓名/班级/得分栏与页码；主观题留答题空行。公式转为可读排版（分式、根号、上下标、化学式）。")
.font(.footnote).foregroundStyle(.secondary)
}
Section {
Button {
generate()
} label: { Label(pdfData == nil ? "生成 PDF 预览": "重新生成", systemImage: "doc.richtext")}
if let pdfData, let fileURL {
ShareLink(item: fileURL) {
Label("分享 / 存文件（\(fileURL.lastPathComponent)）", systemImage: "square.and.arrow.up")
}
Button {
PrintHelper.printPDF(data: pdfData, jobName: title)
} label: { Label("打印", systemImage: "printer")}
}
}
}
.frame(maxHeight: 300)
if let pdfData {
PDFPreviewView(data: pdfData)
.frame(maxWidth:.infinity, maxHeight:.infinity)
} else {
ContentUnavailableViewCompat(title: "尚未生成", message: "选好导出内容后点「生成 PDF 预览」，预览无误再分享或打印。")
}
}
.navigationTitle("导出 PDF")
.navigationBarTitleDisplayMode(.inline)
.toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss()}}}
.onAppear { if pdfData == nil { generate()}}
}
}

private func generate() {
let data = PaperPDF.makePDF(title: title, questions: questions, mode: mode, reportText: includeReport ? reportText : nil)
pdfData = data
let safe = title.replacingOccurrences(of: "/", with: "-")
.replacingOccurrences(of: ":", with: "-")
let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).pdf")
try? data.write(to: url, options:.atomic)
fileURL = url
}
}

// MARK: - 组卷首页（组卷篮 / 智能组卷 / 我的试卷 / 真题整卷）
struct ComposeHomeView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        List {
            Section("刷试卷（现成整卷）") {
                NavigationLink { PaperBrowseView() } label: {
                    Label("刷试卷（真题卷/模拟卷整套刷）", systemImage: "doc.text")
                }
                NavigationLink { FormulaPracticeHomeView() } label: {
                    Label("公式与基础（六科）", systemImage: "function")
                }
            }
            Section("自己组卷（自己挑题）") {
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
            Section("真题整卷（可整卷作答 / 导出 PDF 打印）") {
                ForEach(realPaperGroups, id: \.key) { group in
                    NavigationLink {
                        PaperDetailView(title: group.title, questionIDs: group.ids,
                                        savedPaperID: nil)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.title).font(.subheadline)
                            Text("\(group.ids.count) 题 · 预估 \(PaperScoring.totalScore(store.questions(ids: group.ids))) 分")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if realPaperGroups.isEmpty {
                    Text("暂无真题整卷。").foregroundStyle(.secondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("组卷")
    }
    var realPaperGroups: [(key: String, title: String, ids: [String])] {
        var map: [String: [Question]] = [:]
        for q in store.questions where q.kind == "real" {
            let key = "\(q.subject)|\(q.year ?? 0)|\(q.paper)"
            map[key, default: []].append(q)
        }
        return map.map { key, qs in
            let sorted = qs.sorted { (Int($0.number) ?? 999) < (Int($1.number) ?? 999) }
            let first = sorted[0]
            let title = "\(first.subjectName) \(first.year.map { "\($0)年" } ?? "")\(first.paper)"
            return (key: key, title: title, ids: sorted.map { $0.id })
        }
        .sorted { $0.title < $1.title }
    }
}

// MARK: 组卷篮
struct BasketView: View {
    @EnvironmentObject var store: Store
    @State private var name = ""
    @State private var orderMode = "added"
    @State private var savedMessage: String? = nil
    @State private var exam: QuizConfig? = nil
    @State private var showExport = false

    var questions: [Question] { store.questions(ids: store.basketIDs) }
    var body: some View {
        Group {
            if questions.isEmpty {
                ContentUnavailableViewCompat(title: "组卷篮是空的",
                    message: "在刷题页或题目列表里点「加入组卷」，或用智能组卷抽题，题目会进到这里。")
            } else {
                List {
                    Section {
                        Text("\(questions.count) 题 · 预估总分 \(PaperScoring.totalScore(questions)) 分 · 预估时长 \(PaperScoring.totalMinutes(questions)) 分钟")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Picker("题目顺序", selection: $orderMode) {
                            Text("保持加入顺序").tag("added")
                            Text("按题型分组").tag("type")
                        }
                        TextField("试卷名称（如：数学函数专项卷）", text: $name)
                        GlassButton(prominent: true, action: {
                            let title = name.trimmingCharacters(in: .whitespaces).isEmpty
                                ? "我的试卷 \(store.savedPapers.count + 1)" : name
                            _ = store.savePaper(name: title, ids: store.basketIDs, orderMode: orderMode)
                            savedMessage = "已保存到「我的试卷」：\(title)"
                        }) { Label("保存为试卷", systemImage: "square.and.arrow.down") }
                        if let savedMessage {
                            Text(savedMessage).font(.footnote).foregroundStyle(.green)
                        }
                        HStack {
                            GlassButton(action: {
                                let ids = orderMode == "type"
                                    ? PaperScoring.sortedByType(questions).map { $0.id } : store.basketIDs
                                exam = QuizConfig(title: name.isEmpty ? "组卷作答" : name, questionIDs: ids)
                            }) { Label("整卷作答", systemImage: "timer") }
                            GlassButton(action: { showExport = true }) {
                                Label("导出 PDF / 打印", systemImage: "printer")
                            }
                        }
                        Button(role: .destructive) { store.clearBasket() } label: {
                            Label("清空组卷篮", systemImage: "trash")
                        }
                    }
                    Section("篮内题目（上移/下移排序）") {
                        ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(i + 1).").font(.subheadline.bold())
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(q.metaLine).font(.caption).foregroundStyle(.secondary)
                                    RichText(text: q.stem, size: 14)
                                }
                                Spacer()
                                VStack(spacing: 4) {
                                    Button { store.moveBasket(id: q.id, up: true) } label: {
                                        Image(systemName: "chevron.up")
                                    }.disabled(i == 0)
                                    Button { store.moveBasket(id: q.id, up: false) } label: {
                                        Image(systemName: "chevron.down")
                                    }.disabled(i == questions.count - 1)
                                }
                                .buttonStyle(.borderless)
                            }
                            .swipeActions {
                                Button(role: .destructive) { store.removeFromBasket(id: q.id) } label: {
                                    Label("移出", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("组卷篮")
        .fullScreenCover(item: $exam) { cfg in ExamView(config: cfg) }
        .sheet(isPresented: $showExport) {
            ExportPDFView(title: name.isEmpty ? "组卷试卷" : name,
                          questions: orderMode == "type" ? PaperScoring.sortedByType(questions) : questions)
        }
    }
}

// MARK: 智能组卷
struct SmartComposeView: View {
    @EnvironmentObject var store: Store
    @State private var subject = "all"
    @State private var kind = "all"
    @State private var type = "all"
    @State private var year = 0
    @State private var paper = "all"
    @State private var point = "all"
    @State private var difficulty = 0   // 0全部 1=1-2星 2=3星 3=4-5星
    @State private var count = 20
    @State private var orderMode = "type"
    @State private var resultMessage: String? = nil

    var paperOptions: [String] {
        var names = Set<String>()
        for q in store.questions where (subject == "all" || q.subject == subject)
            && (year == 0 || q.year == year) && !q.paper.isEmpty { names.insert(q.paper) }
        return names.sorted()
    }
    var filtered: [Question] {
        store.questions.filter { q in
            (subject == "all" || q.subject == subject)
            && (kind == "all" || q.kind == kind)
            && (type == "all" || q.type == type)
            && (year == 0 || q.year == year)
            && (paper == "all" || q.paper == paper)
            && (point == "all" || q.knowledge.contains(point))
            && (difficulty == 0
                || (difficulty == 1 && q.difficulty <= 2)
                || (difficulty == 2 && q.difficulty == 3)
                || (difficulty == 3 && q.difficulty >= 4))
        }
    }
    var body: some View {
        Form {
            Section("抽题条件") {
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
                    ForEach([2026, 2025, 2024], id: \.self) { y in Text("\(y) 年").tag(y) }
                }
                .onChange(of: year) { _ in paper = "all" }
                Picker("试卷", selection: $paper) {
                    Text("全部试卷").tag("all")
                    ForEach(paperOptions, id: \.self) { p in Text(p).tag(p) }
                }
                Picker("题型", selection: $type) {
                    Text("全部题型").tag("all")
                    Text("单选").tag("single"); Text("多选").tag("multiple")
                    Text("填空").tag("fill"); Text("主观题").tag("subjective")
                }
                if subject != "all" {
                    Picker("知识点", selection: $point) {
                        Text("全部知识点").tag("all")
                        ForEach(store.knowledgePoints(subject: subject), id: \.self) { p in Text(p).tag(p) }
                    }
                }
                Picker("难度", selection: $difficulty) {
                    Text("全部难度").tag(0); Text("基础（1-2星）").tag(1)
                    Text("中等（3星）").tag(2); Text("较难（4-5星）").tag(3)
                }
                Stepper("题量：\(count) 题", value: $count, in: 1...100)
                Picker("题目顺序", selection: $orderMode) {
                    Text("按题型分组").tag("type")
                    Text("抽取顺序").tag("added")
                }
            }
            Section {
                Text("符合条件共 \(filtered.count) 题").foregroundStyle(.secondary)
                GlassButton(prominent: true, action: { compose(saveDirectly: false) }) {
                    Label("抽题加入组卷篮", systemImage: "tray.and.arrow.down")
                }
                GlassButton(action: { compose(saveDirectly: true) }) {
                    Label("抽题并直接保存为试卷", systemImage: "doc.badge.plus")
                }
                if let resultMessage {
                    Text(resultMessage).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("智能组卷")
    }
    private func compose(saveDirectly: Bool) {
        let picked = Array(filtered.shuffled().prefix(count))
        if picked.isEmpty {
            resultMessage = "符合条件的题目为 0，未抽到题。换个条件试试。"
            return
        }
        let short = picked.count < count
            ? "条件内只有 \(filtered.count) 题，实际抽到 \(picked.count) 题（未拿其他科目/条件凑数）。"
            : "已抽到 \(picked.count) 题。"
        if saveDirectly {
            let subjectName = subject == "all" ? "综合" : (Subject(rawValue: subject)?.name ?? subject)
            let title = "\(subjectName)智能组卷 \(store.savedPapers.count + 1)"
            _ = store.savePaper(name: title, ids: picked.map { $0.id }, orderMode: orderMode)
            resultMessage = short + "已保存为「\(title)」，到「我的试卷」打开。"
        } else {
            store.addToBasket(ids: picked.map { $0.id })
            resultMessage = short + "已加入组卷篮（篮内共 \(store.basketIDs.count) 题）。"
        }
    }
}

// MARK: 我的试卷
struct MyPapersView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Group {
            if store.savedPapers.isEmpty {
                ContentUnavailableViewCompat(title: "还没有保存的试卷",
                    message: "在组卷篮里选好题点「保存为试卷」，或用智能组卷直接生成。")
            } else {
                List {
                    ForEach(store.savedPapers) { paper in
                        NavigationLink {
                            PaperDetailView(title: paper.name, questionIDs: paper.questionIDs,
                                            savedPaperID: paper.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(paper.name).font(.headline)
                                Text("\(paper.questionIDs.count) 题 · \(paper.orderMode == "type" ? "按题型分组" : "加入顺序")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) { store.deletePaper(id: paper.id) } label: {
                                Label("删除试卷", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("我的试卷")
    }
}

// MARK: 试卷详情（编辑/作答/导出）
struct PaperDetailView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    var title: String
    var questionIDs: [String]
    var savedPaperID: String?
    @State private var ids: [String] = []
    @State private var name: String = ""
    @State private var orderMode: String = "added"
    @State private var exam: QuizConfig? = nil
    @State private var showExport = false
    @State private var loaded = false

    var questions: [Question] { store.questions(ids: ids) }
    var body: some View {
        List {
            Section {
                if savedPaperID != nil {
                    TextField("试卷名称", text: $name)
                    Picker("题目顺序", selection: $orderMode) {
                        Text("保持当前顺序").tag("added")
                        Text("按题型分组").tag("type")
                    }
                    .onChange(of: orderMode) { mode in
                        if mode == "type" {
                            ids = PaperScoring.sortedByType(questions).map { $0.id }
                        }
                        persist()
                    }
                }
                Text("\(questions.count) 题 · 预估总分 \(PaperScoring.totalScore(questions)) 分 · 预估时长 \(PaperScoring.totalMinutes(questions)) 分钟")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    GlassButton(prominent: true, action: {
                        exam = QuizConfig(title: name.isEmpty ? title : name, questionIDs: ids)
                    }) { Label("整卷作答", systemImage: "timer") }
                    GlassButton(action: { showExport = true }) {
                        Label("导出 PDF / 打印", systemImage: "printer")
                    }
                }
                .disabled(questions.isEmpty)
                GlassButton(action: { store.addToBasket(ids: ids) }) {
                    Label("全部加入组卷篮", systemImage: "tray.and.arrow.down")
                }
                if savedPaperID != nil {
                    Button(role: .destructive) {
                        if let id = savedPaperID { store.deletePaper(id: id) }
                        dismiss()
                    } label: { Label("删除这套试卷", systemImage: "trash") }
                }
            }
            Section("题目") {
                ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(i + 1).").font(.subheadline.bold())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(q.metaLine).font(.caption).foregroundStyle(.secondary)
                            RichText(text: q.stem, size: 14)
                        }
                        Spacer()
                        if savedPaperID != nil {
                            VStack(spacing: 4) {
                                Button { move(i, up: true) } label: { Image(systemName: "chevron.up") }
                                    .disabled(i == 0)
                                Button { move(i, up: false) } label: { Image(systemName: "chevron.down") }
                                    .disabled(i == questions.count - 1)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .swipeActions {
                        if savedPaperID != nil {
                            Button(role: .destructive) {
                                ids.removeAll { $0 == q.id }; persist()
                            } label: { Label("移出试卷", systemImage: "trash") }
                        }
                        Button { store.toggleBasket(id: q.id) } label: {
                            Label(store.inBasket(q.id) ? "移出组卷篮" : "加入组卷", systemImage: "tray")
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle(name.isEmpty ? title : name)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let id = savedPaperID, let paper = store.savedPapers.first(where: { $0.id == id }) {
                ids = paper.questionIDs; name = paper.name; orderMode = paper.orderMode
            } else {
                ids = questionIDs; name = title
            }
        }
        .onChange(of: name) { _ in persist() }
        .fullScreenCover(item: $exam) { cfg in ExamView(config: cfg) }
        .sheet(isPresented: $showExport) {
            ExportPDFView(title: name.isEmpty ? title : name, questions: questions)
        }
    }
    private func move(_ i: Int, up: Bool) {
        let j = up ? i - 1 : i + 1
        guard j >= 0 && j < ids.count else { return }
        ids.swapAt(i, j)
        persist()
    }
    private func persist() {
        guard let id = savedPaperID,
              var paper = store.savedPapers.first(where: { $0.id == id }) else { return }
        paper.name = name.isEmpty ? paper.name : name
        paper.questionIDs = ids
        paper.orderMode = orderMode
        store.updatePaper(paper)
    }
}

// MARK: - 整卷作答（计时 / 交卷判分 / 错题进错题本 / 人工智能整卷批改报告）
struct ExamView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let config: QuizConfig
    @State private var selected: [String: Set<Int>] = [:]
    @State private var texts: [String: String] = [:]
    @State private var submitted = false
    @State private var elapsed = 0
    @State private var report: String? = nil
    @State private var reportReasoning: String = ""
    @State private var reportLoading = false
    @State private var reportError: String? = nil
    @State private var showExport = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var questions: [Question] { store.questions(ids: config.questionIDs) }
    func judge(_ q: Question) -> JudgeResult? {
        switch q.type {
        case "single", "multiple":
            return q.judge(selected: selected[q.id] ?? [])
        case "fill":
            return normalize(texts[q.id] ?? "") == normalize(q.answerText) ? .correct : .wrong
        default:
            return nil
        }
    }
    var objectiveScore: Int {
        questions.reduce(0) { $0 + PaperScoring.earned($1, result: judge($1), selected: selected[$1.id] ?? []) }
    }
    var partialCount: Int { questions.filter { judge($0) == .partial }.count }
    var objectiveTotal: Int {
        questions.filter { $0.type != "subjective" }.reduce(0) { $0 + PaperScoring.score($1) }
    }
    var timeText: String { String(format: "%02d:%02d", elapsed / 60, elapsed % 60) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Label("用时 \(timeText)", systemImage: "timer").font(.headline)
                        Spacer()
                        Text("\(questions.count) 题 · 预估总分 \(PaperScoring.totalScore(questions)) 分")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .glassSurface(cornerRadius: 16)
                    if submitted {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("已交卷").font(.title3.bold())
                            Text("客观题得分 \(objectiveScore) / \(objectiveTotal) 分（含部分正确 \(partialCount) 题折算分）；主观题对照参考要点自评，或生成人工智能整卷批改报告。答错的客观题已进错题本，部分正确不进。")
                                .font(.subheadline).foregroundStyle(.secondary)
                            HStack {
                                GlassButton(prominent: true, action: { Task { await makeReport() } }) {
                                    if reportLoading {
                                        HStack { ProgressView(); Text("生成报告中…") }
                                    } else {
                                        Label("人工智能整卷批改报告", systemImage: "doc.text.magnifyingglass")
                                    }
                                }
                                .disabled(reportLoading)
                                GlassButton(action: { showExport = true }) {
                                    Label("导出 PDF / 打印", systemImage: "printer")
                                }
                            }
                            if let reportError {
                                Text(reportError).font(.footnote).foregroundStyle(.red)
                            }
                            if let report {
                                Text("整卷批改报告（人工智能批改仅供参考，已存本地）").font(.headline)
                                ReasoningDisclosureView(reasoning: reportReasoning)
                                RichText(text: report, size: 15)
                            } else if let saved = store.paperReports[config.title] {
                                Text("上次整卷批改报告（本地回看）").font(.headline)
                                RichText(text: saved, size: 15)
                            }
                        }
                        .padding(14)
                        .glassSurface(cornerRadius: 16)
                    }
                    ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                        examQuestion(i: i, q: q)
                    }
                    if !submitted {
                        GlassButton(prominent: true, action: { submit() }) {
                            Text("交卷判分").font(.headline).frame(maxWidth: .infinity)
                        }
                    } else {
                        GlassButton(prominent: true, action: { dismiss() }) {
                            Text("完成").font(.headline).frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding()
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .appGlassBackground()
            .navigationTitle(config.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("退出") { dismiss() }
                }
            }
            .onReceive(timer) { _ in if !submitted { elapsed += 1 } }
            .sheet(isPresented: $showExport) {
                ExportPDFView(title: config.title, questions: questions,
                              reportText: report ?? store.paperReports[config.title])
            }
        }
    }

    @ViewBuilder
    private func examQuestion(i: Int, q: Question) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(i + 1). \(q.metaLine)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if submitted, let result = judge(q) {
                    switch result {
                    case .correct:
                        Label("答对", systemImage: "checkmark.circle.fill")
                            .font(.caption.bold()).foregroundStyle(.green)
                    case .partial:
                        Label("部分正确 · \(PaperScoring.partialScoreText(q, selected: selected[q.id] ?? []))",
                              systemImage: "checkmark.circle.fill")
                            .font(.caption.bold()).foregroundStyle(.yellow)
                    case .wrong:
                        Label("答错", systemImage: "xmark.circle.fill")
                            .font(.caption.bold()).foregroundStyle(.red)
                    }
                }
            }
            if !q.material.isEmpty {
                RichText(text: q.material, size: 15)
                    .padding(10)
                    .glassSurface(cornerRadius: 12)
            }
            RichText(text: q.stem, size: 17)
            QuestionFigureView(question: q)
            if q.type == "single" || q.type == "multiple" {
                ForEach(Array(q.options.enumerated()), id: \.offset) { j, opt in
                    let isSel = (selected[q.id] ?? []).contains(j)
                    let isAnswer = q.answerIndex.indices.contains(j)
                    Button {
                        guard !submitted else { return }
                        var set = selected[q.id] ?? []
                        if q.type == "single" { set = [j] }
                        else if set.contains(j) { set.remove(j) } else { set.insert(j) }
                        selected[q.id] = set
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Text(GeminiClient.letter(j)).font(.headline)
                            RichText(text: opt, size: 16)
                            Spacer()
                            if submitted && isAnswer && isSel {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(judge(q) == .partial ? .yellow : .green)
                            } else if submitted && isAnswer {
                                Image(systemName: judge(q) == .partial ? "minus.circle.fill" : "checkmark.circle.fill")
                                    .foregroundStyle(judge(q) == .partial ? .orange : .green)
                            } else if submitted && isSel {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .optionGlassSurface(cornerRadius: 14,
                                  tint: submitted && isAnswer
                                      ? (judge(q) == .partial ? (isSel ? .yellow : .orange) : .green)
                                      : (submitted && isSel ? .red : (isSel ? .blue : nil)),
                                  interactive: !submitted)
                }
            } else if q.type == "fill" {
                TextField("输入答案", text: Binding(
                    get: { texts[q.id] ?? "" },
                    set: { texts[q.id] = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .disabled(submitted)
            } else {
                TextEditor(text: Binding(
                    get: { texts[q.id] ?? "" },
                    set: { texts[q.id] = $0 }))
                    .frame(minHeight: 110)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                    .disabled(submitted)
            }
            if submitted {
                VStack(alignment: .leading, spacing: 6) {
                    Text("参考答案").font(.subheadline.bold())
                    RichText(text: q.answerText, size: 15)
                    if !q.explanation.isEmpty {
                        Text("解析").font(.subheadline.bold())
                        RichText(text: q.explanation, size: 15)
                    }
                    if let saved = store.gradingRecords[q.id] {
                        Text("人工智能批改（本地回看）").font(.subheadline.bold())
                        RichText(text: saved.text, size: 14)
                    }
                }
                .padding(12)
                .glassSurface(cornerRadius: 14)
            }
        }
        .padding(14)
        .glassSurface(cornerRadius: 18)
    }

    private func submit() {
        submitted = true
        for q in questions {
            if let result = judge(q) {
                store.recordAnswer(id: q.id, result: result)
            }
        }
    }
    private func makeReport() async {
        reportLoading = true; reportError = nil
        let items: [(question: Question, studentAnswer: String, correct: Bool?)] = questions.map { q in
            let answer: String
            if q.type == "single" || q.type == "multiple" {
                answer = (selected[q.id] ?? []).sorted().map { GeminiClient.letter($0) }.joined()
            } else {
                answer = texts[q.id] ?? ""
            }
            return (question: q, studentAnswer: answer, correct: judge(q).map { $0 != .wrong })
        }
        do {
            let r = try await GeminiClient.wholePaperReport(title: config.title, items: items)
            report = r.content
            reportReasoning = r.reasoning
            store.savePaperReport(title: config.title, report: r.content)
        } catch {
            reportError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        reportLoading = false
    }
    private func normalize(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "。", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 刷试卷（现成整卷，与组卷区分）
struct PaperBrowseView: View {
    @EnvironmentObject var store: Store
    @State private var subject = "all"
    @State private var year = 0
    @State private var query = ""

    var filtered: [PaperAudit] {
        store.papers.filter { p in
            (subject == "all" || p.subject == subject)
            && (year == 0 || p.year == year)
            && (query.isEmpty || p.paper.contains(query)
                || "\(p.year ?? 0)".contains(query)
                || (Subject(rawValue: p.subject)?.name.contains(query) ?? false))
        }
        .sorted {
            if ($0.year ?? 0) != ($1.year ?? 0) { return ($0.year ?? 0) > ($1.year ?? 0) }
            if $0.subject != $1.subject { return $0.subject < $1.subject }
            return $0.paper < $1.paper
        }
    }
    func questions(for p: PaperAudit) -> [Question] {
        store.questions.filter { $0.kind == "real" && $0.subject == p.subject
            && $0.year == p.year && $0.paper == p.paper }
            .sorted { (Int($0.number) ?? 999) < (Int($1.number) ?? 999) }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("科目", selection: $subject) {
                    Text("全部科目").tag("all")
                    ForEach(Subject.allCases) { s in Text(s.name).tag(s.rawValue) }
                }
                Picker("年份", selection: $year) {
                    Text("全部年份").tag(0)
                    ForEach([2026, 2025, 2024], id: \.self) { y in Text("\(y)").tag(y) }
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            List {
                Section("模拟卷（与真题卷分开）") {
                    ForEach(mockPaperGroups, id: \.key) { group in
                        NavigationLink {
                            PaperExamView(paperKey: group.key, title: group.title,
                                          questions: group.questions)
                        } label: {
                            row(title: group.title,
                                detail: "\(group.questions.count) 题 · 满分 \(PaperScoring.totalScore(group.questions)) 分 · 模拟题（非真题）",
                                status: group.title.contains("对标高考难度") ? "对标高考难度" : "可刷",
                                color: .blue, key: group.key)
                        }
                    }
                }
                Section("真题卷（\(filtered.count) 套 · 收录题数/总题数，未收全如实标注）") {
                    ForEach(filtered) { p in
                        let qs = questions(for: p)
                        let key = "\(p.subject)|\(p.year ?? 0)|\(p.paper)"
                        if qs.isEmpty {
                            row(title: "\(Subject(rawValue: p.subject)?.name ?? p.subject) \(p.year.map { "\($0)年" } ?? "")\(p.paper)",
                                detail: "0/\(p.totalQuestions > 0 ? "\(p.totalQuestions)" : "总题数待核") 题",
                                status: "未开始收录", color: .secondary, key: key)
                                .foregroundStyle(.secondary)
                        } else {
                            NavigationLink {
                                PaperExamView(paperKey: key,
                                              title: "\(Subject(rawValue: p.subject)?.name ?? p.subject) \(p.year.map { "\($0)年" } ?? "")\(p.paper)",
                                              questions: qs)
                            } label: {
                                row(title: "\(Subject(rawValue: p.subject)?.name ?? p.subject) \(p.year.map { "\($0)年" } ?? "")\(p.paper)",
                                    detail: "\(p.included)/\(p.totalQuestions > 0 ? "\(p.totalQuestions)" : "总题数待核") 题"
                                        + (p.totalQuestions > 0 && p.included >= p.totalQuestions ? " · 整卷收全"
                                           : p.totalQuestions > 0 ? " · 缺 \(p.totalQuestions - p.included) 题" : " · 收录不全"),
                                    status: p.totalQuestions > 0 && p.included >= p.totalQuestions ? "整卷" : "缺题",
                                    color: p.totalQuestions > 0 && p.included >= p.totalQuestions ? .green : .orange,
                                    key: key)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appGlassBackground()
        .navigationTitle("刷试卷")
        .searchable(text: $query, prompt: "搜索省份 / 年份 / 科目")
    }
    var mockPaperGroups: [(key: String, title: String, questions: [Question])] {
        var map: [String: [Question]] = [:]
        for q in store.questions where q.kind == "mock" && !q.paper.isEmpty {
            map[q.subject + "|" + q.paper, default: []].append(q)
        }
        // 人工智能生成题不混入模拟卷列表
        return map.filter { !$0.key.contains("人工智能生成") }
            .map { key, qs in
                (key: "mock|" + key,
                 title: qs[0].paper,
                 questions: qs.sorted { (Int($0.number) ?? 999) < (Int($1.number) ?? 999) })
            }
            .sorted { $0.title < $1.title }
    }
    @ViewBuilder
    private func row(title: String, detail: String, status: String, color: Color, key: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(status).font(.caption.bold()).foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .glassCapsule(tint: color == .secondary ? nil : color)
            }
            Text(detail).font(.caption).foregroundStyle(.secondary)
            if let prog = store.paperProgress[key] {
                if prog.finished, let latest = prog.latestScore {
                    Text("已完成 \(prog.attempts) 次 · 最近 \(latest) 分 · 最高 \(prog.bestScore ?? latest) 分"
                         + (prog.objectiveTotal.map { "（客观题满分 \($0)）" } ?? ""))
                        .font(.caption).foregroundStyle(.green)
                } else if prog.elapsed > 0 || !prog.selected.isEmpty || !prog.texts.isEmpty {
                    Text("有未完成进度（第 \(prog.index + 1) 题 · 用时 \(prog.elapsed / 60) 分 \(prog.elapsed % 60) 秒），点开继续")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
        }
    }
}

// MARK: 整卷作答（刷试卷：答题卡/标记/暂停/进度保存/成绩）
struct PaperExamView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let paperKey: String
    let title: String
    let questions: [Question]

    @State private var index = 0
    @State private var selected: [String: Set<Int>] = [:]
    @State private var texts: [String: String] = [:]
    @State private var marked: Set<String> = []
    @State private var elapsed = 0
    @State private var paused = false
    @State private var submitted = false
    @State private var loaded = false
    @State private var showCard = false
    @State private var showGrade = false
    @State private var showExport = false
    @State private var wrongOnly = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var current: Question? { questions.indices.contains(index) ? questions[index] : nil }
    func judge(_ q: Question) -> JudgeResult? {
        switch q.type {
        case "single", "multiple": return q.judge(selected: selected[q.id] ?? [])
        case "fill": return normalize(texts[q.id] ?? "") == normalize(q.answerText) ? .correct : .wrong
        default: return nil
        }
    }
    func answered(_ q: Question) -> Bool {
        !(selected[q.id] ?? []).isEmpty
            || !(texts[q.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var objectiveScore: Int { questions.reduce(0) { $0 + PaperScoring.earned($1, result: judge($1), selected: selected[$1.id] ?? []) } }
    var objectiveTotal: Int { questions.filter { $0.type != "subjective" }.reduce(0) { $0 + PaperScoring.score($1) } }
    var wrongQuestions: [Question] { questions.filter { judge($0) == .wrong } }
    var partialQuestions: [Question] { questions.filter { judge($0) == .partial } }
    var timeText: String { String(format: "%02d:%02d", elapsed / 60, elapsed % 60) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Label("\(paused ? "已暂停" : "计时") \(timeText)", systemImage: "timer").font(.headline)
                    GlassButton(action: { paused.toggle() }) {
                        Label(paused ? "继续" : "暂停", systemImage: paused ? "play.fill" : "pause.fill")
                    }
                    Spacer()
                    Text("\(index + 1)/\(questions.count)").foregroundStyle(.secondary)
                    GlassButton(action: { showCard = true }) {
                        Label("答题卡", systemImage: "square.grid.3x3")
                    }
                }
                .padding(12)
                .glassSurface(cornerRadius: 16)
                ProgressView(value: Double(questions.filter { answered($0) }.count),
                             total: Double(max(questions.count, 1)))
                if paused && !submitted {
                    ContentUnavailableViewCompat(title: "已暂停", message: "题目已隐藏，点「继续」恢复作答，计时暂停。")
                } else if let q = current {
                    questionCard(q)
                }
                HStack(spacing: 10) {
                    GlassButton(action: { index = max(0, index - 1); save() }) {
                        Label("上一题", systemImage: "chevron.left")
                    }.disabled(index == 0)
                    if let q = current {
                        GlassButton(action: {
                            if marked.contains(q.id) { marked.remove(q.id) } else { marked.insert(q.id) }
                            save()
                        }) {
                            Label(marked.contains(q.id) ? "已标记疑难" : "标记疑难",
                                  systemImage: marked.contains(q.id) ? "flag.fill" : "flag")
                        }
                    }
                    Spacer()
                    GlassButton(action: { index = min(questions.count - 1, index + 1); save() }) {
                        Label("下一题", systemImage: "chevron.right")
                    }.disabled(index >= questions.count - 1)
                }
                if submitted {
                    resultCard
                } else {
                    GlassButton(prominent: true, action: { submit() }) {
                        Text("交卷判分（已答 \(questions.filter { answered($0) }.count)/\(questions.count)）")
                            .font(.headline).frame(maxWidth: .infinity)
                    }
                }
            }
            .padding()
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .appGlassBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showExport = true } label: { Label("导出 PDF", systemImage: "printer") }
            }
        }
        .onAppear { load() }
        .onDisappear { if !submitted { save() } }
        .onReceive(timer) { _ in if !paused && !submitted { elapsed += 1 } }
        .sheet(isPresented: $showCard) { answerCard }
        .sheet(isPresented: $showExport) {
            ExportPDFView(title: title, questions: questions,
                          reportText: store.paperReports[title])
        }
        .sheet(isPresented: $showGrade) {
            if let q = current {
                AIGradeView(question: q,
                            initialAnswer: (q.type == "single" || q.type == "multiple")
                                ? (selected[q.id] ?? []).sorted().map { GeminiClient.letter($0) }.joined()
                                : (texts[q.id] ?? ""))
            }
        }
    }

    @ViewBuilder
    private func questionCard(_ q: Question) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("第 \(q.number) 题 · \(q.metaLine)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if marked.contains(q.id) {
                    Label("疑难", systemImage: "flag.fill").font(.caption).foregroundStyle(.orange)
                }
                if submitted, let result = judge(q) {
                    switch result {
                    case .correct:
                        Label("答对", systemImage: "checkmark.circle.fill")
                            .font(.caption.bold()).foregroundStyle(.green)
                    case .partial:
                        Label("部分正确 · \(PaperScoring.partialScoreText(q, selected: selected[q.id] ?? []))",
                              systemImage: "checkmark.circle.fill")
                            .font(.caption.bold()).foregroundStyle(.yellow)
                    case .wrong:
                        Label("答错", systemImage: "xmark.circle.fill")
                            .font(.caption.bold()).foregroundStyle(.red)
                    }
                }
            }
            if !q.material.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("材料").font(.subheadline.bold())
                    RichText(text: q.material, size: 15)
                }
                .padding(12)
                .glassSurface(cornerRadius: 12)
            }
            RichText(text: q.stem, size: 18)
            QuestionFigureView(question: q)
            if q.type == "single" || q.type == "multiple" {
                ForEach(Array(q.options.enumerated()), id: \.offset) { j, opt in
                    let isSel = (selected[q.id] ?? []).contains(j)
                    let isAnswer = q.answerIndex.indices.contains(j)
                    Button {
                        guard !submitted else { return }
                        var set = selected[q.id] ?? []
                        if q.type == "single" { set = [j] }
                        else if set.contains(j) { set.remove(j) } else { set.insert(j) }
                        selected[q.id] = set
                        save()
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Text(GeminiClient.letter(j)).font(.headline)
                            RichText(text: opt, size: 16)
                            Spacer()
                            if submitted && isAnswer && isSel {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(judge(q) == .partial ? .yellow : .green)
                            } else if submitted && isAnswer {
                                Image(systemName: judge(q) == .partial ? "minus.circle.fill" : "checkmark.circle.fill")
                                    .foregroundStyle(judge(q) == .partial ? .orange : .green)
                            } else if submitted && isSel {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .optionGlassSurface(cornerRadius: 14,
                                  tint: submitted && isAnswer
                                      ? (judge(q) == .partial ? (isSel ? .yellow : .orange) : .green)
                                      : (submitted && isSel ? .red : (isSel ? .blue : nil)),
                                  interactive: !submitted)
                }
            } else if q.type == "fill" {
                TextField("输入答案", text: Binding(get: { texts[q.id] ?? "" },
                                                  set: { texts[q.id] = $0; save() }))
                    .textFieldStyle(.roundedBorder)
                    .disabled(submitted)
            } else {
                TextEditor(text: Binding(get: { texts[q.id] ?? "" },
                                         set: { texts[q.id] = $0; save() }))
                    .frame(minHeight: 130)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                    .disabled(submitted)
            }
            HStack {
                GlassButton(action: { showGrade = true }) {
                    Label("人工智能批改", systemImage: "checkmark.seal")
                }
                GlassButton(action: { store.toggleBasket(id: q.id) }) {
                    Label(store.inBasket(q.id) ? "已加入组卷" : "加入组卷", systemImage: "tray.and.arrow.down")
                }
            }
            if submitted {
                VStack(alignment: .leading, spacing: 6) {
                    Text("参考答案").font(.subheadline.bold())
                    RichText(text: q.answerText, size: 15)
                    if !q.explanation.isEmpty {
                        Text("解析").font(.subheadline.bold())
                        RichText(text: q.explanation, size: 15)
                    }
                    if let saved = store.gradingRecords[q.id] {
                        Text("人工智能批改（本地回看）").font(.subheadline.bold())
                        RichText(text: saved.text, size: 14)
                    }
                }
                .padding(12)
                .glassSurface(cornerRadius: 14)
            }
        }
        .padding(14)
        .glassSurface(cornerRadius: 18)
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("交卷结果").font(.title3.bold())
            Text("客观题 \(objectiveScore) / \(objectiveTotal) 分（含部分正确 \(partialQuestions.count) 题折算分）· 用时 \(timeText) · 答错 \(wrongQuestions.count) 题（已进错题本，部分正确不进）")
                .font(.subheadline).foregroundStyle(.secondary)
            Text("主观题请对照参考要点自评，或逐题点「人工智能批改」。")
                .font(.footnote).foregroundStyle(.secondary)
            HStack {
                GlassButton(action: {
                    // 只看错题重做：跳到第一道错题并解除交卷锁定错题
                    if let first = wrongQuestions.first,
                       let idx = questions.firstIndex(where: { $0.id == first.id }) {
                        index = idx
                    }
                    wrongOnly = true
                }) { Label("只看错题（\(wrongQuestions.count)）", systemImage: "xmark.circle") }
                .disabled(wrongQuestions.isEmpty)
                GlassButton(action: { restart() }) {
                    Label("重刷这套卷", systemImage: "arrow.counterclockwise")
                }
            }
            if wrongOnly && !wrongQuestions.isEmpty {
                Text("错题题号：" + wrongQuestions.map { $0.number }.joined(separator: "、")
                     + "。点答题卡可跳题；重刷请点「重刷这套卷」。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .glassSurface(cornerRadius: 16)
    }

    private var answerCard: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 10)], spacing: 10) {
                    ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                        Button {
                            index = i; showCard = false; save()
                        } label: {
                            VStack(spacing: 2) {
                                Text(q.number).font(.headline)
                                Text(submitted ? (judge(q) == .correct ? "对" : (judge(q) == .partial ? "部分" : (judge(q) == .wrong ? "错" : "主观")))
                                     : (answered(q) ? "已答" : "未答"))
                                    .font(.caption2)
                                if marked.contains(q.id) {
                                    Image(systemName: "flag.fill").font(.caption2).foregroundStyle(.orange)
                                }
                            }
                            .frame(width: 52, height: 58)
                        }
                        .buttonStyle(.plain)
                        .glassSurface(cornerRadius: 12,
                                      tint: submitted && judge(q) == .correct ? .green
                                          : (submitted && judge(q) == .partial ? .yellow
                                             : (submitted && judge(q) == .wrong ? .red
                                                : (i == index ? .blue : (answered(q) ? .teal : nil)))),
                                      interactive: true)
                    }
                }
                .padding()
            }
            .appGlassBackground()
            .navigationTitle("答题卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { showCard = false } }
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let prog = store.paperProgress[paperKey], !prog.finished {
            selected = prog.selected.mapValues { Set($0) }
            texts = prog.texts
            marked = Set(prog.marked)
            index = min(max(prog.index, 0), max(questions.count - 1, 0))
            elapsed = prog.elapsed
        }
    }
    private func save() {
        var prog = store.paperProgress[paperKey] ?? PaperExamProgress()
        if submitted { return }
        prog.selected = selected.mapValues { Array($0) }
        prog.texts = texts
        prog.marked = Array(marked)
        prog.index = index
        prog.elapsed = elapsed
        prog.finished = false
        store.setPaperProgress(key: paperKey, prog)
    }
    private func submit() {
        submitted = true
        paused = false
        for q in questions {
            if let result = judge(q) { store.recordAnswer(id: q.id, result: result) }
        }
        var prog = store.paperProgress[paperKey] ?? PaperExamProgress()
        prog.selected = selected.mapValues { Array($0) }
        prog.texts = texts
        prog.marked = Array(marked)
        prog.index = index
        prog.elapsed = elapsed
        prog.finished = true
        prog.attempts += 1
        prog.latestScore = objectiveScore
        prog.bestScore = max(prog.bestScore ?? objectiveScore, objectiveScore)
        prog.objectiveTotal = objectiveTotal
        prog.completedAt = Date().timeIntervalSince1970
        store.setPaperProgress(key: paperKey, prog)
    }
    private func restart() {
        selected = [:]; texts = [:]; marked = []
        index = 0; elapsed = 0; submitted = false; wrongOnly = false
        var prog = store.paperProgress[paperKey] ?? PaperExamProgress()
        prog.selected = [:]; prog.texts = [:]; prog.marked = []
        prog.index = 0; prog.elapsed = 0; prog.finished = false
        store.setPaperProgress(key: paperKey, prog)
    }
    private func normalize(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "。", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension PaperPDF {
    static func makeTextPDF(title: String, lines: [String]) -> Data {
        let pageSize = CGSize(width: 595.2, height: 841.8)
        let margin: CGFloat = 48
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
        return renderer.pdfData { ctx in
            var y: CGFloat = margin
            var page = 0
            func newPage() {
                ctx.beginPage()
                page += 1
                y = margin
                let footer = "第 \(page) 页" as NSString
                footer.draw(in: CGRect(x: margin, y: pageSize.height - 36, width: pageSize.width - margin * 2, height: 14),
                            withAttributes: [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.gray])
            }
            newPage()
            (title as NSString).draw(in: CGRect(x: margin, y: y, width: pageSize.width - margin * 2, height: 26),
                                     withAttributes: [.font: UIFont.boldSystemFont(ofSize: 18)])
            y += 40
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11)]
            for line in lines {
                let text = TeXPlain.convert(line) as NSString
                let rect = text.boundingRect(with: CGSize(width: pageSize.width - margin * 2, height: .greatestFiniteMagnitude),
                                             options: [.usesLineFragmentOrigin], attributes: attrs, context: nil)
                let h = max(14, ceil(rect.height))
                if y + h > pageSize.height - margin { newPage() }
                text.draw(in: CGRect(x: margin, y: y, width: pageSize.width - margin * 2, height: h), withAttributes: attrs)
                y += h + 4
            }
        }
    }
}
