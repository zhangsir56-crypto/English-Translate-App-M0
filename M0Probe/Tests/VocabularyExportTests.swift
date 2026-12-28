import Foundation
import XCTest
#if SWIFT_PACKAGE
@testable import M0ProbeCore
#else
import SwiftData
@testable import M0Probe
#endif

@available(macOS 10.15, *)
final class VocabularyExportTests: XCTestCase {
    private func row(_ text: String, note: String = "") -> VocabularyExport.Row {
        VocabularyExport.Row(kind: "单词", original: text, translation: "中文", partOfSpeech: "",
                             ipa: "/ɡoʊ/", title: "课程", context: "", start: "", end: "", pages: "",
                             note: note, created: "2026-12-25T08:00:00+08:00", attribution: "用户填写")
    }

    func testCSVHasBOMThirteenOrderedFieldsAndEscapesMultilineText() throws {
        let data = try VocabularyExport(rows: [row("go, \"go\"🙂", note: "甲\r\n乙")]).data(for: .csv)
        XCTAssertEqual(Array(data.prefix(3)), [239, 187, 191])
        let csv = String(decoding: data.dropFirst(3), as: UTF8.self)
        let header = "\"类型\",\"原文\",\"中文\",\"词性\",\"美式音标\",\"课程标题\",\"上下文\",\"开始秒\",\"结束秒\",\"PDF页码\",\"备注\",\"收藏时间（含时区）\",\"内容提供商/必要归属\"\r\n"
        let line = "\"单词\",\"go, \"\"go\"\"🙂\",\"中文\",\"\",\"/ɡoʊ/\",\"课程\",\"\",\"\",\"\",\"\",\"甲\r\n乙\",\"2026-12-25T08:00:00+08:00\",\"用户填写\"\r\n"
        XCTAssertEqual(csv, header + line)
    }

    func testCSVProtectsAllFormulaPrefixesWithoutMutatingTheSource() throws {
        for input in ["=1+1", " +1", "-2", "\tword", "\t@word", "\r\n=2", "\u{feff}＋3", "\u{200b}＝4", "－5", "＠x"] {
            let batch = try VocabularyExport(rows: [row(input, note: input)])
            let csv = String(decoding: try batch.data(for: .csv), as: UTF8.self)
            XCTAssertEqual(csv.components(separatedBy: "\"'\(input)\"").count, 3)
            XCTAssertEqual(batch.rows.first?.original, input)
            let markdown = String(decoding: try batch.data(for: .markdown), as: UTF8.self)
            XCTAssertFalse(markdown.contains("    '" + input))
        }
    }

    func testMarkdownKeepsUntrustedMarkupLiteralAndDoesNotTruncate() throws {
        let long = String(repeating: "中🙂ɪ", count: 12000)
        let special = "# heading\r\n<script>\n" + String(repeating: "\u{60}", count: 3) + "\r![a](b) | *x*"
        let batch = try VocabularyExport(rows: [row(special, note: long)])
        let md = String(decoding: try batch.data(for: .markdown), as: UTF8.self)
        XCTAssertTrue(md.contains("    # heading\n    <script>\n    \u{60}\u{60}\u{60}\n    ![a](b) | *x*"))
        XCTAssertTrue(md.contains(long))
        for label in VocabularyExport.headers { XCTAssertTrue(md.contains("**\(label)**")) }
    }

    func testEmptyBatchAndSensitiveValuesBlockEntireFile() throws {
        XCTAssertThrowsError(try VocabularyExport(rows: []))
        for unsafe in ["file:///example", "/private/var/mobile/example", "https://example.invalid/?sig=test",
                       "api_key=sample", "Authorization: example", "nul\u{0}"] {
            XCTAssertThrowsError(try VocabularyExport(rows: [row("safe"), row("word", note: unsafe)]))
        }
    }

    func testThousandRowsPreserveCountAndOrder() throws {
        let batch = try VocabularyExport(rows: (1...1000).map { row("item-\($0)") })
        let csv = String(decoding: try batch.data(for: .csv), as: UTF8.self)
        let records = csv.components(separatedBy: "\r\n")
        XCTAssertEqual(records.count, 1002)
        XCTAssertTrue(records[1].contains("\"item-1\""))
        XCTAssertTrue(records[1000].contains("\"item-1000\""))
        let md = String(decoding: try batch.data(for: .markdown), as: UTF8.self)
        XCTAssertEqual(md.components(separatedBy: "## 收藏 ").count, 1001)
    }

    #if !SWIFT_PACKAGE
    private func draft(_ lesson: UUID, _ word: String) throws -> VocabularyDraft {
        let selection = try XCTUnwrap(QuerySelection.manual(word))
        return try XCTUnwrap(VocabularyDraft(kind: .word, lessonID: lesson, lessonTitle: "同名", selection: selection))
    }

    @MainActor
    func testCourseScopeAndFrozenSnapshotIgnoreLaterWrites() async throws {
        let container = try ModelContainer(for: Lesson.self, VocabularyEntry.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = VocabularyStore(container: container)
        let a = UUID(), b = UUID()
        let reader = VocabularyReader(container: container)
        do {
            _ = try await reader.exportSnapshots(course: nil)
            XCTFail("Expected empty export to fail")
        } catch VocabularyExport.Failure.empty {}
        guard case let .inserted(id) = try store.save(draft(a, "one")) else { return XCTFail("insert") }
        let context = ModelContext(container)
        let first = try XCTUnwrap(context.fetch(FetchDescriptor<VocabularyEntry>()).first)
        first.createdAt = Date(timeIntervalSince1970: 0)
        try context.save()
        _ = try store.save(draft(b, "two"))
        let all = try await reader.exportSnapshots(course: nil)
        XCTAssertEqual(all.map(\.item.original), ["two", "one"])
        let batch = VocabularyExportBatch(entries: try await reader.exportSnapshots(course: a), scope: "同名",
                                          timeZone: try XCTUnwrap(TimeZone(secondsFromGMT: 28800)))
        try store.edit(id: id, translation: "修改", note: "later")
        _ = try store.save(draft(a, "three"))
        try store.delete(id: id)
        let rows = try batch.export(permissions: [:]).rows
        XCTAssertEqual(rows.map(\.original), ["one"])
        XCTAssertEqual(rows.first?.translation, "")
        XCTAssertEqual(rows.first?.note, "")
        XCTAssertEqual(rows.first?.created, "1970-01-01T08:00:00+08:00")
        let latest = try await reader.exportSnapshots(course: a)
        XCTAssertEqual(latest.map(\.item.original), ["three"])
    }

    @MainActor
    func testSixtyLessonsAndThousandFavoritesAcrossExports() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let config = ModelConfiguration(url: root.appendingPathComponent("capacity.store"))
        let container = try ModelContainer(for: Lesson.self, VocabularyEntry.self, configurations: config)
        let firstCourse: UUID
        do {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let lessons = (0..<60).map { Lesson(title: "合成课程 \($0)") }
            firstCourse = lessons[0].id
            for lesson in lessons { context.insert(lesson) }
            for index in 0..<1000 {
                let lesson = lessons[index % lessons.count]
                let selection = try XCTUnwrap(QuerySelection.manual("Example \(index) end"))
                var draft = try XCTUnwrap(VocabularyDraft(kind: .sentence, lessonID: lesson.id,
                                                         lessonTitle: lesson.title, selection: selection))
                draft.translation = VocabularyField(text: "自写译文 \(index) 号", credit: .user)
                draft.note = "第一行\n第二行 😀"
                let entry = try VocabularyEntry(draft: draft, key: draft.source.key(for: selection.text))
                entry.createdAt = Date(timeIntervalSince1970: Double(index))
                context.insert(entry)
            }
            try context.save()
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<Lesson>()), 60)
        }

        let reader = VocabularyReader(container: container)
        let clock = ContinuousClock()
        let start = clock.now
        let items = try await reader.items()
        let loaded = clock.now
        XCTAssertEqual(items.count, 1000)
        XCTAssertEqual(Set(items.map(\.lessonID)).count, 60)
        XCTAssertEqual(items.first?.original, "Example 999 end")
        XCTAssertEqual(items.filter { $0.matches(course: nil, search: "EXAMPLE 999") }.count, 1)
        XCTAssertEqual(items.filter { $0.matches(course: firstCourse, search: "译文 960 号") }.count, 1)
        let searched = clock.now
        let selected = try await reader.exportSnapshots(course: firstCourse)
        XCTAssertEqual(selected.count, 17)
        XCTAssertTrue(selected.allSatisfy { $0.item.lessonID == firstCourse })
        let all = try await reader.exportSnapshots(course: nil)
        XCTAssertEqual(all.map(\.id), items.map(\.id))
        let batch = VocabularyExportBatch(entries: all, scope: "全部课程", timeZone: .current)
        let export = try batch.export(permissions: [:])
        XCTAssertEqual(export.rows.count, 1000)
        XCTAssertEqual(export.rows.last?.original, "Example 0 end")
        print("M47 list=\(start.duration(to: loaded)) search=\(loaded.duration(to: searched)) snapshotsAndRows=\(searched.duration(to: clock.now))")
        for format in VocabularyFileFormat.allCases {
            let generated = clock.now
            let bytes = try await Task.detached { try format.data(for: export) }.value
            XCTAssertFalse(bytes.isEmpty)
            print("M47 format=\(format.suffix) bytes=\(bytes.count) elapsed=\(generated.duration(to: clock.now))")
        }
        let preview = try batch.imaPreview(permissions: [:])
        XCTAssertTrue(preview.omitted.isEmpty)
        XCTAssertTrue(preview.body.contains("第 1000 条"))
        XCTAssertTrue(preview.body.contains("自写译文 999 号"))
    }

    @MainActor
    func testPDFRequiresExactCoursePermissionAndNoFabricatedTimes() throws {
        let id = UUID()
        let spans = [1, 1, 3].map { VocabularySpan(index: $0, range: NSRange(location: 0, length: 1)) }
        let selection = try XCTUnwrap(QuerySelection.crossPagePDF("a b c", lessonID: id,
                                                                  fingerprint: "internal-fingerprint", spans: spans))
        let draft = try XCTUnwrap(VocabularyDraft(kind: .phrase, lessonID: id, lessonTitle: "旧课", selection: selection))
        let entry = try VocabularyEntry(draft: draft, key: draft.source.key(for: selection.text))
        let batch = VocabularyExportBatch(entries: [VocabularySnapshot(entry)], scope: "全部", timeZone: .current)
        XCTAssertThrowsError(try batch.export(permissions: [UUID(): "other"]))
        let result = try batch.export(permissions: [id: "作者甲"])
        let value = try XCTUnwrap(result.rows.first)
        XCTAssertEqual(value.pages, "2、4")
        XCTAssertEqual(value.start, "")
        XCTAssertEqual(value.end, "")
        XCTAssertEqual(value.title, "旧课")
        XCTAssertTrue(value.attribution.contains("作者甲"))
        XCTAssertFalse(value.fields.joined().contains("internal-fingerprint"))
        XCTAssertFalse(value.fields.joined().contains(id.uuidString))
    }

    @MainActor
    func testTranscriptSecondsAndContext() throws {
        let id = UUID()
        let rows = [Caption(start: 1.025, end: 2.5, text: "We go home.", translation: nil)]
        let selection = try XCTUnwrap(CaptionText(rows).selection(NSRange(location: 3, length: 2),
                                                                  lessonID: id, version: 1))
        let version = VocabularyTranscript(lessonID: id, displayVersion: 1, mediaFingerprint: "media",
                                           taskID: nil, captions: rows)
        let draft = try XCTUnwrap(VocabularyDraft(kind: .word, lessonID: id, lessonTitle: "课",
                                                  selection: selection, transcript: version))
        let entry = try VocabularyEntry(draft: draft, key: draft.source.key(for: selection.text))
        let batch = VocabularyExportBatch(entries: [VocabularySnapshot(entry)], scope: "全部", timeZone: .current)
        let result = try batch.export(permissions: [id: ""])
        let value = try XCTUnwrap(result.rows.first)
        XCTAssertEqual(value.start, "1.025")
        XCTAssertEqual(value.end, "2.500")
        XCTAssertEqual(value.pages, "")
        XCTAssertEqual(value.context, "We 【go】 home.")
        XCTAssertThrowsError(try batch.imaPreview(permissions: [:]))
        let preview = try batch.imaPreview(permissions: [id: "作者"])
        XCTAssertTrue(preview.body.contains("关联短句　We 【go】 home."))
        XCTAssertTrue(preview.body.contains("作者"))
    }

    @MainActor
    func testEditedWiktionaryAttributionAndBundledPronunciationNotice() throws {
        var word = try draft(UUID(), "break")
        let link = "https://zh.wiktionary.org/wiki/break"
        let credit = VocabularyCredit.wiktionary(headword: "break", revision: nil, source: link,
                                                 license: "CC BY-SA 4.0", changes: "自写样本")
        word.translation = VocabularyField(text: "休息", credit: credit)
        word.usIPA = VocabularyField(text: "/bɹeɪk/", credit: .cmudict)
        let entry = try VocabularyEntry(draft: word, key: word.source.key(for: "break"))
        try entry.edit(translation: "休息片刻", note: "自写")
        let batch = VocabularyExportBatch(entries: [VocabularySnapshot(entry)], scope: "全部", timeZone: .current)
        let output = try batch.export(permissions: [:])
        let value = try XCTUnwrap(output.rows.first)
        let license = try LocalPronunciation.lookup("break").license
        for text in [link, "用户编辑", "CC BY-SA 4.0", "2026-12-13", "CMUdict", license] {
            XCTAssertTrue(value.attribution.contains(text))
        }
        let preview = try batch.imaPreview(permissions: [:])
        XCTAssertEqual(preview.omitted, ["中文 · Wiktionary"])
        XCTAssertFalse(preview.body.contains("休息片刻"))
        XCTAssertFalse(preview.body.contains("关联短句"))
        XCTAssertTrue(preview.body.contains("本地音标 · CMUdict"))
        XCTAssertTrue(preview.body.contains(license))
        entry.partOfSpeech = "missing credit"
        let missing = VocabularyExportBatch(entries: [VocabularySnapshot(entry)], scope: "全部", timeZone: .current)
        XCTAssertThrowsError(try missing.export(permissions: [:]))
    }
    #endif
}
