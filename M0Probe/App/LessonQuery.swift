import SwiftUI
import PDFKit

// Read the selection only on demand. Keep the existing readers alive behind the sheet.
@MainActor
final class LessonReaders {
    weak var transcript: UITextView?
    weak var pdf: PDFView?
    private weak var cachedDocument: PDFDocument?
    private var cachedFingerprint = ""
    private var orderByPage: [Int: Bool] = [:]

    func reliableOrder(document: PDFDocument, fingerprint: String, index: Int, analyze: () -> Bool) -> Bool {
        if cachedDocument !== document || cachedFingerprint != fingerprint {
            cachedDocument = document
            cachedFingerprint = fingerprint
            orderByPage.removeAll()
        }
        if let cached = orderByPage[index] { return cached }
        let reliable = analyze()
        if orderByPage.count >= 16 { orderByPage.removeAll(keepingCapacity: true) }
        orderByPage[index] = reliable
        return reliable
    }
}

struct LessonQuery: Identifiable {
    let id = UUID()
    var selection: QuerySelection?
    var hint = ""
    var draft = ""

    @MainActor
    static func pdf(_ selected: PDFSelection, document: PDFDocument, lessonID: UUID,
                    fingerprint: String, readers: LessonReaders) -> LessonQuery {
        guard document.allowsCopying else {
            return LessonQuery(hint: "此 PDF 不允许复制，请改用转写或手动输入。")
        }
        let raw = selected.string ?? ""
        guard selected.pages.count == 1, let page = selected.pages.first, page.document === document,
              let text = page.string, selected.numberOfTextRanges(on: page) > 0 else {
            return LessonQuery(hint: "无法确认单页选区，请核对文字或在一页内重新选择。", draft: raw)
        }
        let first = selected.range(at: 0, on: page)
        let last = selected.range(at: selected.numberOfTextRanges(on: page) - 1, on: page)
        let range = NSUnionRange(first, last)
        let fallback = LessonQuery(hint: "选文与页面文字不一致，请核对后手动预览。", draft: raw)
        guard let bounds = Range(range, in: text),
              text[bounds].split(whereSeparator: \.isWhitespace) == raw.split(whereSeparator: \.isWhitespace)
        else { return fallback }

        let index = document.index(for: page)
        let reliable = page.rotation == 0 && readers.reliableOrder(document: document, fingerprint: fingerprint, index: index) {
            let lines = page.selection(for: NSRange(location: 0, length: page.numberOfCharacters))?
                .selectionsByLine().map { $0.bounds(for: page) } ?? []
            return singleColumn(lines)
        }
        guard let selection = QuerySelection.pdf(text, range: range, lessonID: lessonID, fingerprint: fingerprint,
                                                 pageIndex: index, reliableOrder: reliable)
        else { return fallback }
        return LessonQuery(selection: selection, hint: reliable ? "" : "无法确认 PDF 阅读顺序，仅使用选区。请核对原文。")
    }

    static func singleColumn(_ lines: [CGRect]) -> Bool {
        guard !lines.isEmpty, lines.allSatisfy({ !$0.isEmpty }) else { return false }
        return zip(lines, lines.dropFirst()).allSatisfy { upper, lower in
            upper.midY > lower.midY && upper.minX < lower.maxX && lower.minX < upper.maxX
        }
    }
}

struct LessonQueryCard: View {
    let query: LessonQuery
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var draft = ""
    @State private var manual: QuerySelection?

    var body: some View {
        NavigationStack {
            List {
                if !editing, let selection = manual ?? query.selection {
                    Section {
                        Text(selection.text).font(.title3.weight(.medium)).textSelection(.enabled)
                        if selection.original != selection.text {
                            DisclosureGroup("原始选文") {
                                Text(selection.original).textSelection(.enabled)
                            }
                        }
                    } header: {
                        Label(sourceTitle(selection), systemImage: "text.quote")
                    } footer: {
                        if manual == nil && !query.hint.isEmpty {
                            Text(query.hint)
                        } else if !selection.hasContext {
                            Text("没有可靠的相邻内容，仅使用选区。")
                        }
                    }
                    if selection.hasContext {
                        Section("参考上下文") {
                            if !selection.before.isEmpty { LabeledContent("前文", value: selection.before) }
                            if !selection.after.isEmpty { LabeledContent("后文", value: selection.after) }
                        }
                    }
                    Button("手动调整选文") {
                        draft = selection.text
                        editing = true
                    }
                } else {
                    Section {
                        TextField("输入英文单词、短语或句子", text: $draft, axis: .vertical)
                            .lineLimit(2...8)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("预览选文") {
                            manual = QuerySelection.manual(draft)
                            editing = false
                        }
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } header: {
                        Text("手动输入")
                    } footer: {
                        Text(editing ? "手动修改后仅使用输入的文本。" : query.hint)
                    }
                }
            }
            .navigationTitle("查询预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }.accessibilityIdentifier("closeLessonQuery")
                }
            }
            .onAppear { draft = query.draft }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func sourceTitle(_ selection: QuerySelection) -> String {
        switch selection.source {
        case let .transcript(_, _, cues, _, _):
            return cues.count == 1 ? "英文字幕 · 第 \(cues.lowerBound + 1) 段" :
                "英文字幕 · 第 \(cues.lowerBound + 1)–\(cues.upperBound + 1) 段"
        case let .pdf(_, _, pageIndex):
            return "PDF · 第 \(pageIndex + 1) 页"
        case .manual:
            return "手动输入"
        }
    }
}
