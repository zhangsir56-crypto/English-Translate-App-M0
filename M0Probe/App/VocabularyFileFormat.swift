import Foundation
import UniformTypeIdentifiers

enum VocabularyFileFormat: String, CaseIterable, Sendable {
    case csv = "CSV", markdown = "Markdown", xlsx = "Excel", pdf = "PDF"

    var suffix: String {
        switch self {
        case .csv: return "csv"
        case .markdown: return "md"
        case .xlsx: return "xlsx"
        case .pdf: return "pdf"
        }
    }

    var contentType: UTType {
        switch self {
        case .csv: return .commaSeparatedText
        case .markdown: return UTType(filenameExtension: suffix)
            ?? UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
        case .xlsx: return UTType(filenameExtension: suffix)
            ?? UTType(importedAs: "org.openxmlformats.spreadsheetml.sheet", conformingTo: .data)
        case .pdf: return .pdf
        }
    }

    func data(for export: VocabularyExport) throws -> Data {
        switch self {
        case .csv: return try export.data(for: .csv)
        case .markdown: return try export.data(for: .markdown)
        case .xlsx: return try VocabularyWorkbook.data([VocabularyExport.headers] + export.rows.map(\.fields))
        case .pdf: return try VocabularyPDF.data(export)
        }
    }
}

final class VocabularyShareFile: Identifiable, Sendable {
    let url: URL

    init(data: Data, format: VocabularyFileFormat) throws {
        let name = "生词本-\(UUID().uuidString).\(format.suffix)"
        url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .withoutOverwriting)
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}
