import Foundation
import SwiftData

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
        var query = FetchDescriptor<VocabularyEntry>(predicate: #Predicate { $0.id == id })
        query.fetchLimit = 1
        guard let entry = try context.fetch(query).first else { throw Failure.missingEntry }
        try body(entry, context)
        try commit(context)
    }

    private func commit(_ context: ModelContext) throws {
        do { try persist(context) }
        catch {
            context.rollback()
            throw error
        }
    }
}
