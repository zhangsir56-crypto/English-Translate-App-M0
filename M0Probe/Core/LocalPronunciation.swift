import Foundation
import SQLite3

struct LocalPronunciation: Sendable {
    let readings: [String]
    let license: String

    enum PackError: Error { case unavailable }

    static func lookup(_ original: String) throws -> LocalPronunciation {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "CMUdict", withExtension: "sqlite") else {
            throw PackError.unavailable
        }
        return try lookup(original, in: url)
    }

    static func lookup(_ original: String, in url: URL) throws -> LocalPronunciation {
        let word = original.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‑", with: "-")
            .replacingOccurrences(of: "‐", with: "-")
            .lowercased()
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw PackError.unavailable
        }
        // A missing headword returns NULL alongside the license. Never synthesize a phrase.
        let sql = "SELECT license, (SELECT ipa FROM pronunciation WHERE word=?) FROM attribution"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK,
              sqlite3_bind_text(stmt, 1, word.utf8.contains(0) ? "" : word, -1,
                                unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_ROW, let notice = sqlite3_column_text(stmt, 0)
        else { throw PackError.unavailable }
        let license = String(cString: notice)
        guard let bytes = sqlite3_column_text(stmt, 1) else {
            return LocalPronunciation(readings: [], license: license)
        }
        let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 1)))
        guard let ipa = try? JSONDecoder().decode([String].self, from: data),
              !ipa.isEmpty, ipa.allSatisfy({ !$0.isEmpty }) else { throw PackError.unavailable }
        return LocalPronunciation(readings: ipa, license: license)
    }
}
