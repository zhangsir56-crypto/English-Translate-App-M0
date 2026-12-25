import Foundation

// The 13 fields are the entire file boundary. Never serialize a model or its source blob.
struct VocabularyExport: Sendable {
    struct Row: Sendable {
        let kind: String
        let original: String
        let translation: String
        let partOfSpeech: String
        let ipa: String
        let title: String
        let context: String
        let start: String
        let end: String
        let pages: String
        let note: String
        let created: String
        let attribution: String

        var fields: [String] {
            [kind, original, translation, partOfSpeech, ipa, title, context, start, end,
             pages, note, created, attribution]
        }
    }

    enum Format: String, CaseIterable, Sendable {
        case csv = "CSV"
        case markdown = "Markdown"
    }

    enum Failure: LocalizedError {
        case empty, incomplete, sensitive, unconfirmed, restricted(String)

        var errorDescription: String? {
            switch self {
            case .empty: return "所选范围没有收藏，请切换课程或先添加收藏。"
            case .incomplete: return "收藏的来源信息不完整，未生成文件。请核对原记录。"
            case .sensitive: return "检测到内部路径、密钥或临时链接，请核对收藏内容后重试。"
            case .unconfirmed: return "请先逐课确认材料的导出权限。"
            case .restricted(let name): return "\(name) 的文件导出许可尚未确认，整批未导出。"
            }
        }
    }

    static let headers = ["类型", "原文", "中文", "词性", "美式音标", "课程标题", "上下文",
                          "开始秒", "结束秒", "PDF页码", "备注", "收藏时间（含时区）", "内容提供商/必要归属"]
    let rows: [Row]

    init(rows: [Row]) throws {
        guard !rows.isEmpty else { throw Failure.empty }
        try Self.checkSensitive(rows.flatMap(\.fields))
        self.rows = rows
    }

    static func checkSensitive(_ values: [String]) throws {
        // Defense in depth for pasted text. Application metadata is excluded by construction.
        let privateText = try NSRegularExpression(
            pattern: #"(?i)file://|/(?:private/)?var/(?:mobile|containers|folders)/|/Users/[^/\s]+/Library/|(?:[?&](?:sig|signature|x-amz-signature|x-goog-signature|access_token|api[-_]?key)=)|(?:\b(?:api[-_]?key|ocp-apim-subscription-key|authorization|access_token)\s*[:=]\s*\S)|(?:\bbearer\s+[a-z0-9._~+/=-]{8,})|\x00"#
        )
        for value in values where !value.isEmpty {
            if privateText.firstMatch(in: value, range: NSRange(location: 0, length: value.utf16.count)) != nil {
                throw Failure.sensitive
            }
        }
    }

    static func seconds(_ ms: Int) -> String {
        String(format: "%lld.%03lld", ms / 1000, ms % 1000)
    }

    @available(macOS 10.15, *)
    func data(for format: Format) throws -> Data {
        var output = Data()
        switch format {
        case .csv:
            output.append(contentsOf: [0xef, 0xbb, 0xbf])
            func append(_ fields: [String]) {
                let line = fields.map(Self.csvField).joined(separator: ",") + "\r\n"
                output.append(contentsOf: line.utf8)
            }
            append(Self.headers)
            for row in rows {
                try Task.checkCancellation()
                append(row.fields)
            }
        case .markdown:
            output.append(contentsOf: "# 生词本\n\n".utf8)
            for (index, row) in rows.enumerated() {
                try Task.checkCancellation()
                output.append(contentsOf: "## 收藏 \(index + 1)\n\n".utf8)
                for (name, value) in zip(Self.headers, row.fields) {
                    output.append(contentsOf: "**\(name)**\n\n".utf8)
                    guard !value.isEmpty else { continue }
                    // Literal, indented Markdown blocks cannot be closed by pasted code fences or HTML.
                    let lines = value.replacingOccurrences(of: "\r\n", with: "\n")
                        .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
                    for line in lines { output.append(contentsOf: "    \(line)\n".utf8) }
                    output.append(10)
                }
            }
        }
        return output
    }

    private static func csvField(_ text: String) -> String {
        let first = text.unicodeScalars.first {
            !$0.properties.isWhitespace && $0.properties.generalCategory != .control &&
                $0.properties.generalCategory != .format
        }
        let controlPrefix = text.utf8.first.map { $0 == 9 || $0 == 10 || $0 == 13 } ?? false
        let unsafe = controlPrefix || (first.map { "=+-@＝＋－＠".unicodeScalars.contains($0) } ?? false)
        let escaped = text.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"" + (unsafe ? "'" : "") + escaped + "\""
    }
}
