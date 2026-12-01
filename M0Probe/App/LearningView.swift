import SwiftUI
import SwiftData
import AVFoundation
import OSLog
import PDFKit
import UniformTypeIdentifiers

struct LearningView: View {
    @Bindable var lesson: Lesson
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var playback = Playback()
    @AppStorage("playbackRate") private var savedRate = 1.0
    @State private var document: PDFDocument?
    @State private var reader = 1
    @State private var blind = false
    @State private var collapsed = false
    @State private var previewPosition: Double?
    @State private var importing = false
    @State private var busy = false
    @State private var attachment = Attachment.pdf
    @State private var captions: [Caption] = []
    @State private var paintedCues = "—"
    @State private var followsCaption = true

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
        VStack(spacing: 12) {
            if lesson.mediaPath != nil {
                if lesson.hasVideo {
                    if !collapsed { VideoSurface(player: playback.player).frame(height: 170) }
                    Button(collapsed ? "展开视频" : "收起视频") { collapsed.toggle() }
                } else { Label("音频", systemImage: "speaker.wave.2") }
                controls
                Toggle("盲听", isOn: $blind)
            }
            ZStack {
                VStack {
                    Picker("阅读内容", selection: $reader) {
                        Text("转写").tag(0)
                        Text("PDF").tag(1)
                    }.pickerStyle(.segmented)
                    ZStack {
                        if let document {
                            LessonPDFReader(document: document, initialPage: lesson.pdfPage) { page in
                                lesson.pdfPage = page
                                persist()
                            }
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("lessonPDF")
                            .accessibilityValue(String(lesson.pdfPage))
                            .opacity(reader == 1 ? 1 : 0)
                            .allowsHitTesting(reader == 1)
                            .accessibilityHidden(reader != 1)
                        } else if reader == 1 { Text("通过右上角菜单关联 PDF") }
                        if reader == 0 { transcriptReader }
                    }
                }
                .opacity(blind ? 0 : 1).allowsHitTesting(!blind).accessibilityHidden(blind)
                if blind { Text("盲听中").foregroundStyle(.secondary) }
            }.frame(maxHeight: .infinity)
            if busy { ProgressView("正在导入文件…") }
        }
        .padding()
        .navigationTitle(lesson.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .toolbar {
            Menu("关联文件") {
                if lesson.mediaPath == nil {
                    Button("关联 MP3 / MP4") { attachment = .media; importing = true }
                } else {
                    Button(lesson.transcriptData == nil ? "导入字幕" : "替换字幕") {
                        attachment = .transcript
                        importing = true
                    }
                }
                Button(lesson.pdfPath == nil ? "关联 PDF" : "替换 PDF") { attachment = .pdf; importing = true }
            }.disabled(busy)
        }
        .task {
            guard !loaded else { return }
            loaded = true
            playback.rate = Float(savedRate)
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
            if let data = lesson.transcriptData, let fingerprint = lesson.mediaFingerprint {
                do {
                    captions = try SavedTranscript.decode(data, fingerprint: fingerprint, duration: lesson.duration)
                    reader = 0
                } catch { self.error = error.localizedDescription }
            }
            if let path = lesson.pdfPath {
                document = PDFDocument(url: LessonFiles.url(path))
                if document == nil { error = "无法打开已保存的 PDF。" }
            }
        }
        .onChange(of: playback.position) { _, value in
            lesson.position = value
            if abs(value - lastSavedPosition) >= 1 { persist(); lastSavedPosition = value }
        }
        .onChange(of: playback.rate) { _, value in
            savedRate = Double(value)
            if playback.isPlaying { playback.player.rate = value }
        }
        .onChange(of: playback.error) { _, value in
            if let value { error = value; playback.error = nil }
        }
        .onChange(of: scenePhase) { _, value in if value != .active { persist() } }
        .onDisappear { persist(); playback.pause() }
        .fileImporter(isPresented: $importing, allowedContentTypes: attachment.contentTypes) { result in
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
        .alert("操作未完成", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
    }

    @State private var lastSavedPosition = 0.0

    @ViewBuilder
    private var transcriptReader: some View {
        if captions.isEmpty {
            Text(lesson.mediaPath == nil ? "先关联 MP3 或 MP4" : "通过右上角菜单导入已保存的字幕")
                .foregroundStyle(.secondary)
        } else {
            let expected = Timeline.activeIndex(at: playback.position, captions: captions, duration: lesson.duration)
            let active = previewPosition.map {
                Timeline.activeIndex(at: $0, captions: captions, duration: lesson.duration)
            } ?? expected
            VStack {
                Text("应在第 \(expected.map { String($0 + 1) } ?? "—") 句 · 已着色 \(paintedCues)")
                    .font(.caption).monospacedDigit().accessibilityIdentifier("captionDiagnostics")
                if !followsCaption, active != nil {
                    Button("回到当前句") { followsCaption = true }
                }
                CaptionReader(
                    captions: captions, active: active, previewing: previewPosition != nil, followsPlayback: followsCaption && !blind,
                    onManualScroll: { followsCaption = false }, onPainted: { paintedCues = $0 }, onSeek: { time in
                        followsCaption = true
                        playback.seek(to: time)
                    }
                )
            }
        }
    }

    private var controls: some View {
        VStack {
            LessonProgressSlider(position: playback.position, duration: lesson.duration, preview: $previewPosition) { target in
                followsCaption = true
                playback.seek(to: target)
            }
            .frame(height: 32)
            Text(LessonProgressSlider.timeLabel(position: playback.position, duration: lesson.duration, preview: previewPosition))
                .monospacedDigit().font(.caption).accessibilityIdentifier("playbackPosition")
            HStack {
                Button("后退15秒") { playback.seek(to: playback.position - 15) }
                Button(playback.isPlaying ? "暂停" : "播放") { playback.toggle() }
                Button("前进15秒") { playback.seek(to: playback.position + 15) }
            }
            Picker("倍速", selection: $playback.rate) {
                ForEach([Float(0.5), 0.75, 1, 1.25, 1.5], id: \.self) { rate in
                    Text("\(rate, specifier: "%.3g")倍").tag(rate)
                }
            }.pickerStyle(.segmented)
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
                let (data, decoded) = try await Task.detached(priority: .userInitiated) {
                    let access = source.startAccessingSecurityScopedResource()
                    defer { if access { source.stopAccessingSecurityScopedResource() } }
                    let file = try FileHandle(forReadingFrom: source)
                    defer { try? file.close() }
                    let data = try file.read(upToCount: SavedTranscript.maximumBytes + 1) ?? Data()
                    return (data, try SavedTranscript.decode(data, fingerprint: fingerprint, duration: duration))
                }.value
                lesson.transcriptData = data
                do { try context.save() }
                catch { context.rollback(); throw error }
                captions = decoded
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
    let onPage: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPage: onPage) }
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.accessibilityIdentifier = "lessonPDF"
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = document
        if let page = document.page(at: min(max(initialPage, 0), document.pageCount - 1)) { view.go(to: page) }
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.changed(_:)), name: .PDFViewPageChanged, object: view)
        view.accessibilityValue = String(initialPage)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.onPage = onPage
        if view.document !== document {
            view.document = document
            if let page = document.page(at: min(max(initialPage, 0), document.pageCount - 1)) { view.go(to: page) }
        }
    }
    final class Coordinator: NSObject {
        var onPage: (Int) -> Void
        init(onPage: @escaping (Int) -> Void) { self.onPage = onPage }
        @objc func changed(_ note: Notification) {
            guard let view = note.object as? PDFView, let page = view.currentPage, let document = view.document else { return }
            view.accessibilityValue = String(document.index(for: page))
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
        return "\(Int(position)) / \(Int(duration)) 秒"
    }

    private static func clockTime(_ position: Double) -> String {
        let seconds = Int(max(0, position))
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
