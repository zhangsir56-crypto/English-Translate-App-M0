import SwiftUI
import AVFoundation
import PDFKit
import UniformTypeIdentifiers

private struct Query: Identifiable {
    let id = UUID()
    let text: String
}

struct ProbeView: View {
    @StateObject private var playback = Playback()
    @State private var importing = false
    @State private var importMedia = true
    @State private var busy = false
    @State private var mediaURL: URL?
    @State private var mediaHasVideo = false
    @State private var mediaName = ""
    @State private var pdfURL: URL?
    @State private var pdf: PDFDocument?
    @State private var page = 0
    @State private var captionSelection = ""
    @State private var pdfSelection = ""
    @State private var query: Query?
    @State private var dragging = false
    @State private var slider = 0.0
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Text("M0 验证 · 测试字幕，不是真实转写").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("导入 MP3 / MP4") { importMedia = true; importing = true }
                    Button("导入 PDF") { importMedia = false; importing = true }
                    if busy { ProgressView().accessibilityLabel("正在导入") }
                }.disabled(busy)
                if mediaURL != nil {
                    if mediaHasVideo {
                        VideoSurface(player: playback.player).frame(height: 150)
                    } else {
                        Label(mediaName, systemImage: "speaker.wave.2.fill")
                            .font(.headline).lineLimit(2)
                            .accessibilityLabel("音频播放：\(mediaName)")
                    }
                    controls
                } else { Text("请选择本地 MP3 或 MP4；也可以先阅读 PDF。").font(.callout) }
                Picker("阅读内容", selection: $page) {
                    Text("测试字幕").tag(0)
                    Text("PDF").tag(1)
                }.pickerStyle(.segmented)
                ZStack {
                    CaptionReader(captions: Timeline.fixture, active: mediaURL == nil ? nil : Timeline.activeIndex(at: playback.position, captions: Timeline.fixture), onQuery: openQuery, onSelection: { captionSelection = $0 }, onSeek: playback.seek)
                        .id(mediaURL)
                        .opacity(page == 0 ? 1 : 0).allowsHitTesting(page == 0).accessibilityHidden(page != 0)
                    if let pdf {
                        PDFReader(document: pdf, onSelection: { pdfSelection = $0 })
                            .opacity(page == 1 ? 1 : 0).allowsHitTesting(page == 1).accessibilityHidden(page != 1)
                    } else if page == 1 { Text("导入 PDF 后手动翻页；扫描件暂不支持选词。") }
                }.frame(maxHeight: .infinity)
                Button("查询所选内容（验证占位）") { openQuery(selection) }
                    .disabled(selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if page == 0 {
                    HStack {
                        ForEach(Array(Timeline.fixture.enumerated()), id: \.offset) { index, caption in
                            Button("定位句 \(index + 1)") { playback.seek(to: caption.start) }
                                .disabled(mediaURL == nil)
                        }
                    }.font(.caption)
                }
            }
            .padding().navigationTitle("英语学习 · M0")
            .onChange(of: playback.rate) { _, rate in if playback.isPlaying { playback.player.rate = rate } }
            .onChange(of: playback.error) { _, message in if let message { error = message; playback.error = nil } }
            .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
                if let item = note.object as? AVPlayerItem, item === playback.player.currentItem {
                    playback.pause()
                    playback.position = playback.duration
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in playback.pause(); playback.speech.stopSpeaking(at: .immediate) }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
                if let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                   AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable { playback.pause(); playback.speech.stopSpeaking(at: .immediate) }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: importMedia ? [.mp3, .mpeg4Movie] : [.pdf]) { result in
                switch result {
                case .failure(let failure): error = "未导入：\(failure.localizedDescription)"
                case .success(let url):
                    let media = importMedia
                    busy = true
                    Task {
                        defer { busy = false }
                        var copied: URL?
                        do {
                            let imported = try await ImportFile.copy(url, media: media)
                            copied = imported.url
                            if media, let duration = imported.duration {
                                let old = mediaURL
                                playback.load(imported.url, duration: duration)
                                mediaURL = imported.url
                                mediaHasVideo = imported.hasVideo
                                mediaName = url.lastPathComponent
                                captionSelection = ""
                                if let old { try? FileManager.default.removeItem(at: old) }
                            } else {
                                guard let document = PDFDocument(url: imported.url), !document.isLocked, document.pageCount > 0 else { throw CocoaError(.fileReadCorruptFile) }
                                let old = pdfURL
                                pdf = document
                                pdfURL = imported.url
                                pdfSelection = ""
                                page = 1
                                if let old { try? FileManager.default.removeItem(at: old) }
                            }
                        } catch {
                            if let copied { try? FileManager.default.removeItem(at: copied) }
                            self.error = "导入失败：\(error.localizedDescription)。请检查文件、音轨、加密状态及可用空间。"
                        }
                    }
                }
            }
            .sheet(item: $query, onDismiss: { playback.speech.stopSpeaking(at: .immediate) }) { item in
                queryCard(item)
            }
            .alert("操作未完成", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("好") { error = nil }
            } message: { Text(error ?? "") }
        }
    }

    private func queryCard(_ item: Query) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(item.text).textSelection(.enabled)
                    Text("查询占位：未连接柯林斯或有道。没有生成译文、词性或音标。").foregroundStyle(.secondary)
                    Button("系统美式朗读（en-US）") { playback.speak(item.text) }
                    Button("停止朗读") { playback.speech.stopSpeaking(at: .immediate) }
                    Text("关闭后由你手动继续播客。本验证工程不保存收藏或导出。")
                }.padding()
            }.navigationTitle("查询验证")
                .toolbar { Button("关闭") { query = nil } }
        }
    }

    private var selection: String { page == 0 ? captionSelection : pdfSelection }

    private var controls: some View {
        VStack {
            Slider(value: Binding(get: { dragging ? slider : playback.position }, set: { slider = $0 }), in: 0...max(playback.duration, 0.01)) { editing in
                if editing { slider = playback.position; dragging = true }
                else { playback.seek(to: slider); dragging = false }
            }.accessibilityLabel("播放进度，秒")
            Text("\(Int(playback.position)) / \(Int(playback.duration)) 秒").font(.caption).monospacedDigit()
            HStack {
                Button("后退15秒") { playback.seek(to: playback.position - 15) }
                Button(playback.isPlaying ? "暂停" : "播放") { playback.toggle() }
                Button("前进15秒") { playback.seek(to: playback.position + 15) }
                Picker("倍速", selection: $playback.rate) {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5], id: \.self) { rate in Text("\(rate, specifier: "%.3g")倍").tag(rate) }
                }
            }.font(.callout)
        }
    }

    private func openQuery(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        playback.pause()
        query = Query(text: trimmed)
    }
}