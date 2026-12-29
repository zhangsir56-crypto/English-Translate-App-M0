import SwiftUI
import SwiftData
import UIKit
import AVFoundation
import OSLog
import PDFKit
import UniformTypeIdentifiers

@MainActor
struct LearningView: View {
    @Bindable var lesson: Lesson
    var origin: VocabularySnapshot? = nil
    @State private var originSpans: [VocabularySpan] = []
    @State private var originPage: Int?
    @State private var originHighlights: [PDFSelection] = []
    @State private var dismissedOriginBanner = false
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var playback = Playback()
    @AppStorage("playbackRate") private var savedRate = 1.0
    @State private var document: PDFDocument?
    @State private var reader = 1
    @State private var readers = LessonReaders()
    @State private var query: LessonQuery?
    @State private var blind = false
    @State private var collapsed = false
    @State private var previewPosition: Double?
    @State private var importing = false
    @State private var busy = false
    @State private var attachment = Attachment.pdf
    @State private var captions: [Caption] = []
    @State private var captionVersion = 0
    @State private var vocabularyTranscript: VocabularyTranscript?
    @State private var transcriptLoadVersion = 0
    #if DEBUG
    @State private var paintedCues = "—"
    #endif
    @State private var captionTimingTrace: CaptionTimingTrace?
    @State private var followsCaption = true
    @State private var confirmCloud = false
    @State private var retryForConfirmation: CloudTranscription.RetryOffer?
    @State private var confirmSupplement = false
    @State private var pendingCloudAction: CloudAction?
    @State private var showBinding = false
    @State private var bindingCode = ""
    @State private var cloudBusy = false
    private let cloud = CloudTranscription.shared

    private enum CloudAction {
        case upload(bilingual: Bool)
        case restart(CloudTranscription.RetryOffer, CloudTranscription.RetryProvider)
        case supplement
    }

    private enum Attachment {
        case media, pdf, transcript

        var contentTypes: [UTType] {
            switch self {
            case .media: return [.mp3, .mpeg4Movie]
            case .pdf: return [.pdf]
            case .transcript: return [.json]
            }
        }
    }
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        configuredContent
            .confirmationDialog(retryForConfirmation == nil ? "请选择字幕语言" : "选择重转方式",
                                isPresented: $confirmCloud, titleVisibility: .visible) {
                if let offer = retryForConfirmation {
                    if offer.azureQuotaMs != nil {
                        Button("用 Azure 从头重转") { Task { await runCloud(.restart(offer, .azure)) } }
                    }
                    if offer.youdaoEnabled {
                        Button("用有道整集重转") { Task { await runCloud(.restart(offer, .youdao)) } }
                    }
                } else if supportsCloudDuration {
                    if lesson.cloudMediaSHA256 != nil {
                        Button("继续上传") { Task { await runCloud(.upload(bilingual: lesson.cloudBilingual == true)) } }
                    } else {
                        Button("仅英文（默认）") { Task { await runCloud(.upload(bilingual: false)) } }
                        Button("英文＋中文") { Task { await runCloud(.upload(bilingual: true)) } }
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                if let offer = retryForConfirmation {
                    Text(retrySummary(offer))
                } else if supportsCloudDuration {
                    Text("音频将上传到学习后端，由 Azure Speech 处理。预计用量 \(LessonProgressSlider.clockTime(ceil(lesson.duration)))。选择双语时，整集英文字幕还会发给 Azure Translator。可允许通知，在锁屏时收到完成提醒。")
                } else {
                    Text("直接云转写限 15 分钟。超长音频仍可在本地播放。")
                }
            }
            .confirmationDialog("为现有英文字幕补译中文？", isPresented: $confirmSupplement, titleVisibility: .visible) {
                Button("补译中文") { Task { await runCloud(.supplement) } }
                Button("取消", role: .cancel) {}
            } message: {
                Text("现有英文字幕将发送到 Azure Translator，时间轴保持原样。")
            }
            .alert("绑定转写设备", isPresented: $showBinding) {
                TextField("一次性绑定码", text: $bindingCode)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("绑定并继续") {
                    let code = bindingCode
                    bindingCode = ""
                    if let action = pendingCloudAction {
                        pendingCloudAction = nil
                        Task { await runCloud(action, code: code) }
                    }
                }
                Button("取消", role: .cancel) {
                    bindingCode = ""
                    pendingCloudAction = nil
                }
            } message: {
                Text("输入管理员发给你的一次性绑定码。")
            }
            .background { attachmentImporter }
            .sheet(item: $query, onDismiss: closeQuery) { item in
                LessonQueryCard(query: item, clip: podcastClip(for: item),
                                lessonID: lesson.id, lessonTitle: lesson.title)
            }
            .alert("操作未完成", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("好") { error = nil }
            } message: { Text(error ?? "") }
    }

    @State private var lastSavedPosition = 0.0

    private var configuredContent: some View {
        mainContent
            .navigationTitle(lesson.title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(busy)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if lesson.mediaPath != nil {
                        Button {
                            blind.toggle()
                        } label: {
                            Image(systemName: blind ? "headphones.circle.fill" : "headphones")
                        }
                        .accessibilityLabel("盲听")
                        .accessibilityValue(blind ? "已开启" : "已关闭")
                        .accessibilityAddTraits(blind ? .isSelected : [])
                        .tint(blind ? AppTheme.primary : AppTheme.textPrimary)
                    }
                    Menu {
                        if lesson.mediaPath == nil {
                            Button("关联 MP3 / MP4") { attachment = .media; importing = true }
                        } else {
                            if lesson.transcriptData == nil &&
                                (lesson.cloudMediaSHA256 == nil || cloud.retryable.contains(lesson.id)) {
                                Button(lesson.cloudMediaSHA256 == nil ? "上传并转写…" : "继续上传…") {
                                    retryForConfirmation = nil
                                    confirmCloud = true
                                }.disabled(cloudBusy)
                            }
                            if lesson.transcriptData == nil, let offer = cloud.retryOffers[lesson.id] {
                                Button("选择重转方式…") {
                                    retryForConfirmation = offer
                                    confirmCloud = true
                                }.disabled(cloudBusy)
                            }
                            if lesson.cloudMediaSHA256 == nil, !captions.isEmpty,
                               captions.allSatisfy({ $0.translation == nil }) {
                                Button("为英文字幕补译中文…") { confirmSupplement = true }.disabled(cloudBusy)
                            }
                            Button(lesson.transcriptData == nil ? "导入字幕" : "替换字幕") {
                                attachment = .transcript
                                importing = true
                            }
                            #if DEBUG
                            if !captions.isEmpty {
                                Button("复制字幕时间（诊断）") {
                                    UIPasteboard.general.string = Timeline.timingReport(captions)
                                }
                                captionTimingAction
                            }
                            #endif
                        }
                        Button(lesson.pdfPath == nil ? "关联 PDF" : "替换 PDF") { triggerPDFImport() }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .tint(AppTheme.primary)
                    .accessibilityLabel("关联文件")
                    .disabled(busy)
                }
            }
            .task {
                guard !loaded else { return }
                loaded = true
                playback.setRate(Float(savedRate))
                if let path = lesson.mediaPath {
                    playback.load(LessonFiles.url(path), duration: lesson.duration)
                    playback.setTitle(lesson.title)
                    playback.seek(to: lesson.position)
                }
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-M2DragProbe"), lesson.transcriptData == nil {
                    let fixture = URL.documentsDirectory.appendingPathComponent("M2DragCaptions.json")
                    importTranscript(fixture)
                }
                #endif
                if let path = lesson.pdfPath {
                    document = PDFDocument(url: LessonFiles.url(path))
                    if document == nil { error = "无法打开已保存的 PDF。" }
                }
                if let origin, let source = origin.source, case let .pdf(_, spans) = source.location {
                    if source.availability(lessonID: lesson.id, pdf: lesson.pdfFingerprint) == .available,
                       let document, let first = spans.first, (0..<document.pageCount).contains(first.index) {
                        originPage = first.index
                        originHighlights = LessonPDFReader.highlights(for: spans, in: document, expected: origin.item.original)
                        if originHighlights.isEmpty { error = "已打开收藏页，无法核对选文位置。" }
                    } else {
                        error = "原 PDF 页面已不可用。"
                    }
                    reader = 1
                    readSavedTranscript(selectReader: false)
                } else {
                    readSavedTranscript(selectReader: true)
                }
            }
            .onChange(of: lesson.transcriptData) { _, _ in
                captionTimingTrace = nil
                readSavedTranscript(selectReader: false)
            }
            .onChange(of: playback.position) { _, value in
                lesson.position = value
                if abs(value - lastSavedPosition) >= 1 || !playback.isPlaying {
                    persist()
                    lastSavedPosition = value
                }
            }
            .onChange(of: playback.isPlaying) { _, playing in
                if playing && query != nil { playback.pause() }
                if !playing {
                    lesson.position = playback.position
                    persist()
                    lastSavedPosition = playback.position
                }
            }
            .onChange(of: playback.rate) { _, value in
                savedRate = Double(value)
            }
            .onChange(of: playback.error) { _, value in
                if let value { error = value; playback.error = nil }
            }
            .onChange(of: scenePhase) { _, value in if value != .active { persist() } }
            .onDisappear { persist(); playback.pause() }
    }

    private var readerControls: some View {
        HStack(spacing: 10) {
            Picker("阅读内容", selection: $reader) {
                Text("转写").tag(0)
                Text("PDF").tag(1)
            }
            .pickerStyle(.segmented)

            Button { openQuery() } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 34, height: 34)
                    .background(AppTheme.primaryGradient, in: Circle())
                    .shadow(color: AppTheme.primaryShadow, radius: 6, y: 2)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("查询")
            .accessibilityIdentifier("lessonQuery")
            .accessibilityHint("长按选择英文后查询，未选文时可手动输入")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .onReceive(NotificationCenter.default.publisher(for: .PDFViewSelectionChanged)) { note in
            guard reader == 1, let view = readers.pdf, (note.object as? PDFView) === view else { return }
            if (view as? LessonPDFReader.RestoringPDFView)?.selectionScroll.selectionChanged() != true {
                readers.pageEnd.changed(in: view)
            }
        }
    }

    private func originContextBanner(_ snapshot: VocabularySnapshot) -> some View {
        let highlighted = !originSpans.isEmpty || !originHighlights.isEmpty
        return HStack(spacing: 10) {
            Image(systemName: "bookmark.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.primary)
                .frame(width: 28, height: 28)
                .background(AppTheme.primarySoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(snapshot.item.original)
                        .font(.subheadline.weight(.semibold))
                        .fontDesign(.rounded)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    if highlighted {
                        AppTheme.statusPill("已标记选文", foreground: AppTheme.secondary, background: AppTheme.secondarySoft)
                            .fixedSize()
                    }
                }
                Text(snapshot.position)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                dismissedOriginBanner = true
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起收藏来源提示")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AppTheme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppTheme.border, lineWidth: 0.75)
        )
    }

    private func pdfPageEndBar(title: String) -> some View {
        let status: String
        switch title {
        case "保留跨页": status = "已调整至页尾"
        case "恢复原选区": status = "已补全至页尾"
        default: status = "已保留原选区"
        }
        return HStack(spacing: 8) {
            Image(systemName: "text.viewfinder")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(status)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            Button {
                if let view = readers.pdf { readers.pageEnd.toggle(in: view) }
            } label: {
                Text(title)
                    .font(.footnote.weight(.medium))
                    .fixedSize()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(minHeight: 36)
            .accessibilityIdentifier("pdfPageEndToggle")

            Button {
                if let view = readers.pdf, view.document?.allowsCopying == true { view.copy(nil) }
            } label: {
                Label("复制", systemImage: "doc.on.doc")
                    .font(.footnote.weight(.medium))
                    .fixedSize()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(minHeight: 36)
            .accessibilityLabel("复制选文")
            .accessibilityIdentifier("pdfPageEndCopy")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppTheme.border, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
    }

    private func podcastClip(for item: LessonQuery) -> PodcastClip? {
        guard let selection = item.selection, let path = lesson.mediaPath else { return nil }
        return PodcastClip(selection: selection, lessonID: lesson.id, version: captionVersion,
                           captions: captions, media: LessonFiles.url(path), duration: lesson.duration)
    }

    private func openQuery(_ menuRange: NSRange? = nil) {
        guard !blind, query == nil else { return }
        playback.setQueryPresented(true)
        if reader == 1, let view = readers.pdf { readers.pageEnd.resolve(in: view) }
        if reader == 0 {
            guard let view = readers.transcript,
                  let coordinator = view.delegate as? CaptionReader.Coordinator else {
                query = LessonQuery(hint: "暂无可选字幕，可手动输入英文。")
                return
            }
            let range = menuRange ?? view.selectedRange
            let selection = coordinator.query(range, lessonID: lesson.id, version: captionVersion)
            query = LessonQuery(selection: selection, hint: selection == nil ? "请长按选取英文字幕，或在此手动输入。" : "",
                                transcript: vocabularyTranscript)
        } else if let document, let view = readers.pdf, view.document === document,
                  let selected = view.currentSelection, let fingerprint = lesson.pdfFingerprint {
            query = LessonQuery.pdf(selected, document: document, lessonID: lesson.id, fingerprint: fingerprint, readers: readers)
        } else {
            query = LessonQuery(hint: "长按 PDF 选取文字后点查询。扫描件或受保护页面可改用转写或手动输入。")
        }
    }

    private func closeQuery() {
        playback.setQueryPresented(false)
        if reader == 0, let view = readers.transcript, view.selectedRange.length > 0 {
            view.selectedRange = NSRange(location: view.selectedRange.location, length: 0)
        }
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            if lesson.mediaPath != nil, lesson.hasVideo, !collapsed {
                VideoSurface(player: playback.player)
                    .frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
            }
            ZStack {
                VStack(spacing: 10) {
                    readerControls
                    if let origin, !dismissedOriginBanner {
                        originContextBanner(origin)
                            .padding(.horizontal, 16)
                    }

                    ZStack(alignment: .top) {
                        if let document {
                            LessonPDFReader(document: document, initialPage: originPage ?? lesson.pdfPage,
                                            readers: readers, highlights: originHighlights) { page in
                                originPage = nil
                                lesson.pdfPage = page
                                persist()
                            }
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("lessonPDF")
                            .accessibilityValue(String(originPage ?? lesson.pdfPage))
                            .opacity(reader == 1 ? 1 : 0)
                            .allowsHitTesting(reader == 1)
                            .accessibilityHidden(reader != 1)
                        } else if reader == 1 {
                            pdfEmptyState
                        }
                        if reader == 1, document != nil, let title = readers.pageEnd.title {
                            pdfPageEndBar(title: title)
                                .padding(.horizontal, 16)
                                .padding(.top, 8)
                        }
                        if reader == 0 {
                            transcriptReader
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .opacity(blind ? 0 : 1)
                .allowsHitTesting(!blind)
                .accessibilityHidden(blind)

                if blind {
                    blindPlaceholder
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let message = cloud.messages[lesson.id] {
                cloudStatusBanner(message)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
            }

            if lesson.mediaPath != nil {
                playbackCard
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
            }
        }
        .background(AppTheme.canvas)
        .overlay {
            if busy {
                ProgressView("正在导入文件…")
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
            }
        }
    }

    private var attachmentImporter: some View {
        Color.clear
            .fileImporter(isPresented: $importing, allowedContentTypes: attachment.contentTypes) { result in
                handleImportResult(result)
            }
    }

    private func triggerPDFImport() {
        attachment = .pdf
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-M1PDFFixture") {
            attachFile(URL.documentsDirectory.appendingPathComponent("010 - Driving Sales.pdf"))
            return
        }
        #endif
        importing = true
    }

    private func handleImportResult(_ result: Result<URL, Error>) {
        if ProcessInfo.processInfo.arguments.contains("-M1PDFDiagnostic") {
            let log = Logger(subsystem: "local.englishlearning.M0Probe", category: "PDFDiagnostic")
            switch result {
            case .success: log.notice("fileImporter success")
            case .failure: log.notice("fileImporter failure")
            }
        }
        switch result {
        case .failure(let failure): error = failure.localizedDescription
        case .success(let source):
            if attachment == .transcript { importTranscript(source) }
            else { attachFile(source) }
        }
    }

    #if DEBUG
    private var captionTimingAction: some View {
        Button(captionTimingTrace == nil ? "开始记录高亮延迟（诊断）" : "复制高亮延迟并停止（诊断）") {
            if let captionTimingTrace {
                UIPasteboard.general.string = captionTimingTrace.report
                self.captionTimingTrace = nil
            } else {
                captionTimingTrace = CaptionTimingTrace(readPosition: playback.captionTimingPosition)
            }
        }
    }
    #endif

    private var pdfEmptyState: some View {
        ContentUnavailableView {
            Label("尚未关联 PDF", systemImage: "doc.text")
        } description: {
            Text("关联教材 PDF 后可边听边翻页阅读。")
        } actions: {
            Button("选择 PDF 文件") {
                attachment = .pdf
                importing = true
            }
            .buttonStyle(.borderedProminent)
            .disabled(busy)
        }
    }

    private var blindPlaceholder: some View {
        VStack(spacing: 12) {
            Image(systemName: "headphones")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("盲听中")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
            Text("已隐藏转写与 PDF，可专注听力")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var transcriptReader: some View {
        if captions.isEmpty {
            if lesson.mediaPath == nil {
                ContentUnavailableView {
                    Label("尚未关联音频或视频", systemImage: "waveform")
                } description: {
                    Text("先关联 MP3 或 MP4，再导入已保存的字幕。")
                } actions: {
                    Button("选择 MP3 / MP4") {
                        attachment = .media
                        importing = true
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy)
                }
            } else {
                ContentUnavailableView {
                    Label("暂无字幕", systemImage: "captions.bubble")
                } description: {
                    Text("导入已保存的字幕 JSON 后可跟随高亮与点句跳转。")
                } actions: {
                    Button("导入字幕文件") {
                        attachment = .transcript
                        importing = true
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy)
                }
            }
        } else {
            let expected = Timeline.activeIndex(at: playback.position, captions: captions, duration: lesson.duration)
            let active = previewPosition.map {
                Timeline.activeIndex(at: $0, captions: captions, duration: lesson.duration)
            } ?? expected
            VStack(spacing: 8) {
                #if DEBUG
                HStack(spacing: 6) {
                    Image(systemName: "text.alignleft")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("应在第 \(expected.map { String($0 + 1) } ?? "—") 句 · 已着色 \(paintedCues)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("captionDiagnostics")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 16)
                #endif

                ZStack(alignment: .bottom) {
                    CaptionReader(
                        captions: captions, active: active, captionVersion: captionVersion,
                        originSpans: originSpans,
                        previewing: previewPosition != nil, followsPlayback: followsCaption && !blind,
                        timing: scenePhase == .active ? captionTimingTrace : nil,
                        sampledPosition: playback.position,
                        seekVersion: playback.seekVersion,
                        onManualScroll: { followsCaption = false }, readers: readers,
                        onLookup: { range in openQuery(range) },
                        onPainted: captionPaintedHandler, onSeek: { time in
                            followsCaption = true
                            playback.seek(to: time)
                        }
                    )
                    if !followsCaption, active != nil {
                        Button {
                            followsCaption = true
                        } label: {
                            Label("回到当前句", systemImage: "location.fill")
                                .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                        .padding(.bottom, 12)
                    }
                }
            }
        }
    }

    private var playbackCard: some View {
        VStack(spacing: 10) {
            VStack(spacing: 4) {
                LessonProgressSlider(position: playback.position, duration: lesson.duration, preview: $previewPosition) { target in
                    followsCaption = true
                    playback.seek(to: target)
                }
                .frame(height: 32)

                ZStack {
                    Text(LessonProgressSlider.timeLabel(position: playback.position, duration: lesson.duration, preview: previewPosition))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.clear)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("playbackPosition")
                    HStack {
                        if let previewPosition {
                            Text("拖动到 \(LessonProgressSlider.clockTime(previewPosition))")
                                .fontWeight(.medium)
                                .foregroundStyle(AppTheme.primary)
                                .accessibilityHidden(true)
                        } else {
                            Text(LessonProgressSlider.clockTime(playback.position))
                                .foregroundStyle(AppTheme.textSecondary)
                                .accessibilityHidden(true)
                        }
                        Spacer()
                        Text(LessonProgressSlider.clockTime(lesson.duration))
                            .foregroundStyle(AppTheme.textSecondary)
                            .accessibilityHidden(true)
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .accessibilityHidden(true)
                }
            }

            HStack(spacing: 8) {
                PlaybackRateMenu(rate: playback.rate) { rate in
                    playback.setRate(rate)
                }
                .equatable()
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 18) {
                    Button {
                        playback.seek(to: playback.position - 15)
                    } label: {
                        Image(systemName: "gobackward.15")
                            .font(.system(size: 22, weight: .regular))
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("后退15秒")
                    .tint(AppTheme.textPrimary)

                    Button {
                        playback.toggle()
                    } label: {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(Color.white)
                            .frame(width: 46, height: 46)
                            .background(AppTheme.primaryGradient, in: Circle())
                            .shadow(color: AppTheme.primaryShadow, radius: 10, y: 4)
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .accessibilityLabel(playback.isPlaying ? "暂停" : "播放")

                    Button {
                        playback.seek(to: playback.position + 15)
                    } label: {
                        Image(systemName: "goforward.15")
                            .font(.system(size: 22, weight: .regular))
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("前进15秒")
                    .tint(AppTheme.textPrimary)
                }
                .fixedSize()

                trailingControlSlot
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(AppTheme.card, in: RoundedRectangle(cornerRadius: AppTheme.Radius.largeCard, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.Radius.largeCard, style: .continuous)
                .strokeBorder(AppTheme.border, lineWidth: 0.75)
        )
        .shadow(color: AppTheme.primaryShadow.opacity(0.35), radius: 12, y: 5)
    }

    @ViewBuilder
    private var trailingControlSlot: some View {
        if lesson.hasVideo {
            Button {
                withAnimation(.snappy(duration: 0.2)) { collapsed.toggle() }
            } label: {
                Image(systemName: collapsed ? "video" : "video.slash")
                    .font(.body)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(collapsed ? "展开视频" : "收起视频")
            .tint(.secondary)
        } else {
            Color.clear
                .frame(width: 44, height: 1)
                .accessibilityHidden(true)
        }
    }

    private var captionPaintedHandler: ((String) -> Void)? {
        #if DEBUG
        { paintedCues = $0 }
        #else
        nil
        #endif
    }

    private var supportsCloudDuration: Bool {
        lesson.duration.isFinite && lesson.duration > 0 && lesson.duration <= 900
    }

    private func retrySummary(_ offer: CloudTranscription.RetryOffer) -> String {
        let duration = LessonProgressSlider.clockTime(ceil(Double(offer.durationMs) / 1000))
        var summary = "将从 0:00 重送整段音频，预计新增转写用量 \(duration)。"
        if let quota = offer.azureQuotaMs {
            let used = LessonProgressSlider.clockTime(ceil(Double(offer.azureUsedMs) / 1000))
            let allowance = LessonProgressSlider.clockTime(Double(quota) / 1000)
            summary += "本后端本月已预留 Azure \(used) / \(allowance)。"
        }
        if offer.youdaoEnabled { summary += "选择有道时按账户计费。" }
        return summary
    }

    @MainActor
    private func runCloud(_ action: CloudAction, code: String? = nil) async {
        guard !cloudBusy else { return }
        cloudBusy = true
        defer { cloudBusy = false }
        do {
            if let code { try await cloud.bind(code) }
            guard try cloud.credential() != nil else {
                pendingCloudAction = action
                showBinding = true
                return
            }
            switch action {
            case .upload(let bilingual):
                await TranscriptionNotifications.shared.refreshRegistration(askPermission: true)
                try await cloud.start(lesson, in: context, bilingual: bilingual)
            case .restart(let offer, let provider):
                try cloud.restart(lesson, in: context, offer: offer, provider: provider)
            case .supplement: try await cloud.supplement(lesson, in: context)
            }
        } catch { self.error = error.localizedDescription }
    }

    @ViewBuilder
    private func cloudStatusBanner(_ message: String) -> some View {
        let retryOffer = lesson.transcriptData == nil ? cloud.retryOffers[lesson.id] : nil
        let canContinueUpload = lesson.transcriptData == nil && cloud.retryable.contains(lesson.id)
        let isProcessing = lesson.cloudMediaSHA256 != nil && [
            "等待系统上传", "等待系统上传整段音频", "正在等待上传完成", "正在上传整段音频",
            "云端排队中", "Azure 英文转写中", "有道整集转写中"
        ].contains(message)
        let isDone = message.hasSuffix("已保存") || message.hasPrefix("英文已保存，")

        HStack(spacing: 8) {
            if isProcessing {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: isDone ? "checkmark.circle.fill" : (retryOffer != nil || canContinueUpload ? "exclamationmark.triangle.fill" : "info.circle"))
                    .font(.footnote)
                    .foregroundStyle(isDone ? .green : (retryOffer != nil || canContinueUpload ? .orange : .secondary))
            }
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if let retryOffer {
                Button("选择重转") {
                    retryForConfirmation = retryOffer
                    confirmCloud = true
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(cloudBusy)
            } else if canContinueUpload {
                Button("继续上传") {
                    retryForConfirmation = nil
                    confirmCloud = true
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(cloudBusy)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func readSavedTranscript(selectReader: Bool) {
        transcriptLoadVersion += 1
        let loadVersion = transcriptLoadVersion
        originSpans = []
        guard let data = lesson.transcriptData, let fingerprint = lesson.mediaFingerprint else {
            captions = []
            vocabularyTranscript = nil
            captionVersion += 1
            return
        }
        let duration = lesson.duration
        let readerAtLoad = reader
        let lessonID = lesson.id
        let taskID = lesson.lastCloudTaskID
        let version = captionVersion + 1
        Task { @MainActor in
            do {
                let (decoded, snapshot) = try await Task.detached(priority: .userInitiated) {
                    let rows = try SavedTranscript.decode(data, fingerprint: fingerprint, duration: duration)
                    let snapshot = VocabularyTranscript(lessonID: lessonID, displayVersion: version,
                                                        mediaFingerprint: fingerprint, taskID: taskID, captions: rows)
                    return (rows, snapshot)
                }.value
                guard loadVersion == transcriptLoadVersion, lesson.transcriptData == data else { return }
                captions = decoded
                vocabularyTranscript = snapshot
                captionVersion = version
                if selectReader && reader == readerAtLoad {
                    if let origin, let source = origin.source, case .transcript = source.location {
                        guard let snapshot, source.lessonID == lesson.id,
                              let spans = source.captionSpans(in: decoded, transcript: snapshot,
                                                             expected: origin.item.normalized) else {
                            error = "字幕已变化，无法定位收藏的原句。"
                            return
                        }
                        originSpans = spans
                        followsCaption = false
                    }
                    reader = 0
                }
            } catch {
                guard loadVersion == transcriptLoadVersion else { return }
                self.error = error.localizedDescription
            }
        }
    }

    private func persist() {
        do { try context.save() }
        catch { self.error = "进度保存失败：\(error.localizedDescription)" }
    }

    private func importTranscript(_ source: URL) {
        guard let fingerprint = lesson.mediaFingerprint else { return }
        let duration = lesson.duration
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    let access = source.startAccessingSecurityScopedResource()
                    defer { if access { source.stopAccessingSecurityScopedResource() } }
                    let file = try FileHandle(forReadingFrom: source)
                    defer { try? file.close() }
                    let data = try file.read(upToCount: SavedTranscript.maximumBytes + 1) ?? Data()
                    _ = try SavedTranscript.decode(data, fingerprint: fingerprint, duration: duration)
                    return data
                }.value
                lesson.transcriptData = data
                do { try context.save() }
                catch { context.rollback(); throw error }
                // The transcriptData observer installs captions and their source snapshot together.
                followsCaption = true
                reader = 0
            } catch { self.error = "字幕未导入：\(error.localizedDescription)" }
        }
    }

    private func attachFile(_ source: URL) {
        busy = true
        let isMedia = attachment == .media
        Task { @MainActor in
            defer { busy = false }
            var pending: URL?
            do {
                let imported = try await ImportFile.copy(source, media: isMedia, persistent: true)
                pending = imported.url
                let fingerprint = try await Task.detached { try LessonFiles.fingerprint(imported.url) }.value
                if isMedia {
                    let fingerprintToFind = fingerprint
                    let existing = try context.fetch(FetchDescriptor<Lesson>(predicate: #Predicate { $0.mediaFingerprint == fingerprintToFind }))
                    guard existing.isEmpty else {
                        throw NSError(domain: "LessonImport", code: 1, userInfo: [NSLocalizedDescriptionKey: "该媒体已在课程库中，请打开已有课程。"])
                    }
                    lesson.mediaPath = imported.url.lastPathComponent
                    lesson.mediaFingerprint = fingerprint
                    lesson.duration = imported.duration ?? 0
                    lesson.hasVideo = imported.hasVideo
                    lesson.position = 0
                    try context.save()
                    pending = nil
                    playback.load(imported.url, duration: lesson.duration)
                    playback.setTitle(lesson.title)
                    return
                }
                guard let pdf = PDFDocument(url: imported.url) else { throw CocoaError(.fileReadCorruptFile) }
                let old = lesson.pdfPath
                lesson.pdfPath = imported.url.lastPathComponent
                lesson.pdfFingerprint = fingerprint
                lesson.pdfPage = 0
                try context.save()
                pending = nil
                if ProcessInfo.processInfo.arguments.contains("-M1PDFDiagnostic") {
                    Logger(subsystem: "local.englishlearning.M0Probe", category: "PDFDiagnostic").notice("PDF parsed and association saved")
                }
                originPage = nil
                originHighlights = []
                document = pdf
                reader = 1
                if let old { try FileManager.default.removeItem(at: LessonFiles.url(old)) }
            } catch {
                if pending != nil { context.rollback() }
                if let pending { try? FileManager.default.removeItem(at: pending) }
                self.error = "文件操作未全部完成：\(error.localizedDescription)"
            }
        }
    }
}

struct LessonPDFReader: UIViewRepresentable {
    let document: PDFDocument
    let initialPage: Int
    let readers: LessonReaders
    var highlights: [PDFSelection] = []
    let onPage: (Int) -> Void

    static func highlights(for spans: [VocabularySpan], in document: PDFDocument, expected: String) -> [PDFSelection] {
        guard document.allowsCopying else { return [] }
        var selections: [PDFSelection] = []
        for span in spans {
            guard (0..<document.pageCount).contains(span.index),
                  let page = document.page(at: span.index), let text = page.string,
                  let range = span.checkedRange(in: text), NSMaxRange(range) <= page.numberOfCharacters,
                  let selection = page.selection(for: range) else { return [] }
            selection.color = AppTheme.highlightUIColor
            selections.append(selection)
        }
        // PDFKit may insert whitespace between separate page selections.
        let actual = selections.compactMap { $0.string }.joined()
        guard !actual.isEmpty, actual.filter({ !$0.isWhitespace }) == expected.filter({ !$0.isWhitespace }) else {
            return []
        }
        return selections
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPage: onPage) }
    func makeUIView(context: Context) -> PDFView {
        let view = RestoringPDFView()
        readers.pdf = view
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.pageEnd = readers.pageEnd
        view.selectionScroll.cancelsTouchesInView = false
        view.selectionScroll.delaysTouchesEnded = false
        view.addGestureRecognizer(view.selectionScroll)
        view.onReadyToRestore = { [weak coordinator = context.coordinator] pdfView in
            coordinator?.restorePendingPage(in: pdfView)
        }
        context.coordinator.load(document: document, initialPage: initialPage, in: view, highlights: highlights)
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.changed(_:)), name: .PDFViewPageChanged, object: view)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.onPage = onPage
        if view.document !== document {
            readers.pageEnd.reset()
            context.coordinator.load(document: document, initialPage: initialPage, in: view, highlights: highlights)
        } else {
            context.coordinator.restorePendingPage(in: view)
        }
    }

    // Observe the native PDFKit drag without recognizing or taking over its touches.
    @MainActor
    final class SelectionScroll: UIGestureRecognizer {
        private var finger: UITouch?
        private var origin = CGPoint.zero
        private var point = CGPoint.zero
        private var selectionMoved = false
        private var scrolled = false
        private var loop: Task<Void, Never>?
        private var pdf: RestoringPDFView? { view as? RestoringPDFView }

        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard finger == nil, touches.count == 1, let touch = touches.first,
                  let pdf, pdf.document?.allowsCopying == true else { state = .failed; return }
            finger = touch
            origin = touch.location(in: pdf)
            point = origin
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let finger, touches.contains(finger), let pdf else { return }
            point = finger.location(in: pdf)
            // At the last visible glyph PDFKit may have no new range to report until we scroll.
            if !selectionMoved, point.y - origin.y > 8, let selection = pdf.currentSelection,
               let page = selection.pages.last {
                let count = selection.numberOfTextRanges(on: page)
                if count > 0 {
                    let tail = selection.range(at: count - 1, on: page)
                    if tail.location != NSNotFound, tail.length > 0, NSMaxRange(tail) <= page.numberOfCharacters {
                        let glyph = pdf.convert(page.characterBounds(at: NSMaxRange(tail) - 1), from: page)
                        if glyph.insetBy(dx: -22, dy: -28).contains(origin) { selectionMoved = true }
                    }
                }
            }
            updateLoop()
        }

        func selectionChanged() -> Bool {
            guard finger != nil, let pdf else { return false }
            guard pdf.currentSelection != nil else {
                loop?.cancel()
                loop = nil
                selectionMoved = false
                scrolled = false
                return false
            }
            if !selectionMoved { pdf.pageEnd?.reset() }
            selectionMoved = true
            updateLoop()
            return true
        }

        static func step(height: CGFloat, y: CGFloat, travel: CGFloat) -> CGFloat {
            guard height > 0, travel > 8 else { return 0 }
            let band = min(56, height / 4)
            let depth = min(1, max(0, (y - height + band) / band))
            return depth * 12
        }

        private func updateLoop() {
            guard selectionMoved, loop == nil, let pdf, pdf.currentSelection != nil,
                  Self.step(height: pdf.bounds.height, y: point.y, travel: point.y - origin.y) > 0 else { return }
            loop = Task { [weak self] in
                repeat {
                    try? await Task.sleep(for: .milliseconds(40))
                    guard !Task.isCancelled else { return }
                } while self?.advance() == true
                self?.loop = nil
            }
        }

        private func advance() -> Bool {
            guard let pdf, pdf.window != nil, pdf.alpha > 0, pdf.isUserInteractionEnabled,
                  UIApplication.shared.applicationState == .active,
                  let document = pdf.document, document.allowsCopying,
                  let selected = pdf.currentSelection, let first = selected.pages.first,
                  selected.numberOfTextRanges(on: first) > 0 else { return false }
            let amount = Self.step(height: pdf.bounds.height, y: point.y, travel: point.y - origin.y)
            guard amount > 0 else { return false }
            var ancestor = pdf.documentView?.superview
            while let node = ancestor, node !== pdf, !(node is UIScrollView) { ancestor = node.superview }
            guard let scroll = ancestor as? UIScrollView, !scroll.isZooming, !scroll.isDragging else { return false }
            let limit = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
            let y = min(limit, scroll.contentOffset.y + amount)
            guard y > scroll.contentOffset.y else { return false }
            let start = selected.range(at: 0, on: first).location
            guard start >= 0, start < first.numberOfCharacters else { return false }
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: y), animated: false)
            scrolled = true
            let tip = CGPoint(x: min(max(point.x, 0), pdf.bounds.width), y: min(point.y, pdf.bounds.height - 1))
            guard let last = pdf.page(for: tip, nearest: false), last.numberOfCharacters > 0 else { return true }
            let end = last.characterIndex(at: pdf.convert(tip, to: last))
            guard end >= 0, end < last.numberOfCharacters,
                  (first === last ? end >= start : document.index(for: last) > document.index(for: first)),
                  let extended = document.selection(from: first, atCharacterIndex: start, to: last, atCharacterIndex: end)
            else { return true }
            if selected.pages.last === last {
                let count = selected.numberOfTextRanges(on: last)
                if count > 0, NSMaxRange(selected.range(at: count - 1, on: last)) == end + 1 { return true }
            }
            pdf.setCurrentSelection(extended, animate: false)
            return true
        }

        private func finish() {
            loop?.cancel()
            loop = nil
            finger = nil
            let moved = selectionMoved
            let keep = scrolled
            selectionMoved = false
            scrolled = false
            guard moved, let pdf else { return }
            if keep {
                pdf.pageEnd?.resolve(in: pdf, preserveCrossPage: true)
            } else {
                pdf.pageEnd?.changed(in: pdf)
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            finish()
            state = .failed
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            finish()
            state = .failed
        }

        override func reset() {
            finish()
            super.reset()
        }
    }

    final class RestoringPDFView: PDFView {
        let selectionScroll = SelectionScroll(target: nil, action: nil)
        var onReadyToRestore: ((PDFView) -> Void)?
        weak var pageEnd: PDFPageEnd?

        override func copy(_ sender: Any?) {
            guard document?.allowsCopying == true else { return }
            pageEnd?.resolve(in: self)
            super.copy(sender)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if !bounds.isEmpty {
                onReadyToRestore?(self)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var onPage: (Int) -> Void
        private var pendingInitialPage: Int?
        private var pendingMark: PDFSelection?
        private var restoring = false
        private var restoreGeneration = 0

        init(onPage: @escaping (Int) -> Void) { self.onPage = onPage }

        func load(document: PDFDocument, initialPage: Int, in view: PDFView,
                  highlights: [PDFSelection] = []) {
            let clamped = document.pageCount > 0 ? min(max(initialPage, 0), document.pageCount - 1) : 0
            pendingInitialPage = clamped
            restoreGeneration += 1
            restoring = true
            view.document = document
            pendingMark = highlights.first
            view.highlightedSelections = highlights
            if !view.bounds.isEmpty {
                applyPendingPage(in: view)
            } else {
                restoring = false
            }
        }

        func restorePendingPage(in view: PDFView) {
            guard pendingInitialPage != nil, !view.bounds.isEmpty else { return }
            applyPendingPage(in: view)
        }

        private func applyPendingPage(in view: PDFView) {
            guard let target = pendingInitialPage,
                  let document = view.document,
                  let page = document.page(at: target) else { return }
            pendingInitialPage = nil
            restoreGeneration += 1
            let generation = restoreGeneration
            restoring = true
            view.go(to: page)
            Task { @MainActor [weak self, weak view] in
                guard let self, self.restoreGeneration == generation else { return }
                if let view, let currentDoc = view.document,
                   let targetPage = currentDoc.page(at: target),
                   view.currentPage !== targetPage {
                    view.go(to: targetPage)
                }
                if let view, let page = view.document?.page(at: target),
                   let mark = self.pendingMark, mark.pages.first === page {
                    view.go(to: mark.bounds(for: page), on: page)
                }
                self.pendingMark = nil
                self.restoring = false
            }
        }

        @objc func changed(_ note: Notification) {
            guard !restoring, pendingInitialPage == nil,
                  let view = note.object as? PDFView,
                  let page = view.currentPage,
                  let document = view.document else { return }
            onPage(document.index(for: page))
        }

        deinit { NotificationCenter.default.removeObserver(self) }
    }
}

struct LessonProgressSlider: UIViewRepresentable {
    let position: Double
    let duration: Double
    @Binding var preview: Double?
    let seek: (Double) -> Void

    static func timeLabel(position: Double, duration: Double, preview: Double?) -> String {
        if let preview {
            return "拖动到 \(clockTime(preview)) / \(clockTime(duration))"
        }
        return "\(clockTime(position)) / \(clockTime(duration))"
    }

    static func clockTime(_ position: Double) -> String {
        let seconds = Int(max(0, position.isFinite ? position : 0))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.accessibilityLabel = "播放进度，秒"
        slider.accessibilityIdentifier = "playbackSlider"
        slider.addTarget(context.coordinator, action: #selector(Coordinator.began(_:)), for: .touchDown)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.moved(_:)), for: .valueChanged)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.finished(_:)), for: [.touchUpInside, .touchUpOutside])
        slider.addTarget(context.coordinator, action: #selector(Coordinator.cancelled), for: .touchCancel)
        return slider
    }

    func updateUIView(_ slider: UISlider, context: Context) {
        context.coordinator.parent = self
        slider.maximumValue = Float(max(duration, 0.01))
        if !slider.isTracking { slider.value = Float(preview ?? position) }
    }

    static func dismantleUIView(_ slider: UISlider, coordinator: Coordinator) {
        coordinator.cancelled()
    }

    final class Coordinator: NSObject {
        var parent: LessonProgressSlider
        init(_ parent: LessonProgressSlider) { self.parent = parent }

        @objc func began(_ slider: UISlider) {
            parent.preview = Double(slider.value)
        }

        @objc func moved(_ slider: UISlider) {
            if slider.isTracking {
                parent.preview = Double(slider.value)
            } else {
                finished(slider)
            }
        }

        @objc func finished(_ slider: UISlider) {
            let target = Double(slider.value)
            parent.preview = nil
            parent.seek(target)
        }

        @objc func cancelled() { parent.preview = nil }
    }
}

struct PlaybackRateMenu: View, Equatable {
    static let supportedRates: [Float] = [0.5, 0.75, 1, 1.25, 1.5]

    let rate: Float
    let onSelect: (Float) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rate == rhs.rate
    }

    private func formattedRate(_ value: Float) -> String {
        String(format: "%.3g", Double(value))
    }

    var body: some View {
        Menu {
            ForEach(Self.supportedRates, id: \.self) { option in
                Button {
                    onSelect(option)
                } label: {
                    if rate == option {
                        Label("\(formattedRate(option))×", systemImage: "checkmark")
                    } else {
                        Text("\(formattedRate(option))×")
                    }
                }
            }
        } label: {
            ZStack {
                Text("0.75×")
                    .hidden()
                    .accessibilityHidden(true)
                Text("\(formattedRate(rate))×")
            }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(AppTheme.textPrimary)
            .padding(.horizontal, 8)
            .frame(minWidth: 44, minHeight: 44)
            .background(AppTheme.pillBackground, in: Capsule())
            .clipShape(Capsule())
            .contentShape(Capsule())
            .contentShape(.contextMenuPreview, Capsule())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .menuOrder(.fixed)
        .accessibilityLabel("倍速")
        .accessibilityValue("\(formattedRate(rate))倍")
    }
}
