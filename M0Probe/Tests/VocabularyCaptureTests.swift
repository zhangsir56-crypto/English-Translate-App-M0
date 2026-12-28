#if !SWIFT_PACKAGE
import Foundation
import SwiftData
import XCTest
@testable import M0Probe

final class VocabularyCaptureTests: XCTestCase {
    private func draft(_ text: String, lesson: UUID = UUID()) throws -> VocabularyDraft {
        let selection = try XCTUnwrap(QuerySelection.manual(text))
        return try XCTUnwrap(VocabularyDraft(kind: .suggested(for: selection.text), lessonID: lesson,
                                              lessonTitle: "原课程", selection: selection))
    }

    func testTypesAndOriginalOnlyWithoutDictionary() throws {
        XCTAssertEqual(try draft("hello").kind, .word)
        XCTAssertEqual(try draft("take a seat").kind, .phrase)
        var sentence = try draft("Can we leave now?")
        XCTAssertEqual(sentence.kind, .sentence)
        XCTAssertTrue(QueryLexicon(sentence.selection.text).apply(.original, to: &sentence))
        XCTAssertNil(sentence.translation)
        XCTAssertNil(sentence.usIPA)
        XCTAssertNil(sentence.partOfSpeech)
    }

    func testOnlyChosenSenseAndExactPronunciationAreCaptured() throws {
        let result = QueryLexicon("go")
        let entry = try XCTUnwrap(result.entry)
        XCTAssertGreaterThan(entry.senses.count, 1)
        var word = try draft("go")
        XCTAssertTrue(result.apply(.definition(1), to: &word))
        let sense = QueryLexicon.parse(entry.senses[1])
        XCTAssertEqual(word.translation?.text, sense.body)
        XCTAssertEqual(word.partOfSpeech?.text, "动词")
        XCTAssertEqual(word.usIPA?.text, entry.usIPA)
        XCTAssertEqual(word.partOfSpeech?.credit, word.translation?.credit)
        guard case let .wiktionary(headword, _, url, _, _)? = word.translation?.credit else {
            return XCTFail("Missing Wiktionary attribution")
        }
        XCTAssertEqual(headword, "go")
        XCTAssertEqual(url, entry.url?.absoluteString)
        var phoneticsOnly = try draft("go")
        XCTAssertTrue(result.apply(.pronunciation, to: &phoneticsOnly))
        XCTAssertNotNil(phoneticsOnly.usIPA)
        XCTAssertNil(phoneticsOnly.translation)
        XCTAssertNil(phoneticsOnly.partOfSpeech)
    }

    func testLateOrInvalidSelectionCannotSupplyFields() throws {
        var other = try draft("hospital")
        XCTAssertFalse(QueryLexicon("go").apply(.definition(0), to: &other))
        XCTAssertFalse(QueryLexicon("hospital").apply(.definition(-1), to: &other))
        XCTAssertNil(other.translation)
        XCTAssertNil(other.usIPA)
        let related = QueryLexicon("running")
        XCTAssertEqual(related.entry?.headword, "run")
        XCTAssertEqual(related.ipa?.credit, .cmudict)
    }

    @MainActor
    func testListReadsCommittedEditsSearchesAndFiltersByID() async throws {
        let container = try ModelContainer(for: Lesson.self, VocabularyEntry.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = VocabularyStore(container: container)
        let first = UUID(), second = UUID()
        guard case let .inserted(id) = try store.save(draft("take\ncare", lesson: first)) else {
            return XCTFail("Expected first insert")
        }
        let context = ModelContext(container)
        let stored = try XCTUnwrap(context.fetch(FetchDescriptor<VocabularyEntry>()).first)
        stored.createdAt = Date(timeIntervalSince1970: 1)
        try context.save()
        _ = try store.save(draft("take care", lesson: second))
        try store.edit(id: id, translation: "保重", note: "告别")
        XCTAssertEqual(try store.save(draft("take care", lesson: first)), .existing(id))
        let reader = VocabularyReader(container: container)
        let rows = try await reader.items()
        XCTAssertEqual(rows.map(\.lessonID), [second, first])
        XCTAssertEqual(rows.filter { $0.matches(course: nil, search: "TAKE CARE") }.count, 2)
        XCTAssertEqual(rows.filter { $0.matches(course: first, search: "重") }.map(\.id), [id])
        XCTAssertFalse(rows[1].matches(course: second, search: ""))
        XCTAssertEqual(try store.snapshot(id: id).note, "告别")
        XCTAssertEqual(rows[1].course([first: "新标题"]), "新标题")
        XCTAssertEqual(rows[1].course([second: "原课程"]), "原课程 · 来源已删除")
        try store.delete(id: id)
        XCTAssertThrowsError(try store.snapshot(id: id))
        let remaining = try await reader.items()
        XCTAssertEqual(remaining.map(\.lessonID), [second])
    }

    @MainActor
    func testSourceActionsSurviveRenameAndRejectWrongTaskOrReplacedBytes() throws {
        let lesson = Lesson(title: "原名")
        let path = UUID().uuidString + ".mp3"
        let file = LessonFiles.url(path)
        try FileManager.default.createDirectory(at: LessonFiles.directory, withIntermediateDirectories: true)
        try Data("original".utf8).write(to: file, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: file) }
        let hash = try LessonFiles.fingerprint(file)
        let data = Data(#"{"mediaSHA256":"\#(hash)","captions":[{"text":"go","startMs":0,"endMs":1000}]}"#.utf8)
        lesson.mediaPath = path
        lesson.mediaFingerprint = hash
        lesson.duration = 2
        lesson.position = 1.5
        lesson.transcriptData = data
        lesson.lastCloudTaskID = "one"
        let rows = try SavedTranscript.decode(data, fingerprint: hash, duration: 2)
        let transcript = try XCTUnwrap(VocabularyTranscript(lessonID: lesson.id, displayVersion: 1,
                                                           mediaFingerprint: hash, taskID: "one", captions: rows))
        let selected = try XCTUnwrap(CaptionText(rows).selection(NSRange(location: 0, length: 2),
                                                                 lessonID: lesson.id, version: 1))
        let draft = try XCTUnwrap(VocabularyDraft(kind: .word, lessonID: lesson.id, lessonTitle: lesson.title,
                                                  selection: selected, transcript: transcript))
        let snapshot = try VocabularySnapshot(VocabularyEntry(draft: draft, key: draft.source.key(for: "go")))
        XCTAssertNil(VocabularyLookup(snapshot: snapshot, lesson: Lesson(title: "原名")))
        lesson.title = "改名"
        let initial = try XCTUnwrap(VocabularyLookup(snapshot: snapshot, lesson: lesson)).resolve()
        XCTAssertTrue(initial.canOpen)
        XCTAssertEqual(initial.clip?.url, file)
        lesson.lastCloudTaskID = "two"
        let updated = try XCTUnwrap(VocabularyLookup(snapshot: snapshot, lesson: lesson)).resolve()
        XCTAssertFalse(updated.canOpen)
        XCTAssertNotNil(updated.clip)
        try Data("replaced".utf8).write(to: file)
        lesson.lastCloudTaskID = "one"
        let replaced = try XCTUnwrap(VocabularyLookup(snapshot: snapshot, lesson: lesson)).resolve()
        XCTAssertFalse(replaced.canOpen)
        XCTAssertNil(replaced.clip)
        XCTAssertEqual(lesson.position, 1.5)
    }

    @MainActor
    func testEditingCrossPagePreviewDropsPosition() throws {
        let lesson = UUID()
        let spans = [VocabularySpan(index: 1, range: NSRange(location: 44, length: 2)),
                     VocabularySpan(index: 2, range: NSRange(location: 0, length: 2))]
        let selection = try XCTUnwrap(QuerySelection.crossPagePDF("go\non", lessonID: lesson,
                                                                  fingerprint: "pdf", spans: spans))
        let query = LessonQuery(crossPageSelection: selection)
        let unchanged = try XCTUnwrap(query.preview("go\non"))
        let adjusted = try XCTUnwrap(query.preview("go on"))
        XCTAssertEqual(adjusted.source, .manual)
        XCTAssertTrue(adjusted.spans.isEmpty)
        let pdf = try XCTUnwrap(VocabularyDraft(kind: .phrase, lessonID: lesson, lessonTitle: "标题",
                                                selection: unchanged))
        let entry = try VocabularyEntry(draft: pdf, key: pdf.source.key(for: unchanged.text))
        XCTAssertEqual(VocabularySnapshot(entry).position, "PDF 第 2、3 页")
    }
}
#endif
