import SwiftUI
import SwiftData
import PDFKit
import UniformTypeIdentifiers

@MainActor
struct LibraryView: View {
    var onOpenNotification: (() -> Void)? = nil
    var isShowingLesson: Binding<Bool>? = nil
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Lesson.createdAt, order: .reverse) private var lessons: [Lesson]
    @State private var search = ""
    @State private var selected: Lesson?
    @State private var importing = false
    @State private var media = true
    @State private var busy = false
    @State private var cleanedOrphans = false
    @State private var error: String?
    @State private var rename: Lesson?
    @State private var title = ""
    @State private var deleting: Lesson?
    private let cloud = CloudTranscription.shared
    private let notifications = TranscriptionNotifications.shared

    private var recoveringCloudTasks: Bool {
        scenePhase == .active && lessons.contains { cloud.shouldPoll($0) }
    }

    private var filteredLessons: [Lesson] {
        lessons.filter { search.isEmpty || $0.title.localizedStandardContains(search) }
    }

    private var continueLesson: Lesson? {
        lessons.first { $0.position > 0 } ?? lessons.first
    }

    var body: some View {
        NavigationStack {
            Group {
                if lessons.isEmpty {
                    emptyLibraryState
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(AppTheme.canvas)
                } else if filteredLessons.isEmpty {
                    ContentUnavailableView.search(text: search)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(AppTheme.canvas)
                } else {
                    List {
                        if search.isEmpty, let recent = continueLesson {
                            Section {
                                continueCard(recent)
                                    .listRowInsets(EdgeInsets())
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            }
                        }
                        Section {
                            ForEach(filteredLessons) { lesson in
                                courseRow(lesson)
                                    .listRowBackground(AppTheme.card)
                            }
                        } header: {
                            Text("全部课程（\(filteredLessons.count)）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .background(AppTheme.canvas)
                }
            }
            .searchableWhen(!lessons.isEmpty, text: $search, prompt: "搜索课程标题")
            .navigationTitle("课程库")
            .onChange(of: selected, initial: true) { _, newValue in
                isShowingLesson?.wrappedValue = (newValue != nil)
            }
            .overlay {
                if busy {
                    ProgressView("正在导入文件…")
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
                }
            }
            .task {
                guard !cleanedOrphans, !busy else { return }
                cleanedOrphans = true
                do {
                    let current = try context.fetch(FetchDescriptor<Lesson>())
                    let paths = Set(current.flatMap { [$0.mediaPath, $0.pdfPath].compactMap { $0 } })
                    try await Task.detached(priority: .utility) {
                        try LessonFiles.removeUnreferenced(in: LessonFiles.directory, keeping: paths)
                    }.value
                } catch {
                    cleanedOrphans = false
                    self.error = "文件清理未完成，下次打开课程库将重试：\(error.localizedDescription)"
                }
            }
            .onChange(of: lessons.isEmpty) { _, empty in
                if empty { search = "" }
            }
            .toolbar {
                Menu {
                    Button("MP3 / MP4") { media = true; importing = true }
                    Button("PDF") { media = false; importing = true }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 32, height: 32)
                        .background(AppTheme.primaryGradient, in: Circle())
                        .shadow(color: AppTheme.primaryShadow, radius: 6, y: 2)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("导入")
                .disabled(busy)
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
            if scenePhase == .active {
                cloud.resumePolling()
                await notifications.refreshRegistration()
            }
        }
        .onChange(of: notifications.pendingRoute, initial: true) { _, route in
            guard let route else { return }
            onOpenNotification?()
            if let lesson = lessons.first(where: { route.matches($0) }) {
                cloud.resumePolling(for: lesson)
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
        var delaySeconds = 3
        while !Task.isCancelled {
            guard let pending = try? context.fetch(descriptor), !pending.isEmpty else { return }
            let beforeMessages = cloud.messages
            let beforeOffers = cloud.retryOffers
            let beforeRetryable = cloud.retryable
            for lesson in pending where cloud.shouldPoll(lesson) {
                guard !Task.isCancelled else { return }
                await cloud.refresh(lesson, in: context)
            }
            let changed = cloud.messages != beforeMessages || cloud.retryOffers != beforeOffers || cloud.retryable != beforeRetryable
            delaySeconds = changed ? 3 : min(delaySeconds * 2, 20)
            try? await Task.sleep(for: .seconds(delaySeconds))
        }
    }

    private var emptyLibraryState: some View {
        ContentUnavailableView {
            Label("导入 MP3、MP4 或 PDF 开始学习", systemImage: "books.vertical")
        } description: {
            Text("支持离线音视频播放、PDF 同步阅读与云端字幕转写。")
        } actions: {
            Button("导入音频或视频") {
                media = true
                importing = true
            }
            .buttonStyle(.borderedProminent)
            .disabled(busy)

            Button("导入 PDF 教材") {
                media = false
                importing = true
            }
            .buttonStyle(.bordered)
            .disabled(busy)
        }
    }

    private func continueCard(_ lesson: Lesson) -> some View {
        let progress = (lesson.duration.isFinite && lesson.duration > 0)
            ? min(max(lesson.position / lesson.duration, 0), 1)
            : 0
        let subtitle: String = {
            if lesson.mediaPath != nil {
                var parts: [String] = []
                if lesson.transcriptData != nil { parts.append("字幕已就绪") }
                if lesson.pdfPath != nil { parts.append("PDF 第 \(lesson.pdfPage + 1) 页") }
                return parts.isEmpty ? "离线音视频课程" : parts.joined(separator: " · ")
            }
            return "PDF 教材 · 第 \(lesson.pdfPage + 1) 页"
        }()

        return Button {
            selected = lesson
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("继续上次学习")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                    Spacer(minLength: 8)
                    if lesson.mediaPath != nil {
                        Text("\(LessonProgressSlider.clockTime(lesson.position)) / \(LessonProgressSlider.clockTime(lesson.duration))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.9))
                    }
                }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(lesson.title)
                            .font(.headline.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.85))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.22), in: Circle())
                }
                if lesson.mediaPath != nil {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.25))
                            Capsule()
                                .fill(Color.white)
                                .frame(width: max(0, geo.size.width * progress))
                        }
                    }
                    .frame(height: 4)
                    .accessibilityHidden(true)
                }
            }
            .padding(14)
            .background(AppTheme.heroGradient, in: RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))
            .shadow(color: AppTheme.heroShadow, radius: 12, y: 6)
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel("继续上次学习：\(lesson.title)")
        .accessibilityIdentifier("continueLearningCard")
    }

    private func courseRow(_ lesson: Lesson) -> some View {
        Button { selected = lesson } label: {
            LessonRowContent(
                lesson: lesson,
                cloudMessage: cloud.messages[lesson.id],
                needsAction: cloud.retryable.contains(lesson.id) || cloud.retryOffers[lesson.id] != nil
            )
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

private struct LessonRowContent: View {
    let lesson: Lesson
    let cloudMessage: String?
    let needsAction: Bool

    private var progress: Double {
        guard lesson.duration.isFinite, lesson.duration > 0 else { return 0 }
        return min(max(lesson.position / lesson.duration, 0), 1)
    }

    private var tileIcon: String {
        if lesson.mediaPath != nil {
            return lesson.hasVideo ? "play.rectangle" : "waveform"
        }
        return "doc.text"
    }

    private var tileColor: Color {
        if lesson.mediaPath != nil {
            return lesson.hasVideo ? AppTheme.secondary : AppTheme.primary
        }
        return AppTheme.textSecondary
    }

    private var tileBackground: Color {
        if lesson.mediaPath != nil {
            return lesson.hasVideo ? AppTheme.secondarySoft : AppTheme.primarySoft
        }
        return AppTheme.pillBackground
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: tileIcon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tileColor)
                .frame(width: 44, height: 44)
                .background(tileBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 7) {
                Text(lesson.title)
                    .font(.headline)
                    .fontDesign(.rounded)
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)

                if lesson.mediaPath != nil {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: progress)
                            .tint(AppTheme.primary)
                            .accessibilityHidden(true)
                        HStack {
                            Text("\(LessonProgressSlider.clockTime(lesson.position)) / \(LessonProgressSlider.clockTime(lesson.duration))")
                            Spacer()
                            Text("\(Int((progress * 100).rounded()))%")
                                .fontWeight(.semibold)
                                .foregroundStyle(AppTheme.primary)
                        }
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.textSecondary)
                    }
                }

                HStack(spacing: 6) {
                    if lesson.mediaPath != nil {
                        badge(lesson.hasVideo ? "MP4" : "MP3", foreground: AppTheme.textSecondary, background: AppTheme.pillBackground)
                    }
                    if lesson.pdfPath != nil {
                        badge("PDF · P\(lesson.pdfPage + 1)", foreground: AppTheme.textSecondary, background: AppTheme.pillBackground)
                    }
                    if lesson.transcriptData != nil {
                        badge("字幕已就绪", foreground: AppTheme.secondary, background: AppTheme.secondarySoft)
                    }
                }

                if let cloudMessage {
                    HStack(spacing: 6) {
                        Image(systemName: needsAction ? "exclamationmark.triangle.fill" : "icloud.and.arrow.up")
                            .font(.caption2)
                            .foregroundStyle(needsAction ? AppTheme.warning : AppTheme.textSecondary)
                        Text(cloudMessage)
                            .font(.caption)
                            .foregroundStyle(needsAction ? AppTheme.warning : AppTheme.textSecondary)
                            .lineLimit(2)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func badge(_ text: String, foreground: Color, background: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(background, in: Capsule())
    }
}

private extension View {
    @ViewBuilder
    func searchableWhen(_ active: Bool, text: Binding<String>, prompt: String) -> some View {
        if active {
            self.searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        } else {
            self
        }
    }
}
