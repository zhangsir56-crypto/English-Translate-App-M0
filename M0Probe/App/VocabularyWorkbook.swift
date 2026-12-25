import Foundation
import libxlsxwriter

enum VocabularyWorkbook {
    private enum WorkbookError: LocalizedError {
        case invalidCell, failed

        var errorDescription: String? {
            switch self {
            case .invalidCell: return "Excel 单元格超过 32767 个字符或含空字符，请改用其他格式。"
            case .failed: return "Excel 生成失败，请检查可用空间后重试。"
            }
        }
    }

    static func data(_ values: [[String]]) throws -> Data {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: folder) }
        let output = folder.appendingPathComponent("Vocabulary.xlsx")
        try write(values, to: output)
        return try Data(contentsOf: output)
    }

    static func write(_ values: [[String]], to output: URL) throws {
        guard !FileManager.default.fileExists(atPath: output.path) else { throw CocoaError(.fileWriteFileExists) }
        try output.deletingLastPathComponent().path.withCString { temporaryPath in
            var options = lxw_workbook_options()
            options.tmpdir = temporaryPath
            let workbook = try require(workbook_new_opt(output.path, &options))
            var closed = false
            defer { if !closed { _ = workbook_close(workbook) } }
            let worksheet = try require(workbook_add_worksheet(workbook, "Vocabulary"))
            let format = try require(workbook_add_format(workbook))
            format_set_text_wrap(format)
            try check(worksheet_set_column(worksheet, 0, 12, 22, format))
            worksheet_freeze_panes(worksheet, 1, 0)
            for (row, cells) in values.enumerated() {
                for (column, text) in cells.enumerated() {
                    guard text.utf16.count <= 32_767, !text.utf8.contains(0) else {
                        throw WorkbookError.invalidCell
                    }
                    try check(worksheet_write_string(worksheet, lxw_row_t(row), lxw_col_t(column), text, format))
                }
            }
            let result = workbook_close(workbook)
            closed = true
            try check(result)
        }
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw WorkbookError.failed }
        return value
    }

    private static func check(_ result: lxw_error) throws {
        guard result == LXW_NO_ERROR else { throw WorkbookError.failed }
    }
}
