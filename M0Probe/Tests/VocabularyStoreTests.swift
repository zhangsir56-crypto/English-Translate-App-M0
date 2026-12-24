#if !SWIFT_PACKAGE
import Foundation
import SwiftData
import XCTest
@testable import M0Probe

final class VocabularyStoreTests: XCTestCase {
    private func makeDraft(_ id: UUID, _ text: String, kind: VocabularyKind = .word) throws -> VocabularyDraft {
        let selection = try XCTUnwrap(QuerySelection.manual(text))
        return try XCTUnwrap(VocabularyDraft(kind: kind, lessonID: id, lessonTitle: "原课程", selection: selection))
    }

    @MainActor
    private func memoryStore() throws -> ModelContainer {
        try ModelContainer(for: Lesson.self, VocabularyEntry.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @MainActor
    private func entries(_ container: ModelContainer) throws -> [VocabularyEntry] {
        // Read through a different context to observe only committed changes.
        let context = ModelContext(container)
        return try context.fetch(FetchDescriptor<VocabularyEntry>())
    }

    @MainActor
    func testUpgradeFromLessonOnlyStoreAndReopenAfterDeletion() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let configuration = ModelConfiguration(url: dir.appendingPathComponent("upgrade.store"))
        let data = Data(#"{"mediaSHA256":"track","captions":[{"text":"We go now.","startMs":0,"endMs":2100}]}"#.utf8)
        let lessonID: UUID
        do {
            let legacy = try ModelContainer(for: Lesson.self, configurations: configuration)
            let lesson = Lesson(title: "原课程")
            lessonID = lesson.id
            lesson.mediaFingerprint = "track"
            lesson.mediaPath = "sample.mp3"
            lesson.transcriptData = data
            lesson.duration = 3
            lesson.position = 1.25
            lesson.pdfPage = 4
            legacy.mainContext.insert(lesson)
            try legacy.mainContext.save()
        }
        let entryID: UUID
        do {
            let upgraded = try ModelContainer(for: Lesson.self, VocabularyEntry.self, configurations: configuration)
            let context = upgraded.mainContext
            XCTAssertTrue(try entries(upgraded).isEmpty)
            let lesson = try XCTUnwrap(context.fetch(FetchDescriptor<Lesson>()).first)
            XCTAssertEqual(lesson.id, lessonID)
            XCTAssertEqual(lesson.position, 1.25)
            XCTAssertEqual(lesson.pdfPage, 4)
            XCTAssertEqual(lesson.mediaPath, "sample.mp3")
            XCTAssertEqual(lesson.transcriptData, data)
            let cues = try SavedTranscript.decode(data, fingerprint: "track", duration: lesson.duration)
            let selection = try XCTUnwrap(CaptionText(cues).selection(NSRange(location: 3, length: 2),
                                                                      lessonID: lessonID, version: 1))
            let transcript = try XCTUnwrap(VocabularyTranscript(lessonID: lessonID, displayVersion: 1,
                                                               mediaFingerprint: "track", taskID: nil, captions: cues))
            let draft = try XCTUnwrap(VocabularyDraft(kind: .word, lessonID: lessonID, lessonTitle: lesson.title,
                                                      selection: selection, transcript: transcript))
            let store = VocabularyStore(container: upgraded)
            guard case let .inserted(id) = try store.save(draft) else { return XCTFail("Expected insert") }
            entryID = id
            lesson.title = "新标题"
            try context.save()
            let renamed = try XCTUnwrap(VocabularyDraft(kind: .word, lessonID: lessonID, lessonTitle: lesson.title,
                                                        selection: selection, transcript: transcript))
            XCTAssertEqual(try store.save(renamed), .existing(entryID))
            let source = try XCTUnwrap(entries(upgraded).first).source()
            XCTAssertEqual(source.availability(lessonID: lesson.id, media: lesson.mediaFingerprint,
                                               revision: transcript.revision), .available)
            context.delete(lesson)
            try context.save()
        }
        let reopened = try ModelContainer(for: Lesson.self, VocabularyEntry.self, configurations: configuration)
        XCTAssertEqual(try reopened.mainContext.fetchCount(FetchDescriptor<Lesson>()), 0)
        let saved = try XCTUnwrap(reopened.mainContext.fetch(FetchDescriptor<VocabularyEntry>()).first)
        XCTAssertEqual(saved.id, entryID)
        XCTAssertEqual(saved.lessonID, lessonID)
        XCTAssertEqual(saved.lessonTitle, "原课程")
        XCTAssertEqual(saved.original, "go")
        XCTAssertEqual(saved.before, "We")
        XCTAssertEqual(saved.after, "now.")
        XCTAssertNil(saved.translation)
        XCTAssertEqual(try saved.source().availability(lessonID: nil), .lessonDeleted)
        XCTAssertEqual(try saved.credits().original, .course)
    }

    @MainActor
    func testOriginalOnlyEditDuplicateAndDelete() throws {
        let container = try memoryStore()
        let store = VocabularyStore(container: container)
        let lesson = UUID()
        let draft = try makeDraft(lesson, "go on", kind: .phrase)
        guard case let .inserted(id) = try store.save(draft) else { return XCTFail("Expected insert") }
        let original = try XCTUnwrap(entries(container).first)
        XCTAssertNil(original.translation)
        let created = original.createdAt
        try store.edit(id: id, translation: "继续", note: "第一行\n第二行 😀")
        var again = try makeDraft(lesson, "  go\non ", kind: .phrase)
        again.translation = VocabularyField(text: "不应覆盖", credit: .user)
        XCTAssertEqual(try store.save(again), .existing(id))
        let saved = try XCTUnwrap(entries(container).first)
        XCTAssertEqual(saved.kind, "phrase")
        XCTAssertEqual(saved.translation, "继续")
        XCTAssertEqual(saved.note, "第一行\n第二行 😀")
        XCTAssertEqual(saved.createdAt, created)
        XCTAssertEqual(try saved.credits().translation, .user)
        _ = try store.save(makeDraft(UUID(), "go on", kind: .phrase))
        _ = try store.save(makeDraft(lesson, "We go on.", kind: .sentence))
        XCTAssertEqual(try entries(container).count, 3)
        try store.delete(id: id)
        XCTAssertEqual(try entries(container).count, 2)
        XCTAssertThrowsError(try store.delete(id: id))
    }

    @MainActor
    func testCreditRestrictionsAndEditingDoNotLoseAttribution() throws {
        let container = try memoryStore()
        let store = VocabularyStore(container: container)
        var draft = try makeDraft(UUID(), "break")
        for credit in [VocabularyCredit.azureDictionary, .azureTranslator, .youdao] {
            draft.translation = VocabularyField(text: "仅测试", credit: credit)
            XCTAssertThrowsError(try store.save(draft))
        }
        draft.translation = nil
        draft.partOfSpeech = VocabularyField(text: "n.", credit: .azureDictionary)
        XCTAssertThrowsError(try store.save(draft))
        XCTAssertTrue(try entries(container).isEmpty)
        let wiki = VocabularyCredit.wiktionary(headword: "break", revision: nil,
                                               source: "https://zh.wiktionary.org/wiki/break",
                                               license: "CC BY-SA 4.0", changes: "自写测试样本")
        draft.translation = VocabularyField(text: "休息", credit: wiki)
        draft.partOfSpeech = VocabularyField(text: "名词", credit: wiki)
        draft.usIPA = VocabularyField(text: "/bɹeɪk/", credit: .cmudict)
        guard case let .inserted(id) = try store.save(draft) else { return XCTFail("Expected insert") }
        try store.edit(id: id, translation: "休息片刻", note: "")
        let saved = try XCTUnwrap(entries(container).first)
        let credits = try saved.credits()
        XCTAssertEqual(credits.translation, wiki)
        XCTAssertTrue(credits.translationEdited)
        XCTAssertEqual(credits.partOfSpeech, wiki)
        XCTAssertEqual(credits.usIPA, .cmudict)
        XCTAssertEqual(saved.usIPA, "/bɹeɪk/")
        XCTAssertEqual(saved.partOfSpeech, "名词")
    }

    @MainActor
    func testFailedWritesDoNotAffectEntriesOrUnrelatedLessonChanges() throws {
        let container = try memoryStore()
        let lesson = Lesson(title: "未保存的课程进度")
        container.mainContext.autosaveEnabled = false
        container.mainContext.insert(lesson)
        let draft = try makeDraft(lesson.id, "play")
        let failing = VocabularyStore(container: container) { _ in throw CocoaError(.fileWriteOutOfSpace) }
        XCTAssertThrowsError(try failing.save(draft))
        XCTAssertTrue(try entries(container).isEmpty)
        let store = VocabularyStore(container: container)
        guard case let .inserted(id) = try store.save(draft) else { return XCTFail("Expected insert") }
        XCTAssertThrowsError(try failing.edit(id: id, translation: "播放", note: "new"))
        XCTAssertThrowsError(try failing.delete(id: id))
        let saved = try XCTUnwrap(entries(container).first)
        XCTAssertNil(saved.translation)
        XCTAssertEqual(saved.note, "")
        XCTAssertEqual(saved.id, id)
        XCTAssertTrue(container.mainContext.hasChanges)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Lesson>()), 0)
    }
}
#endif
