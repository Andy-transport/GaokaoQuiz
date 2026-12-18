import SwiftUI
import CoreImage

// MARK: - 大幅削减玻璃（用户 2026-12-18 真机反馈「不要这么多玻璃」）
// 只保留：底栏系统玻璃（TabView 原生）、主按钮（.glassProminent）、小胶囊/小圆钮（.glass / glassCapsule）。
// 其余卡片与页面底全实色：浅灰分组底 + 白卡（深色黑底 + 深灰卡），选中/对错用实色描边+浅填充。

extension View {
    /// 实色卡片面（用户 2026-12-18「不要这么多玻璃」：大面积卡片改实色）。
    /// 浅色纯白、深色深灰（secondarySystemGroupedBackground）；tint 非空为选中/对错：
    /// 浅色填充 + 实色描边区分，不靠玻璃染色。
    func glassSurface(cornerRadius: CGFloat = 16, tint: Color? = nil, interactive: Bool = false) -> some View {
        self.background {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(tint.map { $0.opacity(0.12) } ?? Color(uiColor: .secondarySystemGroupedBackground))
        }
        .overlay {
            if let tint {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(tint, lineWidth: 1.5)
            }
        }
    }

    /// 小胶囊保留系统原生单层液态玻璃（知识点胶囊、状态小标签等小控件）。
    @ViewBuilder
    func glassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(interactive ? .regular.tint(tint).interactive() : .regular.tint(tint),
                                 in: Capsule())
            } else {
                self.glassEffect(interactive ? .regular.interactive() : .regular, in: Capsule())
            }
        } else {
            self.background {
                Capsule().fill(tint.map { $0.opacity(0.18) } ?? Color(uiColor: .secondarySystemGroupedBackground))
            }
        }
    }

    /// ABCD 选项卡：系统原生单层液态玻璃（用户 2026-12-18「ABCD改成液态玻璃」）。
    /// iOS 26 用 glassEffect（选中/对错染色+描边），低版本系统材质回退；其他卡片维持实色。
    @ViewBuilder
    func optionGlassSurface(cornerRadius: CGFloat = 14, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(tint.map { interactive ? .regular.tint($0.opacity(0.35)).interactive() : .regular.tint($0.opacity(0.35)) }
                                 ?? (interactive ? .regular.interactive() : .regular),
                             in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay {
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .strokeBorder(tint, lineWidth: 2)
                    }
                }
        } else {
            self.background {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(.regularMaterial)
                    .overlay {
                        if let tint {
                            RoundedRectangle(cornerRadius: cornerRadius).fill(tint.opacity(0.16))
                        }
                    }
            }
            .overlay {
                if let tint {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(tint, lineWidth: 2)
                }
            }
        }
    }

    /// 刷题工具格：等宽小格玻璃面（图标+短标签），深浅色文字走 primary。
    @ViewBuilder
    func toolGlassCell(active: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(active ? .regular.tint(.accentColor.opacity(0.35)).interactive()
                                    : .regular.interactive(),
                             in: RoundedRectangle(cornerRadius: 14))
        } else {
            self.background {
                RoundedRectangle(cornerRadius: 14)
                    .fill(.regularMaterial)
                    .overlay {
                        if active {
                            RoundedRectangle(cornerRadius: 14).fill(Color.accentColor.opacity(0.16))
                        }
                    }
            }
        }
    }

    /// 页面底：系统设置式浅灰分组底（深色模式黑底），去掉蓝紫渐变晕染。
    func appGlassBackground() -> some View {
        background { Color(uiColor: .systemGroupedBackground).ignoresSafeArea() }
    }
}

/// 玻璃按钮：prominent 用染色玻璃（.glassProminent），普通用 .glass；低版本 bordered 回退。
struct GlassButton<Label: View>: View {
    var prominent: Bool = false
    var tint: Color = .accentColor
    var action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        if #available(iOS 26.0, *) {
            if prominent {
                Button(action: action, label: label)
                    .buttonStyle(.glassProminent)
                    .tint(tint)
            } else {
                Button(action: action, label: label)
                    .buttonStyle(.glass)
            }
        } else {
            if prominent {
                Button(action: action, label: label)
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
            } else {
                Button(action: action, label: label)
                    .buttonStyle(.bordered)
            }
        }
    }
}

extension View {
    /// 给已有 Button 套玻璃样式（保留原 label 与布局）。
    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false, tint: Color = .accentColor) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent).tint(tint)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent).tint(tint)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }
}

// MARK: - 原卷真实图显示（点图放大；深色模式白底线条图反色，彩色图保留白卡）
// 用户 2026-12-18：「图片适配深浅模式」深色下白底刺眼。
// 判断保守：采样缩略图，白底占比高且彩色像素极少才认定线条图可反色；
// 拿不准（彩色图/照片/地图填色）不反色，深色下仍白卡衬底防失真。浅色原样。
enum FigureDarkAdapter {
    private static var verdictCache: [String: Bool] = [:]
    private static var invertedCache: [String: UIImage] = [:]
    private static let ciContext = CIContext()

    /// 是否白底线条图（可安全反色）。按文件名缓存，同一图只采样一次。
    static func isInvertibleLineArt(name: String, image: UIImage) -> Bool {
        if let cached = verdictCache[name] { return cached }
        let verdict = analyze(image)
        verdictCache[name] = verdict
        return verdict
    }

    private static func analyze(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        let w = 64, h = 64
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var white = 0, saturated = 0, nonWhite = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            let mx = max(r, g, b), mn = min(r, g, b)
            if mn > 235 { white += 1; continue }
            nonWhite += 1
            // 明显彩色（通道差大且非近黑）：地图填色/照片/彩色标注
            if mx - mn > 60 && mx > 80 { saturated += 1 }
        }
        let total = Double(w * h)
        let whiteRatio = Double(white) / total
        let saturatedRatio = Double(saturated) / total
        let saturatedOfInk = nonWhite > 0 ? Double(saturated) / Double(nonWhite) : 0
        // 白底为主 + 彩色极少才反色；阈值保守，宁可不反
        return whiteRatio >= 0.35 && saturatedRatio < 0.02 && saturatedOfInk < 0.08
    }

    /// 反色图（黑底白线，灰阶保留），按文件名缓存。
    static func inverted(name: String, image: UIImage) -> UIImage {
        if let cached = invertedCache[name] { return cached }
        guard let ci = CIImage(image: image),
              let filter = CIFilter(name: "CIColorInvert") else { return image }
        filter.setValue(ci, forKey: kCIInputImageKey)
        guard let out = filter.outputImage,
              let cg = ciContext.createCGImage(out, from: out.extent) else { return image }
        let result = UIImage(cgImage: cg, scale: image.scale, orientation: image.imageOrientation)
        invertedCache[name] = result
        return result
    }
}

enum FigureLoader {
    static func image(named name: String) -> UIImage? {
        guard !name.isEmpty else { return nil }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        if let url = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "figures"),
           let img = UIImage(contentsOfFile: url.path) { return img }
        if let path = Bundle.main.path(forResource: name, ofType: nil, inDirectory: "figures") {
            return UIImage(contentsOfFile: path)
        }
        return nil
    }
}

struct QuestionFigureView: View {
    let question: Question
    @State private var zoomed = false
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        if question.figure.hasPrefix("mock-diagram:") {
            VStack(spacing: 6) {
                MockDiagramView(kind: String(question.figure.dropFirst("mock-diagram:".count)))
                    .frame(height: 200)
                Text("模拟卷图（原生绘制示意，非真题原图）")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(10)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
        } else if let img = FigureLoader.image(named: question.figure) {
            // 深色 + 白底线条图 -> 反色黑卡；彩色图/浅色 -> 原图白卡
            let invert = colorScheme == .dark
                && FigureDarkAdapter.isInvertibleLineArt(name: question.figure, image: img)
            let shown = invert ? FigureDarkAdapter.inverted(name: question.figure, image: img) : img
            Button { zoomed = true } label: {
                VStack(spacing: 6) {
                    Image(uiImage: shown)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 420)
                    Label("原卷图 · 点图放大", systemImage: "magnifyingglass")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(10)
                .background(invert ? Color.black : Color.white,
                            in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $zoomed) {
                FigureZoomView(image: img, name: question.figure, title: question.metaLine)
            }
        } else if !question.figure.isEmpty {
            Label("原卷图文件缺失（\(question.figure)），待补", systemImage: "photo.badge.exclamationmark")
                .font(.footnote).foregroundStyle(.orange)
        }
    }
}

struct FigureZoomView: View {
    let image: UIImage
    var name: String = ""
    var title: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    var body: some View {
        // 放大页与列表同口径：深色线条图反色黑底，彩色图白底，浅色白底
        let invert = colorScheme == .dark
            && FigureDarkAdapter.isInvertibleLineArt(name: name, image: image)
        let shown = invert ? FigureDarkAdapter.inverted(name: name, image: image) : image
        NavigationStack {
            ZStack {
                (invert ? Color.black : Color.white).ignoresSafeArea()
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(MagnificationGesture()
                        .onChanged { v in scale = min(max(lastScale * v, 1), 6) }
                        .onEnded { _ in lastScale = scale })
                    .gesture(DragGesture()
                        .onChanged { v in
                            offset = CGSize(width: lastOffset.width + v.translation.width,
                                            height: lastOffset.height + v.translation.height)
                        }
                        .onEnded { _ in lastOffset = offset })
                    .onTapGesture(count: 2) {
                        withAnimation {
                            scale = scale > 1 ? 1 : 2.5
                            lastScale = scale
                            offset = .zero; lastOffset = .zero
                        }
                    }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("还原") { scale = 1; lastScale = 1; offset = .zero; lastOffset = .zero }
                }
            }
        }
    }
}

// 模拟卷原生示意图（函数图/电路/图表/地图示意，数据以题干文字为准）
struct MockDiagramView: View {
    let kind: String
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let axis = Path { p in
                p.move(to: CGPoint(x: 36, y: 12)); p.addLine(to: CGPoint(x: 36, y: h - 28))
                p.move(to: CGPoint(x: 36, y: h - 28)); p.addLine(to: CGPoint(x: w - 16, y: h - 28))
            }
            ctx.stroke(axis, with: .color(.gray), lineWidth: 1.2)
            switch kind {
            case "circuit":
                var wire = Path()
                wire.move(to: CGPoint(x: 60, y: h - 40))
                wire.addLine(to: CGPoint(x: 60, y: 40))
                wire.addLine(to: CGPoint(x: w - 70, y: 40))
                wire.addLine(to: CGPoint(x: w - 70, y: h - 40))
                wire.addLine(to: CGPoint(x: 60, y: h - 40))
                ctx.stroke(wire, with: .color(.black), lineWidth: 2)
                ctx.stroke(Path(ellipseIn: CGRect(x: w / 2 - 26, y: 14, width: 52, height: 52)),
                           with: .color(.black), lineWidth: 2)
                ctx.draw(Text("A").font(.headline).foregroundColor(.black),
                         at: CGPoint(x: w / 2, y: 40))
                ctx.draw(Text("电源").font(.caption).foregroundColor(.black),
                         at: CGPoint(x: 60, y: h - 18))
                ctx.draw(Text("电阻/用电器").font(.caption).foregroundColor(.black),
                         at: CGPoint(x: w - 70, y: h - 18))
            case "map":
                for i in 0..<5 {
                    var line = Path()
                    let y = 30 + CGFloat(i) * (h - 70) / 4
                    line.move(to: CGPoint(x: 30, y: y))
                    line.addCurve(to: CGPoint(x: w - 30, y: y + (i % 2 == 0 ? 18 : -18)),
                                  control1: CGPoint(x: w * 0.35, y: y - 26),
                                  control2: CGPoint(x: w * 0.65, y: y + 26))
                    ctx.stroke(line, with: .color(.brown.opacity(0.7)), lineWidth: 1.4)
                }
                ctx.draw(Text("N ↑").font(.headline).foregroundColor(.black),
                         at: CGPoint(x: w - 36, y: 24))
                ctx.draw(Text("示意等高线/区域（方位与数据以题干为准）").font(.caption).foregroundColor(.gray),
                         at: CGPoint(x: w / 2, y: h - 14))
            case "chart":
                let values: [CGFloat] = [0.35, 0.62, 0.48, 0.85, 0.70]
                let bw = (w - 90) / CGFloat(values.count)
                for (i, v) in values.enumerated() {
                    let bh = (h - 70) * v
                    let rect = CGRect(x: 52 + CGFloat(i) * bw, y: h - 28 - bh,
                                      width: bw * 0.58, height: bh)
                    ctx.fill(Path(rect), with: .color(.blue.opacity(0.65)))
                }
                ctx.draw(Text("数据以题干表格为准").font(.caption).foregroundColor(.gray),
                         at: CGPoint(x: w / 2, y: 16))
            default: // function
                var curve = Path()
                for i in 0...60 {
                    let t = CGFloat(i) / 60
                    let x = 40 + t * (w - 70)
                    let y = h - 34 - (sin(t * .pi * 1.6) * 0.5 + t * 0.55 + 0.18) * (h - 80)
                    if i == 0 { curve.move(to: CGPoint(x: x, y: y)) }
                    else { curve.addLine(to: CGPoint(x: x, y: y)) }
                }
                ctx.stroke(curve, with: .color(.blue), lineWidth: 2.4)
                ctx.draw(Text("y").font(.headline).foregroundColor(.black), at: CGPoint(x: 24, y: 18))
                ctx.draw(Text("x").font(.headline).foregroundColor(.black), at: CGPoint(x: w - 18, y: h - 18))
            }
        }
        .background(Color.white)
    }
}
