import SwiftUI
import UIKit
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
    @State private var copied = false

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
                copied = false
            }

            if let result {
                VStack(alignment: .leading, spacing: 10) {
                    Text(result)
                        .font(.body)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("selectionTranslation")
                    HStack {
                        Label("仅目标选区译文", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button {
                            UIPasteboard.general.string = result
                            copied = true
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.5))
                                copied = false
                            }
                        } label: {
                            Label(copied ? "已复制" : "复制译文", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.vertical, 2)
            } else if request != nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在翻译选区…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else {
                if let failure {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text(failure)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                    }
                    .padding(.vertical, 2)
                }
                Button {
                    translate()
                } label: {
                    Label(failure == nil ? "翻译全文" : "重新翻译",
                          systemImage: failure == nil ? "character.bubble" : "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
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
        copied = false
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

private struct LessonQueryAudioSection: View {
    let selection: QuerySelection
    let clip: PodcastClip?
    private var text: String { selection.text }
    let audio: QueryAudio
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var useAlternate = false
    @State private var playingKind: String?

    private var supportsAzure: Bool { QueryAudio.accepts(text) }

    var body: some View {
        let primary = QueryAudio.match(text)
        let alternate = primary.flatMap { QueryAudio.alternate(for: $0) }
        let word = primary?.word ?? text.lowercased().trimmingCharacters(in: .punctuationCharacters)
        let guide = ReadingGuide.recommendation(word: word, before: selection.before, after: selection.after)
        let choices = ReadingGuide.entries[word] ?? []
        let matches = [primary, alternate].compactMap { $0 }
        let kind = playingKind ?? guide?.kind
        let match = kind == nil ? (useAlternate ? (alternate ?? primary) : primary)
            : matches.first { $0.credit.reading == kind }
        let human = match != nil
        let online = supportsAzure
        Section {
            if let clip { podcastRow(clip) }
            if let guide, playingKind == nil || playingKind == guide.kind {
                Text("当前语境建议 · 本地音标\n\(guide.title)")
                    .font(.subheadline)
            }
            humanRow(match, paired: guide != nil && playingKind == nil)
            if choices.count > 1 {
                DisclosureGroup(guide == nil ? "选择读音" : "其他读音（\(choices.count - 1)）") {
                    ForEach(choices.filter { $0.kind != guide?.kind }, id: \.kind) { option in
                        let available = matches.contains { $0.credit.reading == option.kind }
                        Button {
                            if let choice = matches.first(where: { $0.credit.reading == option.kind }) {
                                if audio.active == .human && playingKind != option.kind { audio.stop() }
                                playingKind = option.kind
                                audio.toggle(.human, text: text, human: choice)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(option.title)
                                Text(available ? "点按播放真人美音" : "此读音暂无真人录音")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(!available)
                        .buttonStyle(.plain)
                    }
                }
                .font(.footnote)
            } else if let first = primary?.credit.readingLabel, let second = alternate?.credit.readingLabel {
                Picker("切换真人读音", selection: $useAlternate) {
                    Text(first).tag(false)
                    Text(second).tag(true)
                }
                .onChange(of: useAlternate) { _, _ in
                    if audio.active == .human { audio.stop() }
                }
            }
            if let match {
                DisclosureGroup("录音来源与署名 · Commons") {
                    RecordingAttribution(credit: match.credit)
                }
                .font(.footnote)
            }
            azureRow(available: online)
            if text.contains(where: \.isWhitespace) || !online || !human {
                systemRow
            }
            if human || online || clip != nil {
                rateRow
            }
            if let message = audio.message {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.primary)
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text(clip == nil ? "美式发音" : "原声与美式发音")
        } footer: {
            if clip != nil {
                Text(clip?.usesWordTimes == true ? "按选词起止时间播放，保留自然停顿，不改变课程进度。" : "无可靠词级时间，改播所在完整字幕段，不改变课程进度。")
            }
            Text("系统朗读不跟随倍速。点按 Azure 才发送选文，发出后取消也可能消耗语音额度。成功后可在本次查询内重播。")
        }
        .onChange(of: audio.active) { _, source in
            if source != .human { playingKind = nil }
        }
        .onChange(of: clip) { _, _ in
            if audio.active == .podcast { audio.stop() }
        }
        .onChange(of: selection) { _, _ in
            useAlternate = false
            playingKind = nil
            audio.stop(clear: true)
        }
    }

    private func podcastRow(_ clip: PodcastClip) -> some View {
        let playing = audio.active == .podcast
        let span = clip.usesWordTimes ? "选区原声" : (clip.cueCount == 1 ? "整段回听" : "连续 \(clip.cueCount) 条字幕")
        func stamp(_ value: Double) -> String {
            let ms = Int((value * 1000).rounded())
            return String(format: "%02d:%02d.%03d", ms / 60000, ms / 1000 % 60, ms % 1000)
        }
        let start = stamp(clip.start)
        let end = stamp(clip.end)
        return Button {
            audio.toggle(.podcast, text: text, clip: clip)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: playing ? "stop.circle.fill" : "play.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("播客原声")
                        .font(.subheadline.weight(.semibold))
                    Text("\(span) · \(start)–\(end)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if playing {
                    statusPill(audio.loading ? "定位中" : "播放中", highlighted: true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("queryPodcastClip")
        .accessibilityHint(playing ? "点按停止原声" : "播放\(span)，不改变课程进度")
    }

    private func humanRow(_ match: QueryAudio.Match?, paired: Bool) -> some View {
        let available = match != nil
        let detail: String? = match.flatMap { $0.related ? "相关短语 · \($0.word)" : $0.credit.readingLabel }
        let playing = audio.active == .human
        return Button {
            audio.toggle(.human, text: text, human: match)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: playing ? "stop.circle.fill" : "speaker.wave.2.circle.fill")
                    .font(.title3)
                    .foregroundStyle(available ? Color.accentColor : Color.secondary.opacity(0.45))
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("真人美音")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(available ? Color.primary : Color.secondary)
                    Text(paired ? "Wiktionary / Commons" : (detail.map { $0 + " · Wiktionary / Commons" } ?? "Wiktionary / Commons"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if !available {
                    statusPill("未收录", highlighted: false)
                } else if playing {
                    statusPill("播放中", highlighted: true)
                }
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .accessibilityLabel(Text(["真人美音", detail, "Wiktionary / Commons"].compactMap { $0 }.joined(separator: " · ")))
        .accessibilityValue(available ? (playing ? "正在播放，点按停止" : "") : "未收录")
    }

    private func azureRow(available: Bool) -> some View {
        let active = audio.active == .azure
        let synthesizing = active && audio.loading
        return Button {
            audio.toggle(.azure, text: text)
        } label: {
            HStack(spacing: 12) {
                Group {
                    if synthesizing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: active ? "stop.circle.fill" : "waveform.circle.fill")
                            .font(.title3)
                            .foregroundStyle(available ? Color.accentColor : Color.secondary.opacity(0.45))
                    }
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(synthesizing ? "正在合成 · 点按取消" : "美式合成朗读")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(available ? Color.primary : Color.secondary)
                    Text(available ? "Azure Neural TTS" : "仅支持 100 字符以内的英文及常用标点")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if active && !synthesizing {
                    statusPill("播放中", highlighted: true)
                }
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .accessibilityLabel(synthesizing ? "取消合成 · Azure" : "美式合成朗读 · Azure")
        .accessibilityValue(active ? (synthesizing ? "正在合成" : "正在播放，点按停止") : (available ? "" : "超出合成限制"))
    }

    private var systemRow: some View {
        let playing = audio.active == .system
        return Button {
            audio.toggle(.system, text: text)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: playing ? "stop.circle.fill" : "speaker.wave.1.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("系统朗读")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("en-US · 默认语速")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if playing {
                    statusPill("播放中", highlighted: true)
                }
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("系统朗读 · en-US · 默认语速")
        .accessibilityValue(playing ? "正在播放，点按停止" : "")
    }

    @ViewBuilder
    private var rateRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Menu {
                ForEach(PlaybackRateMenu.supportedRates, id: \.self) { option in
                    Button {
                        audio.rate = option
                    } label: {
                        if audio.rate == option {
                            Label("\(formattedRate(option))×", systemImage: "checkmark")
                        } else {
                            Text("\(formattedRate(option))×")
                        }
                    }
                }
            } label: {
                LabeledContent("发音倍速（独立于课程）", value: "\(formattedRate(audio.rate))×")
            }
            .accessibilityLabel("发音倍速")
            .accessibilityValue("\(formattedRate(audio.rate))倍")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("发音倍速")
                        .font(.footnote.weight(.medium))
                    Spacer(minLength: 8)
                    Text("独立于课程")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    ForEach(PlaybackRateMenu.supportedRates, id: \.self) { option in
                        let selected = audio.rate == option
                        Button {
                            audio.rate = option
                        } label: {
                            Text("\(formattedRate(option))×")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(selected ? Color.accentColor : Color(uiColor: .tertiarySystemFill), in: Capsule())
                                .foregroundStyle(selected ? Color.white : Color.primary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("发音倍速 \(formattedRate(option))倍")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func statusPill(_ title: String, highlighted: Bool) -> some View {
        Text(title)
            .font(.caption.weight(.medium))
            .foregroundStyle(highlighted ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(highlighted ? Color.accentColor.opacity(0.14) : Color(uiColor: .tertiarySystemFill), in: Capsule())
    }

    private func formattedRate(_ value: Float) -> String {
        String(format: "%.3g", Double(value))
    }
}

struct LessonQueryCard: View {
    let query: LessonQuery
    let clip: PodcastClip?
    @Environment(\.dismiss) private var dismiss
    @State private var audio = QueryAudio()
    @Environment(\.scenePhase) private var scenePhase
    @State private var editing = false
    @State private var draft = ""
    @State private var manual: QuerySelection?

    private var activeSelection: QuerySelection? { manual ?? query.selection }

    var body: some View {
        NavigationStack {
            List {
                if !editing, let selection = activeSelection {
                    selectionHeaderSection(selection)
                    if selection.hasContext {
                        contextSection(selection)
                    }
                    LessonQueryAudioSection(selection: selection, clip: manual == nil ? clip : nil, audio: audio)
                    DictionarySections(text: selection.text)
                        .id(selection.text)
                    SelectionTranslationView(selection: selection)
                        .id(selectionIdentity(selection))
                } else {
                    manualInputSections
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("查词与翻译")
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

    private func selectionHeaderSection(_ selection: QuerySelection) -> some View {
        let badge = Label(sourceTitle(selection), systemImage: sourceIcon(selection))
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
        let editButton = Button {
            draft = selection.text
            audio.stop(clear: true)
            editing = true
        } label: {
            Label("手动调整选文", systemImage: "pencil")
                .font(.caption.weight(.medium))
                .fixedSize()
        }
        .buttonStyle(.bordered)
        .controlSize(.small)

        return Section {
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        badge
                        Spacer(minLength: 4)
                        editButton
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        badge
                        editButton
                    }
                }

                Text(selection.text)
                    .font(.title3.weight(.semibold))
                    .textSelection(.enabled)
            }
            .padding(.vertical, 4)

            if selection.original != selection.text {
                DisclosureGroup("原始选文") {
                    Text(selection.original)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .font(.footnote)
            }
        } footer: {
            if manual == nil && !query.hint.isEmpty {
                Text(query.hint)
            } else if !selection.hasContext {
                Text("没有可靠的相邻内容，仅使用选区。")
            }
        }
    }

    private func contextSection(_ selection: QuerySelection) -> some View {
        Section("参考上下文") {
            Text(contextText(for: selection))
                .lineSpacing(3)
                .padding(.vertical, 2)
                .accessibilityLabel(contextAccessibilityLabel(for: selection))
        }
    }

    @ViewBuilder
    private var manualInputSections: some View {
        if !editing && !query.hint.isEmpty {
            Section {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(query.hint)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                }
                .padding(.vertical, 2)
            }
        }
        Section {
            TextField("输入英文单词、短语或句子", text: $draft, axis: .vertical)
                .lineLimit(3...8)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button {
                manual = QuerySelection.manual(draft)
                editing = false
            } label: {
                Text("预览选文")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if editing, activeSelection != nil {
                Button("取消调整", role: .cancel) {
                    editing = false
                }
                .frame(maxWidth: .infinity)
            }
        } header: {
            Text(editing ? "调整选文" : "手动输入")
        } footer: {
            Text(editing ? "手动修改后仅使用输入的文本，不再保留原位置与上下文。" : "支持输入英文单词、短语或句子。")
        }
    }

    private func selectionIdentity(_ selection: QuerySelection) -> String {
        selection.before + "\u{1F}" + selection.text + "\u{1F}" + selection.after
    }

    private func contextText(for selection: QuerySelection) -> AttributedString {
        var result = AttributedString()
        if !selection.before.isEmpty {
            var before = AttributedString(selection.before + leadingGap(after: selection.before))
            before.swiftUI.font = .subheadline
            before.swiftUI.foregroundColor = .secondary
            result.append(before)
        }
        var target = AttributedString(selection.text)
        target.swiftUI.font = .subheadline.weight(.semibold)
        target.swiftUI.foregroundColor = .primary
        target.swiftUI.backgroundColor = Color.accentColor.opacity(0.16)
        result.append(target)
        if !selection.after.isEmpty {
            var after = AttributedString(trailingGap(before: selection.after) + selection.after)
            after.swiftUI.font = .subheadline
            after.swiftUI.foregroundColor = .secondary
            result.append(after)
        }
        return result
    }

    private func contextAccessibilityLabel(for selection: QuerySelection) -> String {
        var parts: [String] = []
        if !selection.before.isEmpty { parts.append("前文：\(selection.before)") }
        parts.append("选文：\(selection.text)")
        if !selection.after.isEmpty { parts.append("后文：\(selection.after)") }
        return parts.joined(separator: "；")
    }

    private func leadingGap(after text: String) -> String {
        guard let last = text.last else { return "" }
        return "([“‘—-".contains(last) ? "" : " "
    }

    private func trailingGap(before text: String) -> String {
        guard let first = text.first else { return "" }
        return ".,!?;:)]”’—-".contains(first) ? "" : " "
    }

    private func sourceIcon(_ selection: QuerySelection) -> String {
        switch selection.source {
        case .transcript: return "captions.bubble"
        case .pdf: return "doc.text"
        case .manual: return "keyboard"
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
