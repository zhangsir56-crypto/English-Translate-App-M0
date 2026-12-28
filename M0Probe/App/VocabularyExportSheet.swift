import SwiftUI
import UIKit
import SwiftData
import UniformTypeIdentifiers

// A permission is explicit for this export only. An empty byline means no extra notice is required.
struct VocabularyExportBatch: Identifiable, Sendable {
    let id = UUID()
    let entries: [VocabularySnapshot]
    let scope: String
    let timeZone: TimeZone

    struct Material: Identifiable {
        let id: UUID
        let title: String
    }

    var materials: [Material] {
        var seen = Set<UUID>()
        let courses = entries.compactMap { entry -> Material? in
            let item = entry.item
            guard entry.credits?.original == .course, seen.insert(item.lessonID).inserted else { return nil }
            return Material(id: item.lessonID, title: item.title)
        }
        let counts = Dictionary(grouping: courses, by: \.title)
        return courses.map { course in
            guard counts[course.title]?.count != 1 else { return course }
            return Material(id: course.id, title: "\(course.title) · \(course.id.uuidString.prefix(6))")
        }
    }

    func export(permissions: [UUID: String]) throws -> VocabularyExport {
        try build(permissions: permissions, exclude: nil)
    }

    func imaPreview(permissions: [UUID: String]) throws -> IMAPreview {
        var omitted = Set<String>()
        let export = try build(permissions: permissions) { label, provider in
            omitted.insert(label + " · " + provider)
        }
        return IMAPreview(export: export, omitted: omitted.sorted())
    }

    private func build(permissions: [UUID: String], exclude: ((String, String) -> Void)?) throws -> VocabularyExport {
        let date = ISO8601DateFormatter()
        date.timeZone = timeZone
        var cmu: String?
        let rows = try entries.map { entry -> VocabularyExport.Row in
            try Task.checkCancellation()
            let item = entry.item
            guard let source = entry.source, source.lessonID == item.lessonID,
                  let credits = entry.credits else { throw VocabularyExport.Failure.incomplete }
            var start = "", end = "", pages = ""
            let origin: String
            switch source.location {
            case .manual:
                guard credits.original == .user else { throw VocabularyExport.Failure.incomplete }
                origin = "手动输入"
            case .transcript:
                guard credits.original == .course, let clip = source.playback,
                      clip.startMs >= 0, clip.endMs > clip.startMs else { throw VocabularyExport.Failure.incomplete }
                start = VocabularyExport.seconds(clip.startMs)
                end = VocabularyExport.seconds(clip.endMs)
                origin = clip.usesWordTimes ? "课程字幕（词级时间）" : "课程字幕（字幕段时间）"
            case .pdf(_, let spans):
                guard credits.original == .course, !spans.isEmpty,
                      spans.allSatisfy({ $0.index >= 0 && $0.index < Int.max }) else {
                    throw VocabularyExport.Failure.incomplete
                }
                pages = Set(spans.map { $0.index + 1 }).sorted().map { String($0) }.joined(separator: "、")
                origin = "课程 PDF"
            }

            var notices = ["原文 · " + origin]
            if credits.original == .course {
                guard let byline = permissions[item.lessonID] else { throw VocabularyExport.Failure.unconfirmed }
                if !byline.isEmpty { notices.append("材料署名 · " + byline) }
            }
            func allowed(_ text: String, _ credit: VocabularyCredit?, _ label: String) -> String {
                guard let exclude, let credit, !text.isEmpty else { return text }
                switch credit {
                case .azureDictionary: exclude(label, "Azure Dictionary")
                case .azureTranslator: exclude(label, "Azure Translator")
                case .youdao: exclude(label, "有道")
                case .wiktionary: exclude(label, "Wiktionary")
                case .user, .course, .cmudict: return text
                }
                return ""
            }
            let translation = allowed(item.translation, credits.translation, "中文")
            let part = allowed(entry.partOfSpeech ?? "", credits.partOfSpeech, "词性")
            let ipa = allowed(entry.ipa ?? "", credits.usIPA, "美式音标")
            let fields: [(String, String, VocabularyCredit?)] = [
                (credits.translationEdited ? "中文（用户编辑）" : "中文", translation, credits.translation),
                ("词性", part, credits.partOfSpeech),
                ("美式音标", ipa, credits.usIPA)
            ]
            var sources: [(VocabularyCredit, [String])] = []
            for (label, value, credit) in fields where !value.isEmpty {
                guard let credit else { throw VocabularyExport.Failure.incomplete }
                if let index = sources.firstIndex(where: { $0.0 == credit }) {
                    sources[index].1.append(label)
                } else {
                    sources.append((credit, [label]))
                }
            }
            for (credit, labels) in sources {
                let notice: String
                switch credit {
                case .user: notice = "用户填写"
                case .course:
                    guard permissions[item.lessonID] != nil else { throw VocabularyExport.Failure.unconfirmed }
                    notice = "课程材料"
                case .azureDictionary: throw VocabularyExport.Failure.restricted("Azure Dictionary")
                case .azureTranslator: throw VocabularyExport.Failure.restricted("Azure Translator")
                case .youdao: throw VocabularyExport.Failure.restricted("有道")
                case .cmudict:
                    if cmu == nil { cmu = try LocalPronunciation.lookup("").license }
                    guard let cmu, !cmu.isEmpty else { throw VocabularyExport.Failure.incomplete }
                    notice = "本地音标 · CMUdict\n" + cmu
                case let .wiktionary(word, revision, link, license, changes):
                    let canonical: String?
                    if let revision {
                        canonical = "https://en.wiktionary.org/w/index.php?oldid=\(revision)"
                    } else {
                        canonical = URL(string: "https://zh.wiktionary.org/wiki/")?
                            .appendingPathComponent(word.replacingOccurrences(of: " ", with: "_")).absoluteString
                    }
                    guard !word.isEmpty, !changes.isEmpty, license == "CC BY-SA 4.0", link == canonical else {
                        throw VocabularyExport.Failure.restricted("Wiktionary")
                    }
                    let dataset = revision == nil ? " · Kaikki / Wiktextract 2026-12-13" : ""
                    notice = "Wiktionary 贡献者 · \(word) · \(link)\(dataset) · \(changes) · \(license) https://creativecommons.org/licenses/by-sa/4.0/"
                }
                notices.append(labels.joined(separator: "、") + " · " + notice)
            }
            if !entry.note.isEmpty { notices.append("备注 · 用户填写") }
            var context = ""
            if !entry.before.isEmpty || !entry.after.isEmpty {
                context = [entry.before, "【\(item.original)】", entry.after].filter { !$0.isEmpty }.joined(separator: " ")
            }
            return VocabularyExport.Row(kind: item.kind, original: item.original, translation: translation,
                                        partOfSpeech: part, ipa: ipa, title: item.title,
                                        context: context, start: start, end: end, pages: pages, note: entry.note,
                                        created: date.string(from: item.createdAt), attribution: notices.joined(separator: "\n"))
        }
        return try VocabularyExport(rows: rows)
    }
}

private struct VocabularyActivity: UIViewControllerRepresentable {
    let file: VocabularyShareFile
    let finish: @MainActor (String) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file.url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, error in
            let message = error != nil ? "分享失败，请检查目标应用后重试。" : (completed ? "分享已完成。" : "已取消分享，可重试。")
            Task { @MainActor in finish(message) }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct VocabularyFile: FileDocument {
    static var readableContentTypes: [UTType] { VocabularyFileFormat.allCases.map(\.contentType) }

    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct VocabularyExportButton: View {
    let course: UUID?
    @Environment(\.modelContext) private var context
    @State private var batch: VocabularyExportBatch?
    @State private var preparing = false
    @State private var preparation: Task<Void, Never>?
    @State private var errorMessage: String?

    var body: some View {
        Menu {
            if let course {
                Button("当前课程全部收藏") { prepare(course) }
            }
            Button("全部课程收藏") { prepare(nil) }
        } label: {
            if preparing {
                ProgressView()
            } else {
                Image(systemName: "square.and.arrow.up")
            }
        }
        .tint(AppTheme.primary)
        .disabled(preparing)
        .onDisappear { preparation?.cancel() }
        .accessibilityLabel(preparing ? "准备导出…" : "导出收藏")
        .accessibilityIdentifier("exportVocabulary")
        .sheet(item: $batch) { VocabularyExportSheet(batch: $0) }
        .alert("无法准备导出", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func prepare(_ id: UUID?) {
        guard !preparing else { return }
        preparing = true
        let reader = VocabularyReader(container: context.container)
        preparation = Task { @MainActor in
            defer { preparing = false; preparation = nil }
            do {
                let records = try await reader.exportSnapshots(course: id)
                guard !Task.isCancelled else { return }
                batch = VocabularyExportBatch(entries: records, scope: id == nil ? "全部课程" : records[0].item.title,
                                              timeZone: .current)
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }
}

private struct VocabularyExportSheet: View {
    let batch: VocabularyExportBatch
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var format = VocabularyFileFormat.csv
    @State private var confirmed = Set<UUID>()
    @State private var bylines: [UUID: String] = [:]
    @State private var generating = false
    @State private var file: VocabularyFile?
    @State private var filename = ""
    @State private var saving = false
    @State private var shareFile: VocabularyShareFile?
    @State private var showingIMA = false
    @State private var message: String?

    var body: some View {
        let materials = batch.materials
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 0) {
                        Rectangle()
                            .fill(AppTheme.primaryGradient)
                            .frame(height: 3)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(batch.scope)
                                    .font(.headline)
                                    .fontDesign(.rounded)
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(2)
                                Spacer(minLength: 8)
                                AppTheme.statusPill("\(batch.entries.count) 条", foreground: AppTheme.primary, background: AppTheme.primarySoft)
                                    .fixedSize()
                            }
                            if typeSize.isAccessibilitySize {
                                formatPicker.pickerStyle(.menu)
                            } else {
                                formatPicker.pickerStyle(.segmented)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text("按收藏时间从新到旧排列，使用收藏时的课程名。搜索词不影响范围。关闭后重新打开可刷新快照。")
                }
                .listRowBackground(AppTheme.card)
                Section {
                    Button {
                        showingIMA = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "tray.and.arrow.up.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.secondary)
                                .frame(width: 30, height: 30)
                                .background(AppTheme.secondarySoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("写入 ima 知识库")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text("独立授权、预览排除字段并回读核对")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.textSecondary.opacity(0.6))
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("写入 ima 知识库")
                    .accessibilityIdentifier("writeVocabularyIMA")
                } footer: {
                    Text("使用本次收藏快照，单独确认上传权限，无需生成文件。")
                }
                .listRowBackground(AppTheme.card)
                if !materials.isEmpty {
                    Section {
                        ForEach(materials) { material in
                            Toggle(isOn: Binding(get: { confirmed.contains(material.id) }, set: { enabled in
                                if enabled { confirmed.insert(material.id) } else { confirmed.remove(material.id) }
                            })) {
                                Text(material.title)
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.textPrimary)
                            }
                            if confirmed.contains(material.id) {
                                TextField("如需署名，请填写作者及出处", text: Binding(
                                    get: { bylines[material.id] ?? "" },
                                    set: { bylines[material.id] = $0 }
                                ), axis: .vertical)
                                .lineLimit(1...4)
                            }
                        }
                    } header: {
                        HStack(spacing: 6) {
                            Text("我有权导出以下课程的选文和上下文")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.textSecondary)
                            Spacer(minLength: 4)
                            let ready = confirmed.count == materials.count
                            AppTheme.statusPill(
                                "\(confirmed.count)/\(materials.count)",
                                foreground: ready ? AppTheme.secondary : AppTheme.warning,
                                background: ready ? AppTheme.secondarySoft : AppTheme.warningSoft
                            )
                            .fixedSize()
                        }
                    } footer: {
                        Text("请逐课确认并填写所需署名。仅用于本次导出。")
                    }
                    .listRowBackground(AppTheme.card)
                }
                Section {
                    let canExport = confirmed.count == materials.count
                    Button { generate(share: false) } label: {
                        HStack(spacing: 8) {
                            if generating {
                                ProgressView()
                                    .tint(Color.white)
                                Text("正在生成…")
                            } else {
                                Image(systemName: "folder")
                                Text("存储到文件")
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(canExport ? Color.white : AppTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            canExport ? AnyShapeStyle(AppTheme.primaryGradient) : AnyShapeStyle(AppTheme.pillBackground),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(.borderless)
                    .disabled(!canExport)
                    .accessibilityIdentifier("saveVocabularyFile")

                    Button { generate(share: true) } label: {
                        Label("系统分享", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(canExport ? AppTheme.primary : AppTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                canExport ? AppTheme.primarySoft : AppTheme.pillBackground,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                    }
                    .buttonStyle(.borderless)
                    .disabled(!canExport)
                    .accessibilityIdentifier("shareVocabularyFile")

                    if let message {
                        let ok = message == "已存储文件。" || message == "分享已完成。"
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(ok ? AppTheme.secondary : AppTheme.warning)
                                .accessibilityHidden(true)
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ok ? AppTheme.secondarySoft : AppTheme.warningSoft,
                                    in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
                    }
                } footer: {
                    Text("请确认手动输入的内容也可导出，不含敏感信息。CSV 会给可能被识别为公式的文本加前导单引号。")
                }
                .listRowBackground(AppTheme.card)
                if format == .xlsx {
                    Section {
                        DisclosureGroup("Excel 写入组件与许可") {
                            Link("libxlsxwriter 1.2.4 源码", destination: URL(string: "https://github.com/jmcnamara/libxlsxwriter/tree/2894634d65cee6021901a165bfc2bb0fad6da193")!)
                                .font(.footnote)
                            if let url = Bundle.main.url(forResource: "libxlsxwriter-v1.2.4-License", withExtension: "txt"),
                               let notice = try? String(contentsOf: url, encoding: .utf8) {
                                Text(verbatim: notice)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .textSelection(.enabled)
                            }
                        }
                        .font(.footnote)
                    }
                    .listRowBackground(AppTheme.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .disabled(generating)
            .onChange(of: format) { _, _ in message = nil }
            .onChange(of: confirmed) { _, _ in message = nil }
            .onChange(of: bylines) { _, _ in message = nil }
            .onChange(of: saving) { _, active in if !active { file = nil } }
            .interactiveDismissDisabled(generating)
            .navigationTitle("导出收藏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .disabled(generating)
                        .accessibilityIdentifier("closeVocabularyExport")
                }
            }
            .sheet(isPresented: $showingIMA) { IMAView(batch: batch) }
            .sheet(item: $shareFile) { item in
                VocabularyActivity(file: item) { result in
                    message = result
                    shareFile = nil
                }
            }
            .fileExporter(isPresented: $saving, document: file,
                          contentType: format.contentType,
                          defaultFilename: filename) { result in
                switch result {
                case .success: message = "已存储文件。"
                case .failure: message = "未能存储，检查可用空间和目标位置后重试。"
                }
                file = nil
            }
        }
        .tint(AppTheme.primary)
    }

    private var formatPicker: some View {
        Picker("格式", selection: $format) {
            ForEach(VocabularyFileFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
    }

    private func generate(share: Bool) {
        let permissions = Dictionary(uniqueKeysWithValues: confirmed.map { ($0, bylines[$0] ?? "") })
        let snapshot = batch
        let selected = format
        file = nil
        message = nil
        generating = true
        Task { @MainActor in
            defer { generating = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) { () throws -> (Data, VocabularyShareFile?) in
                    let bytes = try selected.data(for: snapshot.export(permissions: permissions))
                    let item = share ? try VocabularyShareFile(data: bytes, format: selected) : nil
                    return (bytes, item)
                }.value
                if let item = result.1 {
                    shareFile = item
                } else {
                    filename = "生词本-\(UUID().uuidString.prefix(8)).\(selected.suffix)"
                    file = VocabularyFile(data: result.0)
                    saving = true
                }
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
