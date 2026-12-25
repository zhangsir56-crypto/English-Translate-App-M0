#if !SWIFT_PACKAGE
import XCTest
import PDFKit
@testable import M0Probe

final class XLSXProbeTests: XCTestCase {
    func testWritesThousandRowsAsText() throws {
        let headers = VocabularyExport.headers
        let formulas = ["=1+1", "+SUM(A1:A1)", "-1+2", "@SUM(A1:A1)"]
        let rows = (0..<1000).map { index in
            ["句子", formulas[index % formulas.count], "中文 😀，\"引用\"\n第二行", "n.", "/ˈlɜːrnɪŋ/",
             "M0测试课程\(index)", String(repeating: "Long example sentence for wrapping. ", count: 10),
             "0.5", "1.5", "1", "  空格、逗号,双引号\"\n多行备注  ", "2026-11-05T00:00:00+08:00", "自造验证数据，无词典来源"]
        }
        let values = [headers] + rows
        let started = Date()
        let bytes = try VocabularyWorkbook.data(values)
        XCTAssertEqual(Array(bytes.prefix(2)), [0x50, 0x4b])
        let expected = try JSONSerialization.data(withJSONObject: values)
        for (name, data, type) in [("m0-probe-workbook", bytes, "org.openxmlformats.spreadsheetml.sheet"),
                                   ("m0-probe-expected", expected, "public.json")] {
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: type)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        print("M0_XLSX rows=1000 columns=13 bytes=\(bytes.count) seconds=\(Date().timeIntervalSince(started))")
    }

    func testInvalidDestinationDoesNotReportSuccess() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let output = missing.appendingPathComponent("failure.xlsx")
        XCTAssertThrowsError(try VocabularyWorkbook.write([VocabularyExport.headers], to: output))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        print("M0_XLSX invalid_destination rejected")
    }

    private func sample(context: String) throws -> VocabularyExport {
        let row = VocabularyExport.Row(kind: "句子", original: "BEGINMARK", translation: "中文 😀",
                                       partOfSpeech: "n.", ipa: "/ˈlɜːrnɪŋ/", title: "Lesson",
                                       context: context, start: "0", end: "1", pages: "2",
                                       note: "=1+1", created: "2026-12-25T10:00:00+08:00", attribution: "ENDMARK")
        return try VocabularyExport(rows: [row])
    }

    func testPDFCanReopenAcrossPages() throws {
        let export = try sample(context: String(repeating: "多行中文 😀\nLong sentence for wrapping. ", count: 300))
        let document = try XCTUnwrap(PDFDocument(data: VocabularyFileFormat.pdf.data(for: export)))
        XCTAssertGreaterThan(document.pageCount, 1)
        let content = try XCTUnwrap(document.string)
        XCTAssertTrue(content.contains("BEGINMARK"))
        XCTAssertTrue(content.contains("ENDMARK"))
        XCTAssertEqual(content.components(separatedBy: "Long").count - 1, 300)
    }

    func testShareFilesAreIndependentAndRemovedAfterRelease() throws {
        let export = try sample(context: "first\nsecond")
        for format in VocabularyFileFormat.allCases {
            let data = try format.data(for: export)
            XCTAssertFalse(data.isEmpty)
            var first: VocabularyShareFile? = try VocabularyShareFile(data: data, format: format)
            let url = try XCTUnwrap(first?.url)
            XCTAssertEqual(url.pathExtension, format.suffix)
            let retry = try VocabularyShareFile(data: data, format: format)
            XCTAssertNotEqual(url, retry.url)
            XCTAssertThrowsError(try VocabularyWorkbook.write([VocabularyExport.headers], to: url))
            XCTAssertEqual(try Data(contentsOf: url), data)
            first = nil
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            XCTAssertEqual(try Data(contentsOf: retry.url), data)
        }
    }

    func testWorkbookRejectsTruncation() {
        for value in [String(repeating: "长", count: 32_768), "a\0b"] {
            XCTAssertThrowsError(try VocabularyWorkbook.data([[value]]))
        }
    }
}
#endif
