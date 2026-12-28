import Foundation
import SwiftData

// Search rows stay small. Only the selected entry needs context, source and credits.
struct VocabularyItem: Identifiable {
    let id: UUID
    let lessonID: UUID
    let title: String
    let kind: String
    let original: String
    let normalized: String
    let translation: String
    let createdAt: Date

    init(_ entry: VocabularyEntry) {
        id = entry.id
        lessonID = entry.lessonID
        title = entry.lessonTitle
        kind = VocabularyKind(rawValue: entry.kind)?.title ?? "选文"
        original = entry.original
        normalized = entry.normalizedText
        translation = entry.translation ?? ""
        createdAt = entry.createdAt
    }

    func course(_ titles: [UUID: String]) -> String {
        titles[lessonID] ?? "\(title) · 来源已删除"
    }

    func matches(course: UUID?, search: String) -> Bool {
        guard course == nil || course == lessonID else { return false }
        return search.isEmpty || original.localizedStandardContains(search) ||
            normalized.localizedStandardContains(search) || translation.localizedStandardContains(search)
    }
}

struct VocabularySnapshot: Identifiable {
    let item: VocabularyItem
    var id: UUID { item.id }
    let note: String
    let partOfSpeech: String?
    let ipa: String?
    let before: String
    let after: String
    let source: VocabularySource?
    let credits: VocabularyCredits?

    init(_ entry: VocabularyEntry) {
        item = VocabularyItem(entry)
        note = entry.note
        partOfSpeech = entry.partOfSpeech
        ipa = entry.usIPA
        before = entry.before
        after = entry.after
        source = try? entry.source()
        credits = try? entry.credits()
    }

    var position: String {
        guard let source else { return "无法读取来源位置" }
        switch source.location {
        case .manual: return "手动输入"
        case .pdf(_, let spans):
            let pages = Set(spans.map { $0.index + 1 }).sorted()
            return "PDF 第 " + pages.map { String($0) }.joined(separator: "、") + " 页"
        case .transcript:
            guard let clip = source.playback else { return "英文字幕" }
            func time(_ ms: Int) -> String {
                String(format: "%02d:%02d.%03d", ms / 60000, ms / 1000 % 60, ms % 1000)
            }
            let label = clip.usesWordTimes ? "词级时间" : "字幕段"
            return "\(label) · \(time(clip.startMs)) – \(time(clip.endMs))"
        }
    }
}

// Nonisolated async reads create their own context off the UI actor. Only values cross back.
struct VocabularyReader: Sendable {
    let container: ModelContainer

    func items() async throws -> [VocabularyItem] {
        try Task.checkCancellation()
        let context = ModelContext(container)
        var query = FetchDescriptor<VocabularyEntry>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        query.propertiesToFetch = [\.id, \.lessonID, \.lessonTitle, \.kind, \.original,
                                   \.normalizedText, \.translation, \.createdAt]
        return try context.fetch(query).map { entry in
            try Task.checkCancellation()
            return VocabularyItem(entry)
        }
    }

    // One read of committed values. The picker and encoders never consult live models again.
    func exportSnapshots(course: UUID?) async throws -> [VocabularySnapshot] {
        try Task.checkCancellation()
        let context = ModelContext(container)
        var request = FetchDescriptor<VocabularyEntry>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse), SortDescriptor(\.deduplicationKey)]
        )
        if let id = course { request.predicate = #Predicate<VocabularyEntry> { $0.lessonID == id } }
        let entries = try context.fetch(request)
        guard !entries.isEmpty else { throw VocabularyExport.Failure.empty }
        return try entries.map { entry in
            try Task.checkCancellation()
            return VocabularySnapshot(entry)
        }
    }
}

// All writes are serialized. A short-lived context isolates failures from lesson progress.
@MainActor
struct VocabularyStore {
    enum Failure: LocalizedError {
        case missingEntry, permissionRequired

        var errorDescription: String? {
            switch self {
            case .missingEntry: return "该收藏已不存在。"
            case .permissionRequired: return "部分内容的保存许可尚未确认，请核对来源后再保存。"
            }
        }
    }

    enum SaveResult: Equatable {
        case inserted(UUID)
        case existing(UUID)
    }

    private let container: ModelContainer
    private let persist: (ModelContext) throws -> Void

    init(container: ModelContainer, persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        self.container = container
        self.persist = persist
    }

    func snapshot(id: UUID) throws -> VocabularySnapshot {
        let context = ModelContext(container)
        return try VocabularySnapshot(find(id: id, in: context))
    }

    func save(_ draft: VocabularyDraft) throws -> SaveResult {
        let key = try draft.source.key(for: draft.selection.text)
        let context = ModelContext(container)
        context.autosaveEnabled = false
        var query = FetchDescriptor<VocabularyEntry>(predicate: #Predicate { $0.deduplicationKey == key })
        query.fetchLimit = 1
        if let existing = try context.fetch(query).first { return .existing(existing.id) }

        let entry = try VocabularyEntry(draft: draft, key: key)
        context.insert(entry)
        try commit(context)
        return .inserted(entry.id)
    }

    func edit(id: UUID, translation: String?, note: String) throws {
        try change(id: id) { entry, _ in
            try entry.edit(translation: translation, note: note)
        }
    }

    func delete(id: UUID) throws {
        try change(id: id) { entry, context in context.delete(entry) }
    }

    private func change(id: UUID, body: (VocabularyEntry, ModelContext) throws -> Void) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let entry = try find(id: id, in: context)
        try body(entry, context)
        try commit(context)
    }

    private func find(id: UUID, in context: ModelContext) throws -> VocabularyEntry {
        var query = FetchDescriptor<VocabularyEntry>(predicate: #Predicate { $0.id == id })
        query.fetchLimit = 1
        guard let entry = try context.fetch(query).first else { throw Failure.missingEntry }
        return entry
    }

    private func commit(_ context: ModelContext) throws {
        do { try persist(context) }
        catch {
            context.rollback()
            throw error
        }
    }
}
