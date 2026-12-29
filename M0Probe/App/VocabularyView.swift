import SwiftUI
import SwiftData
import UIKit
import AVFoundation

struct VocabularyView: View {
    @Environment(\.modelContext) private var context
    @Query private var lessons: [Lesson]
    @State private var items: [VocabularyItem] = []
    @State private var selected: VocabularySnapshot?
    @State private var course: UUID?
    @State private var search = ""
    @State private var failed = false
    @State private var loading = true
    @State private var revision = 0

    private var titles: [UUID: String] {
        Dictionary(uniqueKeysWithValues: lessons.map { ($0.id, $0.title) })
    }

    var body: some View {
        let names = titles
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = items.filter { $0.matches(course: course, search: term) }
        let activeCourseName = selectedCourseLabel(names)
        NavigationStack {
            Group {
                if loading && items.isEmpty {
                    ProgressView("读取收藏…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(AppTheme.canvas)
                } else if failed {
                    ContentUnavailableView {
                        Label("无法读取生词本", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("请检查设备存储空间。")
                    } actions: {
                        Button("重试", action: reload)
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppTheme.canvas)
                } else if items.isEmpty {
                    ContentUnavailableView {
                        Label("还没有收藏", systemImage: "bookmark")
                    } description: {
                        Text("在课程中选取英文或手动输入，在查询卡点「保存」。")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppTheme.canvas)
                } else if matches.isEmpty {
                    ContentUnavailableView {
                        Label("没有匹配的收藏", systemImage: "magnifyingglass")
                    } description: {
                        Text("试试其他关键词或切换到全部课程。")
                    } actions: {
                        if !term.isEmpty {
                            Button("清除搜索") { search = "" }
                                .buttonStyle(.bordered)
                        }
                        if course != nil {
                            Button("显示全部课程") { course = nil }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppTheme.canvas)
                } else {
                    List {
                        if let activeCourseName {
                            Section {
                                activeFilterBanner(activeCourseName)
                                    .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                                    .listRowBackground(AppTheme.primarySoft)
                            }
                        }
                        Section {
                            ForEach(matches) { item in
                                Button {
                                    do {
                                        selected = try VocabularyStore(container: context.container).snapshot(id: item.id)
                                    } catch {
                                        failed = true
                                    }
                                } label: {
                                    row(item, names: names)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("vocabularyRow")
                                .listRowBackground(AppTheme.card)
                            }
                        } header: {
                            Text(sectionHeaderTitle(matchCount: matches.count, filtered: course != nil || !term.isEmpty))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .background(AppTheme.canvas)
                }
            }
            .searchableWhen(!failed && !items.isEmpty, text: $search, prompt: "搜索原文或译文")
            .toolbar {
                if !failed && !items.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        VocabularyExportButton(course: course)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        filterMenu(names, activeCourseName: activeCourseName)
                    }
                }
            }
            .navigationTitle("生词本")
            .task(id: revision) { await loadItems() }
            .onChange(of: items.isEmpty) { _, empty in
                if empty { search = "" }
            }
            .sheet(item: $selected, onDismiss: reload) { snapshot in
                VocabularyDetail(snapshot: snapshot, lesson: lessons.first { $0.id == snapshot.item.lessonID })
            }
        }
    }

    private func selectedCourseLabel(_ names: [UUID: String]) -> String? {
        guard let course else { return nil }
        if let title = names[course] { return title }
        return items.first(where: { $0.lessonID == course })?.course(names)
    }

    private func sectionHeaderTitle(matchCount: Int, filtered: Bool) -> String {
        filtered ? "筛选结果（\(matchCount) / \(items.count)）" : "最近收藏（\(matchCount)）"
    }

    private func activeFilterBanner(_ courseName: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .font(.subheadline)
                .foregroundStyle(AppTheme.primary)
                .accessibilityHidden(true)
            Text(courseName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                course = nil
            } label: {
                Text("显示全部")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(AppTheme.card, in: Capsule())
            }
            .buttonStyle(.borderless)
        }
    }

    private func filterMenu(_ names: [UUID: String], activeCourseName: String?) -> some View {
        var seen = Set<UUID>()
        let courses = items.filter { seen.insert($0.lessonID).inserted }
        let counts = Dictionary(grouping: courses) { $0.course(names) }
        return Menu {
            Button {
                course = nil
            } label: {
                if course == nil {
                    Label("全部课程", systemImage: "checkmark")
                } else {
                    Text("全部课程")
                }
            }
            if !courses.isEmpty {
                Divider()
                ForEach(courses) { item in
                    let name = item.course(names)
                    let suffix = counts[name]?.count == 1 ? "" : " · \(item.lessonID.uuidString.prefix(6))"
                    Button {
                        course = item.lessonID
                    } label: {
                        if course == item.lessonID {
                            Label(name + suffix, systemImage: "checkmark")
                        } else {
                            Text(name + suffix)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: course == nil
                  ? "line.3.horizontal.decrease.circle"
                  : "line.3.horizontal.decrease.circle.fill")
        }
        .tint(AppTheme.primary)
        .accessibilityLabel("按课程筛选")
        .accessibilityValue(activeCourseName ?? "全部课程")
        .accessibilityIdentifier("vocabularyFilter")
    }

    private func row(_ item: VocabularyItem, names: [UUID: String]) -> some View {
        let style = VocabularyKindBadgeStyle.colors(for: item.kind)
        let deletedSource = names[item.lessonID] == nil
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.original)
                        .font(.headline)
                        .fontDesign(.rounded)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    AppTheme.statusPill(item.kind, foreground: style.foreground, background: style.background)
                        .fixedSize()
                }

                if item.translation.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "pencil.line")
                            .font(.caption)
                            .accessibilityHidden(true)
                        Text("待补译")
                            .font(.subheadline)
                    }
                    .foregroundStyle(AppTheme.textSecondary)
                } else {
                    Text(item.translation)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textPrimary.opacity(0.88))
                        .lineLimit(2)
                }

                HStack(spacing: 6) {
                    Image(systemName: deletedSource ? "book.closed" : "text.book.closed")
                        .font(.caption2)
                        .foregroundStyle(deletedSource ? AppTheme.warning : AppTheme.textSecondary)
                        .accessibilityHidden(true)
                    Text(item.course(names))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(item.createdAt, format: .dateTime.month().day())
                        .monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.textSecondary.opacity(0.45))
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func reload() {
        revision += 1
    }

    @MainActor
    private func loadItems() async {
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        do {
            let rows = try await VocabularyReader(container: context.container).items()
            guard !Task.isCancelled else { return }
            items = rows
            if !items.contains(where: { $0.lessonID == course }) { course = nil }
            failed = false
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
        }
    }
}

private enum VocabularyKindBadgeStyle {
    static func colors(for kind: String) -> (foreground: Color, background: Color) {
        switch kind {
        case "单词": return (AppTheme.primary, AppTheme.primarySoft)
        case "短语": return (AppTheme.secondary, AppTheme.secondarySoft)
        default: return (AppTheme.textSecondary, AppTheme.pillBackground)
        }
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

// Copy only the selected lesson's reference data before leaving the main actor.
struct VocabularyLookup: Equatable, Sendable {
    let source: VocabularySource
    let lessonID: UUID
    let expected: String
    let file: URL?
    let fingerprint: String?
    let data: Data?
    let taskID: String?
    let duration: Double

    @MainActor
    init?(snapshot: VocabularySnapshot, lesson: Lesson) {
        guard let source = snapshot.source, source.lessonID == lesson.id,
              snapshot.item.lessonID == lesson.id else { return nil }
        self.source = source
        lessonID = lesson.id
        expected = snapshot.item.normalized
        taskID = lesson.lastCloudTaskID
        duration = lesson.duration
        switch source.location {
        case .manual: return nil
        case .pdf:
            file = lesson.pdfPath.map(LessonFiles.url)
            fingerprint = lesson.pdfFingerprint
            data = nil
        case .transcript:
            file = lesson.mediaPath.map(LessonFiles.url)
            fingerprint = lesson.mediaFingerprint
            data = lesson.transcriptData
        }
    }

    struct Result: Sendable {
        let canOpen: Bool
        var clip: PodcastClip?
        var notice: String?
    }

    func resolve() -> Result {
        switch source.location {
        case .manual:
            return Result(canOpen: false)
        case let .pdf(expectedPDF, spans):
            guard let file, fingerprint == expectedPDF, !spans.isEmpty,
                  (try? LessonFiles.fingerprint(file)) == expectedPDF else {
                return Result(canOpen: false, notice: "PDF 已更换或不可读取，保留收藏时的页码。")
            }
            return Result(canOpen: true)
        case let .transcript(media, _, _):
            guard fingerprint == media else {
                return Result(canOpen: false, notice: "课程媒体已更换，原位置和原声不可用。")
            }
            var clip: PodcastClip?
            if let file, FileManager.default.fileExists(atPath: file.path) {
                guard (try? LessonFiles.fingerprint(file)) == media else {
                    return Result(canOpen: false, notice: "无法核实原媒体，已停用定位和回听。")
                }
                clip = PodcastClip(source: source, lessonID: lessonID, fingerprint: media,
                                   media: file, duration: duration)
            }
            guard let data, let rows = try? SavedTranscript.decode(data, fingerprint: media, duration: duration),
                  let version = VocabularyTranscript(lessonID: lessonID, displayVersion: 0,
                                                     mediaFingerprint: media, taskID: taskID, captions: rows),
                  source.captionSpans(in: rows, transcript: version, expected: expected) != nil else {
                return Result(canOpen: false, clip: clip, notice: clip == nil
                              ? "原字幕和原声已不可用。" : "原字幕已更新或不可用，仅可回听收藏时的原声。")
            }
            return Result(canOpen: true, clip: clip, notice: clip == nil ? "无法读取原声，仍可查看字幕。" : nil)
        }
    }
}

private struct VocabularyOriginActions: View {
    let lookup: VocabularyLookup
    let open: () -> Void
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var audio = QueryAudio()
    @State private var checked: VocabularyLookup?
    @State private var result: VocabularyLookup.Result?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if checked == lookup, let result {
                if let notice = result.notice {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: (!result.canOpen && result.clip == nil)
                              ? "exclamationmark.triangle.fill"
                              : "info.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(AppTheme.warning)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        Text(notice)
                            .font(.footnote)
                            .foregroundStyle(AppTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
                }
                if result.canOpen {
                    let isPDF = lookup.data == nil
                    Button {
                        audio.stop(clear: true)
                        open()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isPDF ? "doc.text" : "captions.bubble")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.primary)
                                .frame(width: 30, height: 30)
                                .background(AppTheme.primarySoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(isPDF ? "回到 PDF 原页" : "回到字幕原句")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.primary)
                                Text(isPDF ? "定位并高亮收藏页选文" : "标记原句，不改变课程播放进度")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.primary.opacity(0.7))
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.primarySoft.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(AppTheme.primary.opacity(0.22), lineWidth: 0.75)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(isPDF ? "回到 PDF 原页" : "回到字幕原句")
                    .accessibilityIdentifier("openVocabularySource")
                }
                if let clip = result.clip {
                    VStack(alignment: .leading, spacing: 8) {
                        audio.podcastRow(clip, text: lookup.expected)
                        Divider()
                        if dynamicTypeSize.isAccessibilitySize {
                            audio.compactRateMenu(expandedLabel: true)
                        } else {
                            HStack(spacing: 8) {
                                Label("回听倍速（独立于课程）", systemImage: "gauge.with.needle")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textSecondary)
                                Spacer(minLength: 8)
                                audio.compactRateMenu(expandedLabel: false)
                            }
                        }
                        if let message = audio.message {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.footnote)
                                    .foregroundStyle(AppTheme.warning)
                                    .accessibilityHidden(true)
                                Text(message)
                                    .font(.footnote)
                                    .foregroundStyle(AppTheme.textPrimary)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
                        }
                    }
                    .padding(10)
                    .background(AppTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(AppTheme.border, lineWidth: 0.75)
                    )
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在核对来源…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .padding(.vertical, 4)
            }
        }
        .padding(.vertical, 2)
        .task(id: lookup) {
            audio.stop(clear: true)
            checked = nil
            let current = lookup
            let resolved = await Task.detached(priority: .userInitiated) { current.resolve() }.value
            guard !Task.isCancelled else { return }
            result = resolved
            checked = current
        }
        .onDisappear { audio.stop(clear: true) }
        .onChange(of: phase) { _, value in if value != .active { audio.stop() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            audio.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
            if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                audio.stop()
            }
        }
    }
}

private struct VocabularyDetail: View {
    private enum Field: Hashable {
        case translation, note
    }

    let snapshot: VocabularySnapshot
    private var item: VocabularyItem { snapshot.item }
    let lesson: Lesson?
    private var currentTitle: String? { lesson?.title }
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State private var translation: String
    @State private var note: String
    @State private var copiedOriginal = false
    @State private var showOrigin = false
    @State private var confirmDelete = false
    @State private var confirmDiscard = false
    @State private var failure: String?
    @State private var license: String?

    init(snapshot: VocabularySnapshot, lesson: Lesson?) {
        self.snapshot = snapshot
        self.lesson = lesson
        _translation = State(initialValue: snapshot.item.translation)
        _note = State(initialValue: snapshot.note)
    }

    private var translationChanged: Bool { translation != item.translation }
    private var noteChanged: Bool { note != snapshot.note }
    private var changed: Bool { translationChanged || noteChanged }
    private var store: VocabularyStore { VocabularyStore(container: context.container) }
    private var isLocalIPA: Bool { snapshot.credits?.usIPA == .cmudict }

    private var sourceIconName: String {
        guard let source = snapshot.source else { return "exclamationmark.circle" }
        switch source.location {
        case .transcript: return "captions.bubble"
        case .pdf: return "doc.text"
        case .manual: return "keyboard"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                heroSection

                Section {
                    TextField("补充自己的译文", text: $translation, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($focusedField, equals: .translation)
                        .accessibilityIdentifier("vocabularyTranslation")
                } header: {
                    editableHeader("中文译文", modified: translationChanged)
                }
                .listRowBackground(AppTheme.card)

                Section {
                    TextField("写下用法或记忆提示", text: $note, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($focusedField, equals: .note)
                        .accessibilityIdentifier("vocabularyNote")
                } header: {
                    editableHeader("备注", modified: noteChanged)
                }
                .listRowBackground(AppTheme.card)

                if !snapshot.before.isEmpty || !snapshot.after.isEmpty {
                    Section {
                        Text(SelectionContext.text(before: snapshot.before, target: item.normalized, after: snapshot.after))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .padding(.leading, 10)
                            .padding(.vertical, 2)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(AppTheme.primary.opacity(0.45))
                                    .frame(width: 2.5)
                            }
                    } header: {
                        Text("上下文")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .listRowBackground(AppTheme.card)
                }

                Section {
                    sourceSummaryRow
                    if let lesson, let lookup = VocabularyLookup(snapshot: snapshot, lesson: lesson) {
                        VocabularyOriginActions(lookup: lookup) {
                            focusedField = nil
                            showOrigin = true
                        }
                    }
                    attribution
                } header: {
                    Text("收藏时的来源")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .listRowBackground(AppTheme.card)

                Section {
                    Button(role: .destructive) {
                        focusedField = nil
                        confirmDelete = true
                    } label: {
                        Label("删除收藏", systemImage: "trash")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("deleteVocabulary")
                    .alert("删除这条收藏？", isPresented: $confirmDelete) {
                        Button("取消", role: .cancel) {}
                        Button("删除", role: .destructive) { commit { try store.delete(id: item.id) } }
                    } message: {
                        Text("译文和备注也会删除，课程不受影响。")
                    }
                }
                .listRowBackground(AppTheme.card)
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationDestination(isPresented: $showOrigin) {
                if let lesson, lesson.id == item.lessonID {
                    LearningView(lesson: lesson, origin: snapshot)
                } else {
                    ContentUnavailableView("来源已删除", systemImage: "book.closed")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(AppTheme.canvas)
                }
            }
            .navigationTitle("收藏详情")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(changed)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        focusedField = nil
                        if changed { confirmDiscard = true } else { dismiss() }
                    }
                    .confirmationDialog("放弃尚未保存的修改？", isPresented: $confirmDiscard, titleVisibility: .visible) {
                        Button("放弃修改", role: .destructive) { dismiss() }
                        Button("继续编辑", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        focusedField = nil
                        commit { try store.edit(id: item.id, translation: translation, note: note) }
                    }
                    .fontWeight(.semibold)
                    .disabled(!changed)
                    .accessibilityIdentifier("saveVocabularyEdits")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focusedField = nil }
                        .fontWeight(.semibold)
                }
            }
            .alert("操作失败", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("好", role: .cancel) {}
            } message: { Text(failure ?? "") }
        }
        .tint(AppTheme.primary)
    }

    private var heroSection: some View {
        let style = VocabularyKindBadgeStyle.colors(for: item.kind)
        return Section {
            VStack(alignment: .leading, spacing: 0) {
                Rectangle()
                    .fill(AppTheme.primaryGradient)
                    .frame(height: 3)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        AppTheme.statusPill(item.kind, foreground: style.foreground, background: style.background)
                            .fixedSize()
                        if let pos = snapshot.partOfSpeech {
                            AppTheme.statusPill(pos, foreground: AppTheme.primary, background: AppTheme.primarySoft)
                                .fixedSize()
                        }
                        Spacer(minLength: 8)
                        Button {
                            UIPasteboard.general.string = item.original
                            copiedOriginal = true
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.5))
                                copiedOriginal = false
                            }
                        } label: {
                            Label(copiedOriginal ? "已复制" : "复制", systemImage: copiedOriginal ? "checkmark" : "doc.on.doc")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(copiedOriginal ? AppTheme.secondary : AppTheme.primary)
                                .fixedSize()
                        }
                        .buttonStyle(.borderless)
                    }

                    Text(item.original)
                        .font(.title3.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(AppTheme.textPrimary)
                        .textSelection(.enabled)

                    if let ipa = snapshot.ipa {
                        let sourceLabel = Text(isLocalIPA ? "本地音标 · CMUdict" : "美式 IPA")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize()
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                AppTheme.ipaBadge(ipa, local: isLocalIPA)
                                sourceLabel
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                AppTheme.ipaBadge(ipa, local: isLocalIPA)
                                sourceLabel
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .listRowInsets(EdgeInsets())
        }
        .listRowBackground(AppTheme.card)
    }

    private func editableHeader(_ title: String, modified: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.textSecondary)
            if modified {
                AppTheme.statusPill("已修改", foreground: AppTheme.primary, background: AppTheme.primarySoft)
            }
        }
    }

    private var sourceSummaryRow: some View {
        let deleted = currentTitle == nil
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: deleted ? "book.closed" : sourceIconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(deleted ? AppTheme.warning : AppTheme.primary)
                .frame(width: 34, height: 34)
                .background(
                    deleted ? AppTheme.warningSoft : AppTheme.primarySoft,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(currentTitle ?? item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)
                    if deleted {
                        AppTheme.statusPill("来源已删除", foreground: AppTheme.warning, background: AppTheme.warningSoft)
                            .fixedSize()
                    }
                }
                if let currentTitle, currentTitle != item.title {
                    Text("原课程名 · \(item.title)")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Text(snapshot.position)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textSecondary)
                Text(item.createdAt, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func commit(_ operation: () throws -> Void) {
        do {
            try operation()
            dismiss()
        } catch {
            failure = "未能写入生词本，输入已保留。\(error.localizedDescription)"
        }
    }

    @ViewBuilder private var attribution: some View {
        if let credits = snapshot.credits {
            DisclosureGroup("内容来源与许可") {
                Text(credits.original == .user ? "原文 · 手动输入" : "原文与上下文 · 课程")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.textSecondary)
                if let credit = credits.translation {
                    creditRow(credits.translationEdited ? "译文（已编辑）" : "译文", credit)
                }
                if let credit = credits.partOfSpeech { creditRow("词性", credit) }
                if let credit = credits.usIPA { creditRow("美式音标", credit) }
            }
            .font(.footnote)
        } else {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.warning)
                    .accessibilityHidden(true)
                Text("无法读取内容归属")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.warning)
            }
        }
    }

    @ViewBuilder private func creditRow(_ field: String, _ credit: VocabularyCredit) -> some View {
        switch credit {
        case .user:
            Text("\(field) · 用户填写")
                .font(.footnote)
                .foregroundStyle(AppTheme.textSecondary)
        case .course:
            Text("\(field) · 课程")
                .font(.footnote)
                .foregroundStyle(AppTheme.textSecondary)
        case .azureTranslator:
            Text("\(field) · Azure Translator")
                .font(.footnote)
                .foregroundStyle(AppTheme.textSecondary)
        case .azureDictionary:
            Text("\(field) · Azure Dictionary")
                .font(.footnote)
                .foregroundStyle(AppTheme.textSecondary)
        case .youdao:
            Text("\(field) · 有道")
                .font(.footnote)
                .foregroundStyle(AppTheme.textSecondary)
        case let .wiktionary(word, revision, source, licenseName, changes):
            if let url = URL(string: source) {
                Link("\(field) · Wiktionary 贡献者 · \(word)", destination: url)
                    .font(.footnote)
            }
            if revision == nil {
                Text("Kaikki / Wiktextract · 2026-12-13 数据")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            if let url = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                Link("\(changes) · \(licenseName)", destination: url)
                    .font(.footnote)
            }
        case .cmudict:
            Text("\(field) · 本地音标 · CMUdict")
                .font(.footnote)
                .foregroundStyle(AppTheme.textPrimary)
            Text(verbatim: license ?? "正在读取许可…")
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
                .textSelection(.enabled)
                .task {
                    let word = item.normalized
                    license = await Task.detached { try? LocalPronunciation.lookup(word).license }.value
                        ?? "本地许可读取失败，请重试。"
                }
        }
    }
}
