import Foundation
import SQLite3

struct DictionaryReply: Decodable, Sendable {
    struct Sense: Decodable, Sendable {
        let meaning: String
        let pos: String?
        let target: String?
    }

    struct Example: Decodable, Sendable {
        let source: String
        let target: String
    }

    let provider: String
    let source: String?
    let senses: [Sense]?
    let examples: [Example]?

    func valid(forExamples examplesRequested: Bool) -> Bool {
        guard provider == "azure" else { return false }
        if examplesRequested {
            guard let examples, senses == nil else { return false }
            return examples.allSatisfy { !$0.source.isEmpty && !$0.target.isEmpty }
        }
        guard let senses, examples == nil, source?.isEmpty == false else { return false }
        return senses.allSatisfy { !$0.meaning.isEmpty }
    }
}

struct WiktionaryEntry: Sendable {
    enum Match: Equatable, Sendable {
        case exact
        case article
        case inflection(String)
        case possessive
        case separatedVerb

        var explanation: String? {
            switch self {
            case .exact: return nil
            case .article: return "省略开头的冠词后匹配。冠词仍属于原文。"
            case .inflection(let kind): return "可能是该词的\(kind)。该拼写也可能是独立词，请结合原句确认。"
            case .possessive: return "按习语结构匹配。someone’s 对应选文中的物主代词。"
            case .separatedVerb: return "相关短语动词。词条不包含中间的宾语，完整含义请看选区翻译。"
            }
        }
    }

    let headword: String
    let senses: [String]
    let usIPA: String?
    let revision: Int?
    let match: Match
    private let noun: Bool

    var url: URL? {
        if let revision {
            return URL(string: "https://en.wiktionary.org/w/index.php?oldid=\(revision)")
        }
        let title = headword.replacingOccurrences(of: " ", with: "_")
        return URL(string: "https://zh.wiktionary.org/wiki/")?.appendingPathComponent(title)
    }

    enum PackError: Error { case unavailable }

    // One read-only connection per explicit lookup, no full dictionary decode.
    static func lookup(_ text: String) throws -> WiktionaryEntry? {
        guard text.utf16.count <= 256 else { return nil }
        let raw = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: "’", with: "'")
        guard !raw.isEmpty, !raw.utf8.contains(0) else { return nil }
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let file = bundle.url(forResource: "English", withExtension: "sqlite") else {
            throw PackError.unavailable
        }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw PackError.unavailable
        }
        func find(_ key: String, _ match: Match = .exact, form: Bool = false) throws -> WiktionaryEntry? {
            let sql = form
                ? "SELECT e.word,senses,ipa,noun,revision,kind FROM form f JOIN entry e ON e.word=f.lemma WHERE f.word=?"
                : "SELECT word,senses,ipa,noun,revision,NULL FROM entry WHERE word=?"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK,
                  sqlite3_bind_text(stmt, 1, key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK
            else { throw PackError.unavailable }
            let status = sqlite3_step(stmt)
            if status == SQLITE_DONE { return nil }
            func string(_ i: Int32) -> String? {
                guard let pointer = sqlite3_column_text(stmt, i) else { return nil }
                return String(cString: pointer)
            }
            guard status == SQLITE_ROW, let word = string(0), let json = string(1),
                  let senses = try? JSONDecoder().decode([String].self, from: Data(json.utf8)), !senses.isEmpty
            else { throw PackError.unavailable }
            let revision = Int(sqlite3_column_int64(stmt, 4))
            return WiktionaryEntry(headword: word, senses: senses, usIPA: string(2),
                                   revision: revision > 0 ? revision : nil,
                                   match: string(5).map { Match.inflection($0) } ?? match,
                                   noun: sqlite3_column_int(stmt, 3) == 1)
        }

        if let exact = try find(raw) { return exact }
        let key = raw.lowercased()
        // Avoid interpreting an unknown abbreviation such as US as a pronoun.
        if raw.count <= 3 && !raw.contains(" ") && raw == raw.uppercased() { return nil }
        if key != raw, let exact = try find(key) { return exact }
        if let form = try find(key, form: true) { return form }

        let words = key.components(separatedBy: " ")
        if (2...5).contains(words.count), ["a", "an", "the"].contains(words[0]),
           !["few", "little", "lot", "bit", "most", "least", "only", "other", "same"].contains(words[1]),
           !words.dropFirst().contains(where: { ["no", "not", "never", "without"].contains($0) }) {
            let rest = words.dropFirst().joined(separator: " ")
            if let candidate = try find(rest, .article), candidate.noun { return candidate }
        }
        let possessives = ["my", "your", "his", "her", "its", "our", "their"]
        if words.count == 4, words[0] == "weight", words[1] == "off",
           possessives.contains(words[2]), words[3] == "shoulders" {
            return try find("weight off someone's shoulders", .possessive)
        }
        // Only suggest a related verb for common expense/price objects. Never strip arbitrary words.
        if (3...4).contains(words.count), words.first == "keep", words.last == "down",
           words.count == 3 || possessives.contains(words[1]) || words[1] == "the",
           ["cost", "costs", "prices", "expenses", "spending", "fees"].contains(words[words.count - 2]) {
            return try find("keep down", .separatedVerb)
        }
        return nil
    }
}
