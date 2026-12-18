import SwiftUI

// 轻量 TeX 子集原生渲染：$...$ 内支持
// \frac{}{} \sqrt{} \sqrt[n]{} ^{} _{} ^x _x（上下标可同时出现）
// 希腊字母、\vec{}、\sum \int \times \cdot \leq \geq \neq \pi \infty \pm \approx \rightarrow
// \sin \cos \tan \ln \log、化学式下标与离子电荷上标（$H_2SO_4$、$Fe^{3+}$）
// 解析不了的命令降级为可读文本，不崩溃。

indirect enum TeXNode {
    case text(String)
    case row([TeXNode])
    case frac(TeXNode, TeXNode)
    case sqrt(TeXNode, String?)          // 根指数（可空）
    case script(base: TeXNode, sup: TeXNode?, sub: TeXNode?)
    case vec(TeXNode)
    case bigSymbol(String)               // ∑ ∫
    case labeledArrow(TeXNode, Bool)     // \xrightarrow{条件}
    case overline(TeXNode)
    case underline(TeXNode)
}

struct TeXParser {
    private var chars: [Character]
    private var pos = 0
    init(_ s: String) { chars = Array(s) }

    private var peek: Character? { pos < chars.count ? chars[pos] : nil }
    private mutating func advance() -> Character? {
        guard pos < chars.count else { return nil }
        defer { pos += 1 }
        return chars[pos]
    }

    mutating func parseAll() -> TeXNode { parseRow(stopAtBrace: false) }

    private mutating func parseRow(stopAtBrace: Bool) -> TeXNode {
        var nodes: [TeXNode] = []
        while let ch = peek {
            if ch == "}" {
                if stopAtBrace { break }
                _ = advance(); continue
            }
            if ch == "^" || ch == "_" {
                let isSup = ch == "^"
                _ = advance()
                let script = parseGroupOrSingle()
                if let last = nodes.popLast() {
                    nodes.append(attach(last, script: script, isSup: isSup))
                } else {
                    nodes.append(script)
                }
                continue
            }
            nodes.append(parseAtom())
        }
        return nodes.count == 1 ? nodes[0] : .row(nodes)
    }

    private func attach(_ base: TeXNode, script: TeXNode, isSup: Bool) -> TeXNode {
        if case .script(let b, let sup, let sub) = base {
            return .script(base: b, sup: isSup ? script : sup, sub: isSup ? sub : script)
        }
        return .script(base: base, sup: isSup ? script : nil, sub: isSup ? nil : script)
    }

    /// {…} 或单个字符/命令
    private mutating func parseGroupOrSingle() -> TeXNode {
        skipSpaces()
        if peek == "{" {
            _ = advance()
            let inner = parseRow(stopAtBrace: true)
            if peek == "}" { _ = advance() }
            return inner
        }
        if peek == nil { return .text("") }
        return parseAtom()
    }

    private mutating func skipSpaces() { while peek == " " { _ = advance() } }

    private mutating func parseAtom() -> TeXNode {
        guard let ch = peek else { return .text("") }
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
        if ch == "-" { return .text("−") }
        return .text(String(ch))
    }

    private mutating func parseCommand() -> TeXNode {
        // 单字符命令 \{ \} \% \, \; \  等
        if let ch = peek, !ch.isLetter {
            _ = advance()
            switch ch {
            case ",", ";", ":", " ": return .text(" ")
            default: return .text(String(ch))
            }
        }
        var name = ""
        while let ch = peek, ch.isLetter { name.append(ch); _ = advance() }
        switch name {
        case "frac", "dfrac", "tfrac":
            let num = parseGroupOrSingle()
            let den = parseGroupOrSingle()
            return .frac(num, den)
        case "sqrt":
            var index: String? = nil
            skipSpaces()
            if peek == "[" {
                _ = advance()
                var s = ""
                while let ch = peek, ch != "]" { s.append(ch); _ = advance() }
                if peek == "]" { _ = advance() }
                index = s
            }
            return .sqrt(parseGroupOrSingle(), index)
        case "vec":
            return .vec(parseGroupOrSingle())
        case "sum": return .bigSymbol("∑")
        case "int": return .bigSymbol("∫")
        case "prod": return .bigSymbol("∏")
        case "lim": return .text("lim")
        case "sin", "cos", "tan", "ln", "log", "lg", "exp", "max", "min", "arcsin", "arccos", "arctan":
            return .text(name)
        case "left", "right", "displaystyle", "textstyle", "limits":
            return .text("")
        case "xrightarrow", "xleftarrow":
            // 可选 [下方] 忽略，只取 {上方}
            skipSpaces()
            if peek == "[" { while let ch = advance(), ch != "]" {} }
            return .labeledArrow(parseGroupOrSingle(), name == "xrightarrow")
        case "overline", "bar":
            return .overline(parseGroupOrSingle())
        case "underline":
            return .underline(parseGroupOrSingle())
        case "hat":
            return .vec(parseGroupOrSingle())
        case "text", "mathrm", "mathbf", "mathit", "operatorname":
            // 取组内原文
            skipSpaces()
            if peek == "{" {
                _ = advance()
                var s = ""
                var depth = 1
                while let ch = advance() {
                    if ch == "{" { depth += 1 }
                    if ch == "}" { depth -= 1; if depth == 0 { break } }
                    s.append(ch)
                }
                return .text(s)
            }
            return .text("")
        default:
            if let sym = TeXParser.symbols[name] { return .text(sym) }
            // 未知命令：降级可读文本（保留名字去掉反斜杠）
            return .text(name)
        }
    }

    static let symbols: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε",
        "varepsilon": "ε", "zeta": "ζ", "eta": "η", "theta": "θ", "vartheta": "ϑ",
        "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ",
        "pi": "π", "rho": "ρ", "sigma": "σ", "tau": "τ", "upsilon": "υ", "phi": "φ",
        "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ",
        "Pi": "Π", "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "times": "×", "cdot": "·", "div": "÷", "pm": "±", "mp": "∓",
        "leq": "≤", "geq": "≥", "neq": "≠", "approx": "≈", "equiv": "≡",
        "infty": "∞", "rightarrow": "→", "leftarrow": "←", "Rightarrow": "⇒",
        "Leftarrow": "⇐", "leftrightarrow": "↔", "uparrow": "↑", "downarrow": "↓",
        "propto": "∝", "partial": "∂", "nabla": "∇", "angle": "∠",
        "triangle": "△", "perp": "⊥", "parallel": "∥", "sim": "∼",
        "in": "∈", "notin": "∉", "subset": "⊂", "supset": "⊃",
        "cup": "∪", "cap": "∩", "emptyset": "∅", "forall": "∀", "exists": "∃",
        "degree": "°", "circ": "∘", "prime": "′", "ldots": "…", "cdots": "⋯",
        "ldots2": "…", "to": "→", "gets": "←", "mapsto": "↦",
        "Leftrightarrow": "⇔", "rightleftharpoons": "⇌", "le": "≤", "ge": "≥", "ne": "≠", "ll": "≪", "gg": "≫",
        "oplus": "⊕", "otimes": "⊗", "odot": "⊙", "star": "★",
        "checkmark": "✓", "because": "∵", "therefore": "∴",
        "bar": "", "hat2": "",
    ]
}

// MARK: 渲染
struct TeXView: View {
    let node: TeXNode
    var size: CGFloat = 17
    var body: some View { render(node, size: size) }

    private func render(_ node: TeXNode, size: CGFloat) -> AnyView {
        switch node {
        case .text(let s):
            return AnyView(Text(s).font(.system(size: size)).fixedSize())
        case .row(let nodes):
            return AnyView(HStack(alignment: .center, spacing: 1) {
                ForEach(Array(nodes.enumerated()), id: \.offset) { _, n in
                    render(n, size: size)
                }
            }.fixedSize())
        case .frac(let num, let den):
            return AnyView(VStack(spacing: 1) {
                render(num, size: size * 0.82)
                Rectangle().frame(height: 1).foregroundStyle(.primary)
                render(den, size: size * 0.82)
            }.fixedSize())
        case .sqrt(let inner, let index):
            return AnyView(HStack(alignment: .center, spacing: 0) {
                if let index, !index.isEmpty {
                    Text(index).font(.system(size: size * 0.6)).offset(y: -size * 0.35)
                }
                Text("√").font(.system(size: size * 1.15))
                render(inner, size: size * 0.95)
                    .padding(.top, 2)
                    .overlay(alignment: .top) {
                        Rectangle().frame(height: 1).foregroundStyle(.primary)
                    }
            }.fixedSize())
        case .script(let base, let sup, let sub):
            return AnyView(HStack(alignment: .center, spacing: 0) {
                render(base, size: size)
                VStack(alignment: .leading, spacing: 0) {
                    if let sup { render(sup, size: size * 0.68) }
                    if sup != nil && sub != nil { Spacer().frame(height: 1) }
                    if let sub { render(sub, size: size * 0.68) }
                }
                .offset(y: sup != nil && sub == nil ? -size * 0.28
                        : (sub != nil && sup == nil ? size * 0.22 : 0))
            }.fixedSize())
        case .vec(let inner):
            return AnyView(VStack(spacing: -2) {
                Text("→").font(.system(size: size * 0.7))
                render(inner, size: size)
            }.fixedSize())
        case .labeledArrow(let label, let right):
            return AnyView(VStack(spacing: -3) {
                render(label, size: size * 0.62)
                Text(right ? "⟶" : "⟵").font(.system(size: size))
            }.fixedSize())
        case .overline(let inner):
            return AnyView(render(inner, size: size)
                .padding(.top, 2)
                .overlay(alignment: .top) { Rectangle().frame(height: 1).foregroundStyle(.primary) }
                .fixedSize())
        case .underline(let inner):
            return AnyView(render(inner, size: size)
                .padding(.bottom, 2)
                .overlay(alignment: .bottom) { Rectangle().frame(height: 1).foregroundStyle(.primary) }
                .fixedSize())
        case .bigSymbol(let s):
            return AnyView(Text(s).font(.system(size: size * 1.35)).fixedSize())
        }
    }
}

// MARK: 富文本（普通文本 + $公式$ 混排，可换行）
struct RichText: View {
    let text: String
    var size: CGFloat = 17
    var body: some View {
        FlowLayout(spacing: 2, lineSpacing: 4) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, tok in
                switch tok {
                case .word(let s):
                    Text(s).font(.system(size: size)).fixedSize()
                case .formula(let node):
                    TeXView(node: node, size: size)
                case .newline:
                    Color.clear.frame(width: 10000, height: 1)
                }
            }
        }
    }

    enum Token { case word(String), formula(TeXNode), newline }
    var tokens: [Token] {
        var result: [Token] = []
        var rest = text
        while !rest.isEmpty {
            if let start = rest.firstIndex(of: "$") {
                let before = String(rest[..<start])
                result += wordTokens(before)
                let afterDollar = rest.index(after: start)
                if let end = rest[afterDollar...].firstIndex(of: "$") {
                    let formula = String(rest[afterDollar..<end])
                    var parser = TeXParser(formula)
                    result.append(.formula(parser.parseAll()))
                    rest = String(rest[rest.index(after: end)...])
                } else {
                    // 无闭合 $：降级为普通文本
                    result += wordTokens(String(rest[start...]))
                    rest = ""
                }
            } else {
                result += wordTokens(rest)
                rest = ""
            }
        }
        return result
    }
    private func wordTokens(_ s: String) -> [Token] {
        var out: [Token] = []
        var current = ""
        func flush() { if !current.isEmpty { out.append(.word(current)); current = "" } }
        for ch in s {
            if ch == "\n" { flush(); out.append(.newline); continue }
            if ch == " " { current.append(ch); flush(); continue }
            // CJK 逐字成 token 以便任意换行；拉丁/数字连续成词
            if ch.unicodeScalars.first.map({ $0.value >= 0x2E80 }) ?? false {
                flush(); out.append(.word(String(ch)))
            } else {
                current.append(ch)
            }
        }
        flush()
        return out
    }
}

// 简单流式布局（iOS 16 Layout 协议）
struct FlowLayout: Layout {
    var spacing: CGFloat = 2
    var lineSpacing: CGFloat = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0
        for sv in subviews {
            let s = sv.sizeThatFits(.unspecified)
            let w = min(s.width, maxW)
            if x > 0 && x + w > maxW { x = 0; y += lineH + lineSpacing; lineH = 0 }
            x += w + spacing
            lineH = max(lineH, s.height)
        }
        return CGSize(width: maxW, height: y + lineH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // 先分行，再逐行垂直居中放置
        var lines: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, sv) in subviews.enumerated() {
            let s = sv.sizeThatFits(.unspecified)
            let w = min(s.width, bounds.width)
            if x > 0 && x + w > bounds.width { lines.append([]); x = 0 }
            lines[lines.count - 1].append((i, CGSize(width: w, height: s.height)))
            x += w + spacing
        }
        var y = bounds.minY
        for line in lines {
            let lineH = line.map { $0.1.height }.max() ?? 0
            var lx = bounds.minX
            for (i, s) in line {
                subviews[i].place(at: CGPoint(x: lx, y: y + (lineH - s.height) / 2),
                                  proposal: ProposedViewSize(width: s.width, height: s.height))
                lx += s.width + spacing
            }
            y += lineH + lineSpacing
        }
    }
}
