import SwiftUI
import SwiftData
import PDFKit
import UniformTypeIdentifiers

@MainActor
struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Lesson.createdAt, order: .reverse) private var lessons: [Lesson]
    @State private var search = ""
    @State private var selected: Lesson?
    @State private var importing = false
    @State private var media = true
    @State private var busy = false
    @State private var error: String?
    @State private var rename: Lesson?
    @State private var title = ""
    @State private var deleting: Lesson?
    private let notifications = TranscriptionNotifications.shared

    private var recoveringCloudTasks: Bool {
        scenePhase == .active && lessons.contains { $0.cloudMediaSHA256 != nil }
    }

    var body: some View {
        NavigationStack {
            List {
                if busy { ProgressView("正在导入文件…") }
                if lessons.isEmpty { Text("导入 MP3、MP4 或 PDF 开始学习") }
                ForEach(lessons.filter { search.isEmpty || $0.title.localizedStandardContains(search) }) { lesson in
                    courseRow(lesson)
                }
            }
            .navigationTitle("课程库")
            .task {
                guard !busy else { return }
                busy = true
                defer { busy = false }
                do {
                    let current = try context.fetch(FetchDescriptor<Lesson>())
                    let paths = Set(current.flatMap { [$0.mediaPath, $0.pdfPath].compactMap { $0 } })
                    try await Task.detached {
                        try LessonFiles.removeUnreferenced(in: LessonFiles.directory, keeping: paths)
                    }.value
                } catch { self.error = "文件清理未完成，下次打开课程库将重试：\(error.localizedDescription)" }
            }
            .searchable(text: $search, prompt: "搜索课程标题")
            .toolbar {
                Menu("导入") {
                    Button("MP3 / MP4") { media = true; importing = true }
                    Button("PDF") { media = false; importing = true }
                }.disabled(busy)
            }
            .navigationDestination(item: $selected) { lesson in LearningView(lesson: lesson).id(lesson.id) }
            .fileImporter(isPresented: $importing, allowedContentTypes: media ? [.mp3, .mpeg4Movie] : [.pdf]) { result in
                switch result {
                case .failure(let failure): error = failure.localizedDescription
                case .success(let source): importLesson(source)
                }
            }
            .alert("修改课程名称", isPresented: Binding(get: { rename != nil }, set: { if !$0 { rename = nil } })) {
                TextField("课程名称", text: $title)
                Button("保存") {
                    rename?.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    save()
                    rename = nil
                }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("取消", role: .cancel) { rename = nil }
            }
            .confirmationDialog("删除课程及其本地文件？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("删除课程", role: .destructive) {
                    guard let lesson = deleting else { return }
                    let paths = [lesson.mediaPath, lesson.pdfPath].compactMap { $0 }
                    context.delete(lesson)
                    do {
                        try context.save()
                        for path in paths { try FileManager.default.removeItem(at: LessonFiles.url(path)) }
                    } catch {
                        context.rollback()
                        self.error = "删除未全部完成：\(error.localizedDescription)"
                    }
                    deleting = nil
                }
            }
            .alert("操作未完成", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("好") { error = nil }
            } message: { Text(error ?? "") }
        }
        .task(id: scenePhase == .active) {
            if scenePhase == .active { await notifications.refreshRegistration() }
        }
        .onChange(of: notifications.pendingRoute, initial: true) { _, route in
            guard let route else { return }
            if let lesson = lessons.first(where: { route.matches($0) }) {
                selected = lesson
            } else {
                error = "通知对应的课程已删除，或当前设备找不到该课程。"
            }
            notifications.dismissRoute()
        }
        .task(id: recoveringCloudTasks) {
            if recoveringCloudTasks { await recoverCloudTasks() }
        }
    }

    @MainActor
    private func recoverCloudTasks() async {
        let descriptor = FetchDescriptor<Lesson>(predicate: #Predicate { $0.cloudMediaSHA256 != nil })
        while !Task.isCancelled {
            guard let pending = try? context.fetch(descriptor), !pending.isEmpty else { return }
            for lesson in pending {
                guard !Task.isCancelled else { return }
                await CloudTranscription.shared.refresh(lesson, in: context)
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func courseRow(_ lesson: Lesson) -> some View {
        Button { selected = lesson } label: {
            VStack(alignment: .leading) {
                Text(lesson.title).foregroundStyle(.primary)
                if lesson.mediaPath != nil {
                    Text("\(Int(lesson.position)) / \(Int(lesson.duration)) 秒").font(.caption).foregroundStyle(.secondary)
                } else { Text("PDF 阅读").font(.caption).foregroundStyle(.secondary) }
                if let message = CloudTranscription.shared.messages[lesson.id] {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(busy)
        .contextMenu {
            Button("改名") { title = lesson.title; rename = lesson }
            Button("删除课程", role: .destructive) { deleting = lesson }.disabled(busy)
        }
        .swipeActions {
            Button("删除", role: .destructive) { deleting = lesson }
            Button("改名") { title = lesson.title; rename = lesson }
        }
    }

    private func save() {
        do { try context.save() }
        catch { context.rollback(); self.error = "保存失败：\(error.localizedDescription)" }
    }

    private func importLesson(_ source: URL) {
        busy = true
        let isMedia = media
        Task { @MainActor in
            defer { busy = false }
            var pending: URL?
            do {
                let imported = try await ImportFile.copy(source, media: isMedia, persistent: true)
                pending = imported.url
                let fingerprint = try await Task.detached { try LessonFiles.fingerprint(imported.url) }.value
                if let existing = lessons.first(where: { isMedia ? $0.mediaFingerprint == fingerprint : $0.pdfFingerprint == fingerprint }) {
                    try FileManager.default.removeItem(at: imported.url)
                    pending = nil
                    selected = existing
                    return
                }
                let lesson = Lesson(title: source.deletingPathExtension().lastPathComponent)
                if isMedia {
                    lesson.mediaPath = imported.url.lastPathComponent
                    lesson.mediaFingerprint = fingerprint
                    lesson.duration = imported.duration ?? 0
                    lesson.hasVideo = imported.hasVideo
                } else {
                    lesson.pdfPath = imported.url.lastPathComponent
                    lesson.pdfFingerprint = fingerprint
                }
                context.insert(lesson)
                try context.save()
                pending = nil
                selected = lesson
            } catch {
                context.rollback()
                if let pending { try? FileManager.default.removeItem(at: pending) }
                self.error = "导入失败：\(error.localizedDescription)。请检查文件、音轨、加密状态及空间。"
            }
        }
    }
}
