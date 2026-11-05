#if !SWIFT_PACKAGE
import XCTest
import libxlsxwriter

final class XLSXProbeTests: XCTestCase {
    func testWritesThousandRowsAsText() throws {
        let manager = FileManager.default
        let directory = try manager.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("M0XLSXProbe", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let output = directory.appendingPathComponent("probe.xlsx")
        let headers = ["类型", "原文", "中文", "词性", "美式音标", "课程标题", "上下文", "开始秒", "结束秒", "PDF页码", "备注", "收藏时间（含时区）", "内容提供商/必要归属"]
        let formulas = ["=1+1", "+SUM(A1:A1)", "-1+2", "@SUM(A1:A1)"]
        let rows = (0..<1000).map { index in
            ["句子", formulas[index % formulas.count], "中文 😀，\"引用\"\n第二行", "n.", "/ˈlɜːrnɪŋ/",
             "M0测试课程\(index)", String(repeating: "Long example sentence for wrapping. ", count: 10),
             "0.5", "1.5", "1", "  空格、逗号,双引号\"\n多行备注  ", "2026-11-05T00:00:00+08:00", "自造验证数据，无词典来源"]
        }
        let values = [headers] + rows
        let started = Date()
        try manager.temporaryDirectory.path.withCString { temporaryPath in
            var options = lxw_workbook_options()
            options.tmpdir = temporaryPath
            let workbook = try XCTUnwrap(workbook_new_opt(output.path, &options))
            var closed = false
            defer { if !closed { _ = workbook_close(workbook) } }
            let worksheet = try XCTUnwrap(workbook_add_worksheet(workbook, "Vocabulary"))
            let format = try XCTUnwrap(workbook_add_format(workbook))
            format_set_text_wrap(format)
            try check(worksheet_set_column(worksheet, 0, 12, 22, format))
            for (row, cells) in values.enumerated() {
                for (column, text) in cells.enumerated() {
                    try check(worksheet_write_string(worksheet, lxw_row_t(row), lxw_col_t(column), text, format))
                }
            }
            let result = workbook_close(workbook)
            closed = true
            try check(result)
        }
        let bytes = try Data(contentsOf: output)
        XCTAssertEqual(Array(bytes.prefix(2)), [0x50, 0x4b])
        let expected = try JSONSerialization.data(withJSONObject: values)
        try expected.write(to: directory.appendingPathComponent("expected.json"), options: .atomic)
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
        let workbook = try XCTUnwrap(workbook_new(output.path))
        let worksheet = try XCTUnwrap(workbook_add_worksheet(workbook, nil))
        try check(worksheet_write_string(worksheet, 0, 0, "must fail to save", nil))
        let result = workbook_close(workbook)
        XCTAssertEqual(result, LXW_ERROR_CREATING_XLSX_FILE)
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        print("M0_XLSX invalid_destination rejected")
    }

    private func check(_ result: lxw_error) throws {
        guard result == LXW_NO_ERROR else {
            throw NSError(domain: "M0XLSXProbe", code: Int(result.rawValue),
                          userInfo: [NSLocalizedDescriptionKey: String(cString: lxw_strerror(result))])
        }
    }
}
#endif
