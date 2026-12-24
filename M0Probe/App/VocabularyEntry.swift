import Foundation
import SwiftData

enum VocabularyKind: String, CaseIterable, Sendable {
    case word, phrase, sentence
}

// Preserve attribution per field. A local save never implies export or upload rights.
enum VocabularyCredit: Codable, Equatable, Sendable {
    case user
    case course
    case wiktionary(headword: String, revision: Int?, source: String, license: String, changes: String)
    case cmudict
    case azureTranslator, azureDictionary, youdao

    var allowsLocalStorage: Bool {
        switch self {
        case .user, .course, .cmudict: return true
        case let .wiktionary(word, _, source, license, changes):
            return !word.isEmpty && !changes.isEmpty && license == "CC BY-SA 4.0" &&
                (source.hasPrefix("https://en.wiktionary.org/") || source.hasPrefix("https://zh.wiktionary.org/"))
        case .azureTranslator, .azureDictionary, .youdao: return false
        }
    }
}

struct VocabularyField: Sendable {
    let text: String
    let credit: VocabularyCredit
}

struct VocabularyDraft: Sendable {
    let kind: VocabularyKind
    let lessonTitle: String
    let selection: QuerySelection
    let source: VocabularySource
    var translation: VocabularyField?
    var partOfSpeech: VocabularyField?
    var usIPA: VocabularyField?
    var note = ""

    init?(kind: VocabularyKind, lessonID: UUID, lessonTitle: String, selection: QuerySelection,
          transcript: VocabularyTranscript? = nil) {
        guard let source = VocabularySource(selection: selection, lessonID: lessonID, transcript: transcript)
        else { return nil }
        self.kind = kind
        self.lessonTitle = lessonTitle
        self.selection = selection
        self.source = source
    }
}

struct VocabularyCredits: Codable, Equatable {
    let original: VocabularyCredit
    var translation: VocabularyCredit?
    var translationEdited = false
    let partOfSpeech: VocabularyCredit?
    let usIPA: VocabularyCredit?
}

@Model
final class VocabularyEntry {
    @Attribute(.unique) var deduplicationKey: String
    var id: UUID
    var kind: String
    // No relationship or cascade. Deleted lessons keep their original ID and title snapshot.
    var lessonID: UUID
    var lessonTitle: String
    var original: String
    var normalizedText: String
    var before: String
    var after: String
    var translation: String?
    var partOfSpeech: String?
    var usIPA: String?
    var note: String
    var createdAt: Date
    var updatedAt: Date
    private var sourceData: Data
    private var creditsData: Data

    init(draft: VocabularyDraft, key: String) throws {
        let fields = [draft.translation, draft.partOfSpeech, draft.usIPA].compactMap { $0 }
        guard fields.allSatisfy({ $0.credit.allowsLocalStorage }) else {
            throw VocabularyStore.Failure.permissionRequired
        }
        let origin: VocabularyCredit = draft.selection.source == .manual ? .user : .course
        let credits = VocabularyCredits(original: origin, translation: draft.translation?.credit,
                                        partOfSpeech: draft.partOfSpeech?.credit, usIPA: draft.usIPA?.credit)
        let now = Date()
        id = UUID()
        deduplicationKey = key
        kind = draft.kind.rawValue
        lessonID = draft.source.lessonID
        lessonTitle = draft.lessonTitle
        original = draft.selection.original
        normalizedText = draft.selection.text
        before = draft.selection.before
        after = draft.selection.after
        translation = draft.translation?.text
        partOfSpeech = draft.partOfSpeech?.text
        usIPA = draft.usIPA?.text
        note = draft.note
        createdAt = now
        updatedAt = now
        sourceData = try JSONEncoder().encode(draft.source)
        creditsData = try JSONEncoder().encode(credits)
    }

    func source() throws -> VocabularySource {
        try JSONDecoder().decode(VocabularySource.self, from: sourceData)
    }

    func credits() throws -> VocabularyCredits {
        try JSONDecoder().decode(VocabularyCredits.self, from: creditsData)
    }

    func edit(translation newText: String?, note: String) throws {
        let value = newText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? newText : nil
        if value != translation {
            var attribution = try credits()
            // Editing a supplied definition must not erase the supplier's attribution.
            attribution.translation = value == nil ? nil : (attribution.translation ?? .user)
            attribution.translationEdited = value != nil
            creditsData = try JSONEncoder().encode(attribution)
            translation = value
        }
        self.note = note
        updatedAt = Date()
    }
}
