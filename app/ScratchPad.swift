import SwiftUI
import PencilKit

final class ScratchPadModel: ObservableObject {
    weak var canvas: PKCanvasView?
    func clear() { canvas?.drawing = PKDrawing() }
    func undo() { canvas?.undoManager?.undo() }
    func redo() { canvas?.undoManager?.redo() }
    /// 导出手写图（白底合成），供人工智能识别批改
    func captureImage() -> UIImage? {
        guard let canvas, !canvas.drawing.bounds.isEmpty else { return nil }
        let bounds = canvas.drawing.bounds.insetBy(dx: -24, dy: -24)
        let drawingImage = canvas.drawing.image(from: bounds, scale: 2)
        let renderer = UIGraphicsImageRenderer(size: bounds.size)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: bounds.size))
            drawingImage.draw(in: CGRect(origin: .zero, size: bounds.size))
        }
    }
}

struct ScratchCanvas: UIViewRepresentable {
    let model: ScratchPadModel
    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawingPolicy = .anyInput          // 手指与 Pencil 都可书写
        canvas.tool = PKInkingTool(.pen, color: .label, width: 3)
        canvas.backgroundColor = .systemBackground
        canvas.isOpaque = true
        model.canvas = canvas
        return canvas
    }
    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        model.canvas = uiView
    }
}

struct ScratchPadView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = ScratchPadModel()
    var onCapture: ((UIImage) -> Void)? = nil
    var body: some View {
        NavigationStack {
            ScratchCanvas(model: model)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("草稿板")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { dismiss() }
                    }
                    if let onCapture {
                        ToolbarItem(placement: .primaryAction) {
                            Button {
                                if let img = model.captureImage() { onCapture(img); dismiss() }
                            } label: { Label("送人工智能批改", systemImage: "checkmark.seal") }
                        }
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { model.undo() } label: { Label("撤销", systemImage: "arrow.uturn.backward") }
                        Button { model.redo() } label: { Label("重做", systemImage: "arrow.uturn.forward") }
                        Button(role: .destructive) { model.clear() } label: { Label("清除", systemImage: "trash") }
                    }
                }
        }
    }
}
