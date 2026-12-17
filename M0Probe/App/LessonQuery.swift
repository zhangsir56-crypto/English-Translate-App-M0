import SwiftUI
import PDFKit
import Observation
import AVFoundation

// Read the selection only on demand. Keep the existing readers alive behind the sheet.
@MainActor
final class LessonReaders {
    weak var transcript: UITextView?
    weak var pdf: PDFView?
    let pageEnd = PDFPageEnd()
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

// Keep the native PDF selection as the single source for both Copy and Query.
@MainActor
@Observable
final class PDFPageEnd {
    private struct Choice {
        let original: PDFSelection
        let ending: PDFSelection
        var useOriginal: Bool

        var current: PDFSelection { useOriginal ? original : ending }
        var title: String {
            if useOriginal { return "选至页尾" }
            return original.pages.count > 1 ? "保留跨页" : "恢复原选区"
        }

        func matches(_ selection: PDFSelection) -> Bool {
            guard current.pages.count == selection.pages.count else { return false }
            for (page, other) in zip(current.pages, selection.pages) {
                guard page === other else { return false }
                let n = current.numberOfTextRanges(on: page)
                guard n == selection.numberOfTextRanges(on: page) else { return false }
                for i in 0..<n where current.range(at: i, on: page) != selection.range(at: i, on: page) {
                    return false
                }
            }
            return true
        }
    }

    private var choice: Choice?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var applying = false
    var title: String? { choice?.title }

    func reset() {
        pending?.cancel()
        pending = nil
        if choice != nil { choice = nil }
    }

    func changed(in view: PDFView) {
        guard !applying else { return }
        if let selection = view.currentSelection, choice?.matches(selection) == true { return }
        reset()
        guard view.currentSelection != nil else { return }
        // Wait for the selection handles to settle. Copy and Query also flush this wait.
        pending = Task { [weak self, weak view] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let view else { return }
            self?.resolve(in: view)
        }
    }

    func resolve(in view: PDFView, preserveCrossPage: Bool = false) {
        pending?.cancel()
        pending = nil
        guard let document = view.document, document.allowsCopying,
              let current = view.currentSelection else { reset(); return }
        if choice?.matches(current) == true { return }
        choice = nil
        let pages = current.pages
        guard (1...2).contains(pages.count), let page = pages.first, page.document === document,
              let text = page.string, let range = Self.span(current, page, text) else { return }
        let crosses = pages.count == 2
        if crosses {
            let next = pages[1]
            guard next.document === document, document.index(for: next) == document.index(for: page) + 1,
                  let nextText = next.string, let nextRange = Self.span(current, next, nextText),
                  let bounds = Range(nextRange, in: nextText),
                  nextText[..<bounds.lowerBound].allSatisfy(\.isWhitespace) else { return }
        }
        guard let adjusted = Self.endRange(in: text, selected: range, crosses: crosses),
              let ending = page.selection(for: adjusted),
              let original = current.copy() as? PDFSelection else { return }
        let singleWord = !(original.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .contains(where: \.isWhitespace)
        let keepOriginal = crosses ? preserveCrossPage : singleWord
        choice = Choice(original: original, ending: ending, useOriginal: keepOriginal)
        if !keepOriginal { apply(ending, to: view) }
    }

    func toggle(in view: PDFView) {
        guard var value = choice, view.document?.allowsCopying == true,
              let selected = view.currentSelection, value.matches(selected) else { reset(); return }
        value.useOriginal.toggle()
        choice = value
        apply(value.current, to: view)
    }

    private func apply(_ selection: PDFSelection, to view: PDFView) {
        applying = true
        defer { applying = false }
        guard let snapshot = selection.copy() as? PDFSelection else { return }
        view.setCurrentSelection(snapshot, animate: false)
    }

    private static func span(_ selection: PDFSelection, _ page: PDFPage, _ text: String) -> NSRange? {
        let count = selection.numberOfTextRanges(on: page)
        guard count > 0 else { return nil }
        var start: String.Index?
        var end: String.Index?
        for i in 0..<count {
            guard let r = Range(selection.range(at: i, on: page), in: text) else { return nil }
            if let end {
                guard end <= r.lowerBound, text[end..<r.lowerBound].allSatisfy(\.isWhitespace) else { return nil }
            } else { start = r.lowerBound }
            end = r.upperBound
        }
        guard let start, let end, start < end else { return nil }
        return NSRange(start..<end, in: text)
    }

    static func endRange(in text: String, selected: NSRange, crosses: Bool) -> NSRange? {
        guard let r = Range(selected, in: text), !r.isEmpty,
              let last = text.lastIndex(where: { !$0.isWhitespace }),
              r.lowerBound <= last, text[r].contains(where: { !$0.isWhitespace }) else { return nil }
        let end = text.index(after: last)
        if r.upperBound < end {
            // Only complete one missing character, never a separate word or footer.
            guard r.upperBound == last, let previous = text[r].last, !previous.isWhitespace,
                  text[last].isPunctuation || (previous.isLetter && text[last].isLetter) else { return nil }
        } else if !crosses { return nil }
        return NSRange(r.lowerBound..<end, in: text)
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
        if selected.pages.count > 1 {
            return LessonQuery(hint: "已保留跨页文字。请核对接页处，点「预览选文」仅查询这段文字。", draft: raw)
        }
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

private struct SelectionTranslationView: View {
    let selection: QuerySelection
    @State private var provider = "azure"
    @State private var request: UUID?
    @State private var result: String?
    @State private var failure: String?

    var body: some View {
        Section {
            Picker("翻译来源", selection: $provider) {
                Text("Azure").tag("azure")
                Text("有道").tag("youdao")
            }
            .pickerStyle(.segmented)
            .disabled(request != nil)
            .onChange(of: provider) { _, _ in
                result = nil
                failure = nil
            }
            if let result {
                Text(result).textSelection(.enabled).accessibilityIdentifier("selectionTranslation")
            } else if request != nil {
                ProgressView("正在翻译选区…")
            } else {
                if let failure { Text(failure).foregroundStyle(.secondary) }
                Button(failure == nil ? "翻译全文" : "重新翻译") {
                    translate()
                }
                .accessibilityIdentifier("translateSelection")
            }
        } header: {
            Text("选区译文 · " + (provider == "azure" ? "Azure Translator" : "有道翻译"))
        } footer: {
            Text(selection.hasContext ? "点按后将选文和所示上下文发给所选服务，仅显示选文译文。可能消耗额度。" :
                    "点按后仅发送选文，可能消耗额度。")
        }
        .onDisappear { request = nil }
    }

    private func translate() {
        guard request == nil else { return }
        let id = UUID()
        let source = provider
        request = id
        failure = nil
        Task { @MainActor in
            guard request == id else { return }
            do {
                let value = try await CloudTranscription.shared.translateSelection(selection, provider: source)
                guard request == id, source == provider else { return }
                result = value
            } catch {
                guard request == id, source == provider else { return }
                failure = error.localizedDescription
            }
            request = nil
        }
    }
}

struct LessonQueryCard: View {
    let query: LessonQuery
    @Environment(\.dismiss) private var dismiss
    @State private var audio = QueryAudio()
    @Environment(\.scenePhase) private var scenePhase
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
                    QueryAudioSection(text: selection.text, audio: audio)
                    DictionarySections(text: selection.text)
                        .id(selection.text)
                    SelectionTranslationView(selection: selection)
                    Button("手动调整选文") {
                        draft = selection.text
                        audio.stop(clear: true)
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
        .onDisappear { audio.stop(clear: true) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { audio.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            audio.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
            if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                audio.stop()
            }
        }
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
