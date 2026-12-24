import SwiftUI
import SwiftData

struct VocabularyView: View {
    @Environment(\.modelContext) private var context
    @Query private var lessons: [Lesson]
    @State private var items: [VocabularyItem] = []
    @State private var selected: VocabularySnapshot?
    @State private var course: UUID?
    @State private var search = ""
    @State private var failed = false

    private var titles: [UUID: String] {
        Dictionary(uniqueKeysWithValues: lessons.map { ($0.id, $0.title) })
    }

    var body: some View {
        let names = titles
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = items.filter { $0.matches(course: course, search: term) }
        NavigationStack {
            Group {
                if failed {
                    ContentUnavailableView {
                        Label("无法读取生词本", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("请检查设备存储空间。")
                    } actions: {
                        Button("重试", action: reload)
                    }
                } else if items.isEmpty {
                    ContentUnavailableView("还没有收藏", systemImage: "bookmark",
                                           description: Text("在课程中选取英文或手动输入，在查询卡点「保存」。"))
                } else {
                    List {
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
                            }
                            if matches.isEmpty {
                                ContentUnavailableView("没有匹配的收藏", systemImage: "magnifyingglass",
                                                       description: Text("试试其他关键词或切换到全部课程。"))
                            }
                        } header: {
                            Text("最近收藏 · \(matches.count) 条")
                        }
                        .listRowBackground(AppTheme.card)
                    }
                    .scrollContentBackground(.hidden)
                    .searchable(text: $search, prompt: "搜索原文或译文")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { filter(names) }
                    }
                }
            }
            .background(AppTheme.canvas)
            .navigationTitle("生词本")
            .onAppear(perform: reload)
            .sheet(item: $selected, onDismiss: reload) { snapshot in
                VocabularyDetail(snapshot: snapshot, currentTitle: names[snapshot.item.lessonID])
            }
        }
    }

    private func filter(_ names: [UUID: String]) -> some View {
        var seen = Set<UUID>()
        let courses = items.filter { seen.insert($0.lessonID).inserted }
        let counts = Dictionary(grouping: courses) { $0.course(names) }
        return Picker("按课程筛选", selection: $course) {
            Text("全部课程").tag(nil as UUID?)
            ForEach(courses) { item in
                let name = item.course(names)
                let suffix = counts[name]?.count == 1 ? "" : " · \(item.lessonID.uuidString.prefix(6))"
                Text(name + suffix).tag(Optional(item.lessonID))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("vocabularyFilter")
    }

    private func row(_ item: VocabularyItem, names: [UUID: String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.original).font(.headline).lineLimit(2)
                Spacer()
                Text(item.kind).font(.caption).foregroundStyle(AppTheme.primary)
            }
            Text(item.translation.isEmpty ? "待补译" : item.translation)
                .font(.subheadline).lineLimit(2)
            HStack {
                Text(item.course(names)).lineLimit(1)
                Spacer()
                Text(item.createdAt, format: .dateTime.month().day())
            }
            .font(.caption)
            .foregroundStyle(AppTheme.textSecondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func reload() {
        do {
            items = try VocabularyStore(container: context.container).items()
            if !items.contains(where: { $0.lessonID == course }) { course = nil }
            failed = false
        } catch {
            failed = true
        }
    }
}

private struct VocabularyDetail: View {
    let snapshot: VocabularySnapshot
    private var item: VocabularyItem { snapshot.item }
    let currentTitle: String?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var translation: String
    @State private var note: String
    @State private var confirmDelete = false
    @State private var confirmDiscard = false
    @State private var failure: String?
    @State private var license: String?

    init(snapshot: VocabularySnapshot, currentTitle: String?) {
        self.snapshot = snapshot
        self.currentTitle = currentTitle
        _translation = State(initialValue: snapshot.item.translation)
        _note = State(initialValue: snapshot.note)
    }

    private var changed: Bool { translation != item.translation || note != snapshot.note }
    private var store: VocabularyStore { VocabularyStore(container: context.container) }

    var body: some View {
        NavigationStack {
            Form {
                Section(item.kind) {
                    Text(item.original).font(.title3.bold()).textSelection(.enabled)
                    if let pos = snapshot.partOfSpeech { Text(pos) }
                    if let ipa = snapshot.ipa { Text("美式音标 \(ipa)") }
                }
                Section("中文译文") {
                    TextField("补充自己的译文", text: $translation, axis: .vertical)
                        .accessibilityIdentifier("vocabularyTranslation")
                }
                Section("备注") {
                    TextField("写下用法或记忆提示", text: $note, axis: .vertical)
                        .accessibilityIdentifier("vocabularyNote")
                }
                if !snapshot.before.isEmpty || !snapshot.after.isEmpty {
                    Section("上下文") {
                        Text(SelectionContext.text(before: snapshot.before, target: item.normalized, after: snapshot.after))
                            .textSelection(.enabled)
                    }
                }
                Section("收藏时的来源") {
                    Text(currentTitle ?? "\(item.title) · 来源已删除")
                    if let currentTitle, currentTitle != item.title { Text("原课程名 · \(item.title)") }
                    Text(snapshot.position)
                    Text(item.createdAt, format: .dateTime.year().month().day().hour().minute())
                    attribution
                }
                .font(.footnote)
                Section {
                    Button("删除收藏", role: .destructive) { confirmDelete = true }
                        .accessibilityIdentifier("deleteVocabulary")
                        .alert("删除这条收藏？", isPresented: $confirmDelete) {
                            Button("取消", role: .cancel) {}
                            Button("删除", role: .destructive) { commit { try store.delete(id: item.id) } }
                        } message: {
                            Text("译文和备注也会删除，课程不受影响。")
                        }
                }
            }
            .navigationTitle("收藏详情")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(changed)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        if changed { confirmDiscard = true } else { dismiss() }
                    }
                    .confirmationDialog("放弃尚未保存的修改？", isPresented: $confirmDiscard, titleVisibility: .visible) {
                        Button("放弃修改", role: .destructive) { dismiss() }
                        Button("继续编辑", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        commit { try store.edit(id: item.id, translation: translation, note: note) }
                    }
                    .disabled(!changed)
                    .accessibilityIdentifier("saveVocabularyEdits")
                }
            }
            .alert("操作失败", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("好", role: .cancel) {}
            } message: { Text(failure ?? "") }
        }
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
                if let credit = credits.translation {
                    creditRow(credits.translationEdited ? "译文（已编辑）" : "译文", credit)
                }
                if let credit = credits.partOfSpeech { creditRow("词性", credit) }
                if let credit = credits.usIPA { creditRow("美式音标", credit) }
            }
        } else {
            Text("无法读取内容归属").foregroundStyle(AppTheme.warning)
        }
    }

    @ViewBuilder private func creditRow(_ field: String, _ credit: VocabularyCredit) -> some View {
        switch credit {
        case .user: Text("\(field) · 用户填写")
        case .course: Text("\(field) · 课程")
        case .azureTranslator: Text("\(field) · Azure Translator")
        case .azureDictionary: Text("\(field) · Azure Dictionary")
        case .youdao: Text("\(field) · 有道")
        case let .wiktionary(word, revision, source, licenseName, changes):
            if let url = URL(string: source) {
                Link("\(field) · Wiktionary 贡献者 · \(word)", destination: url)
            }
            if revision == nil { Text("Kaikki / Wiktextract · 2026-12-13 数据") }
            if let url = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                Link("\(changes) · \(licenseName)", destination: url)
            }
        case .cmudict:
            Text("\(field) · 本地音标 · CMUdict")
            Text(verbatim: license ?? "正在读取许可…")
                .task {
                    let word = item.normalized
                    license = await Task.detached { try? LocalPronunciation.lookup(word).license }.value
                        ?? "本地许可读取失败，请重试。"
                }
        }
    }
}
