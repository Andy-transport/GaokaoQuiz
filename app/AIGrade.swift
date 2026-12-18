import SwiftUI
import PhotosUI
import UIKit

// MARK: - 人工智能批改（文字作答 / 草稿板手写 / 相册选图 / 拍照）
// 流程：图片先经所选服务商多模态识别转写（公式转可读文本）→ 用户核对可改 → 确认后批改。
// 图片只在用户主动点识别/批改时发送给所选服务商；大图先压缩。八家默认模型均支持图片（DeepSeek 需用 deepseek-flash）。

struct AIGradeView: View {
@EnvironmentObject var store: Store
@Environment(\.dismiss) private var dismiss
var question: Question? = nil
var initialAnswer: String = ""

@State private var subject: Subject = .math
@State private var answerText: String = ""
@State private var image: UIImage? = nil
@State private var transcription: String = ""
@State private var result: String? = nil
@State private var reasoning: String = ""
@State private var loading = false
@State private var loadingText = ""
@State private var error: String? = nil
@State private var showScratch = false
@State private var showCamera = false
@State private var photoItem: PhotosPickerItem? = nil
@State private var confirmSendImage = false

var subjectName: String { question?.subjectName ?? subject.name}
var fullScore: Int { question.map { PaperScoring.score($0)} ?? 12}

var body: some View {
NavigationStack {
Form {
if let q = question {
Section("关联题目") {
Text(q.metaLine).font(.caption).foregroundStyle(.secondary)
RichText(text: q.stem, size: 15)
}
} else {
Section("科目（未关联题目）") {
Picker("科目", selection: $subject) {
ForEach(Subject.allCases) { s in Text(s.name).tag(s)}
}
Text("没关联原题时按图片/文字内容本身批改，会说明局限。也可以在刷题页点「人工智能批改」关联当前题。")
.font(.footnote).foregroundStyle(.secondary)
}
}
if !GeminiClient.hasKey {
Section {
Label("还没填 \(AIProvider.current.displayName) 的 API Key：到「我的 → 设置」填入你自己的 Key 后才能批改（也可在设置里换服务商）。按钮保留，离线刷题不受影响。",
systemImage: "key").foregroundStyle(.orange)
}
}
Section("作答输入（三选一或组合）") {
TextEditor(text: $answerText)
.frame(minHeight: 90)
.overlay(alignment:.topLeading) {
if answerText.isEmpty {
Text("直接打字输入作答…").foregroundStyle(.tertiary)
.padding(.top, 8).padding(.leading, 5)
}
}
HStack {
GlassButton(action: { showScratch = true}) {
Label("草稿板手写", systemImage: "pencil.and.scribble")
}
PhotosPicker(selection: $photoItem, matching:.images) {
Label("相册选图", systemImage: "photo.on.rectangle")
}
.glassButtonStyle()
GlassButton(action: { showCamera = true}) {
Label("拍照", systemImage: "camera")
}
}
if let image {
Image(uiImage: image)
.resizable().scaledToFit()
.frame(maxHeight: 260)
.clipShape(RoundedRectangle(cornerRadius: 12))
HStack {
GlassButton(prominent: true, action: { confirmSendImage = true}) {
Label("识别手写内容", systemImage: "text.viewfinder")
}
Button(role:.destructive) { self.image = nil; transcription = ""} label: {
Label("移除图片", systemImage: "trash")
}
}
Text("点「识别」后图片会压缩并发送给 \(AIProvider.current.displayName) 识别；不点不发送。")
.font(.footnote).foregroundStyle(.secondary)
}
}
if !transcription.isEmpty {
Section("识别转写（核对一下，错处可改，确认后再批改）") {
TextEditor(text: $transcription).frame(minHeight: 120)
RichText(text: transcription, size: 15)
}
}
Section {
GlassButton(prominent: true, action: { Task { await grade()}}) {
if loading {
HStack { ProgressView(); Text(loadingText)}
} else {
Label("开始人工智能批改", systemImage: "checkmark.seal")
}
}
.disabled(loading || (answerText.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
&& transcription.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
if let error { Text(error).foregroundStyle(.red).font(.footnote)}
}
if let result {
Section("批改结果（人工智能批改仅供参考，已存本地）") {
ReasoningDisclosureView(reasoning: reasoning)
RichText(text: result, size: 15)
}
} else if let q = question, let saved = store.gradingRecords[q.id] {
Section("上次批改（本地回看）") {
if !saved.transcription.isEmpty {
Text("识别转写").font(.subheadline.bold())
RichText(text: saved.transcription, size: 14)
}
RichText(text: saved.text, size: 15)
}
} else if question == nil && !store.standaloneGrading.isEmpty {
Section("上次批改（本地回看）") {
RichText(text: store.standaloneGrading, size: 15)
}
}
}
.scrollContentBackground(.hidden)
.appGlassBackground()
.navigationTitle("人工智能批改")
.navigationBarTitleDisplayMode(.inline)
.toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss()}}}
.onAppear {
if answerText.isEmpty { answerText = initialAnswer}
if let q = question, let s = Subject(rawValue: q.subject) { subject = s}
}
.sheet(isPresented: $showScratch) {
ScratchPadView { img in image = img; transcription = ""}
}
.sheet(isPresented: $showCamera) {
CameraPicker { img in image = img; transcription = ""}
.ignoresSafeArea()
}
.onChange(of: photoItem) { item in
guard let item else { return}
Task {
if let data = try? await item.loadTransferable(type: Data.self),
let img = UIImage(data: data) {
image = img; transcription = ""
} else {
error = "读取相册图片失败，请换一张试试。"
}
}
}
.confirmationDialog("把这张手写图片发送给 \(AIProvider.current.displayName) 识别？",
isPresented: $confirmSendImage, titleVisibility:.visible) {
Button("发送识别") { Task { await recognize()}}
Button("取消", role:.cancel) {}
} message: {
Text("图片会先压缩，只用于本次手写识别与批改。")
}
}
}

private func compressedJPEG(_ img: UIImage) -> Data? {
let maxSide: CGFloat = 1600
let size = img.size
let scale = min(1, maxSide / max(size.width, size.height))
let target = CGSize(width: size.width * scale, height: size.height * scale)
let renderer = UIGraphicsImageRenderer(size: target)
let resized = renderer.image { _ in img.draw(in: CGRect(origin:.zero, size: target))}
return resized.jpegData(compressionQuality: 0.72)
}

private func recognize() async {
guard let image, let data = compressedJPEG(image) else {
error = "图片处理失败，请重新选择。"; return
}
loading = true; loadingText = "识别手写中…"; error = nil
do {
transcription = try await GeminiClient.recognizeHandwriting(
imageJPEGData: data, subjectName: subjectName, question: question)
} catch {
self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
}
loading = false
}

private func grade() async {
loading = true; loadingText = "批改中…"; error = nil
do {
let graded: AIResult
if !transcription.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
graded = try await GeminiClient.gradeTranscription(
subjectName: subjectName, transcription: transcription,
question: question, fullScore: fullScore)
} else if let q = question {
graded = try await GeminiClient.grade(
question: q, studentAnswer: answerText, fullScore: fullScore)
} else {
graded = try await GeminiClient.gradeTranscription(
subjectName: subjectName, transcription: answerText,
question: nil, fullScore: fullScore)
}
result = graded.content
reasoning = graded.reasoning
if let q = question {
store.saveGradingRecord(questionID: q.id, text: graded.content, transcription: transcription)
} else {
store.standaloneGrading = (transcription.isEmpty ? "": "\n\(transcription)\n\n") + graded.content
store.saveGrading()
}
} catch {
self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
}
loading = false
}
}

// MARK: 相机拍照
struct CameraPicker: UIViewControllerRepresentable {
var onPick: (UIImage) -> Void
@Environment(\.dismiss) private var dismiss
func makeUIViewController(context: Context) -> UIImagePickerController {
let picker = UIImagePickerController()
picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
picker.delegate = context.coordinator
return picker
}
func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
func makeCoordinator() -> Coordinator { Coordinator(self)}
final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
let parent: CameraPicker
init(_ parent: CameraPicker) { self.parent = parent}
func imagePickerController(_ picker: UIImagePickerController,
didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
if let img = info[.originalImage] as? UIImage { parent.onPick(img)}
parent.dismiss()
}
func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss()}
}
}
