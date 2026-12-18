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

// Explicit sense mappings, never CMUdict row order. IPA strings are checked against the bundled database.
struct ReadingGuide: Equatable, Sendable {
    let kind: String
    let label: String
    let ipa: String
    var title: String { "/\(ipa)/ · \(label)" }

    init(_ kind: String, _ label: String, _ ipa: String) {
        self.kind = kind
        self.label = label
        self.ipa = ipa
    }

    static let entries: [String: [ReadingGuide]] = [
        "record": [.init("noun","名词 · 记录","ˈɹɛkɚd"), .init("verb","动词 · 录制","ɹɪˈkɔɹd")],
        "read": [.init("present","现在时 · 阅读","ˈɹid"), .init("past","过去式或过去分词 · 阅读","ˈɹɛd")],
        "lead": [.init("verb","动词 · 带领","ˈlid"), .init("metal","名词 · 铅","ˈlɛd")],
        "live": [.init("verb","动词 · 居住","ˈlɪv"), .init("adj","现场的 · 直播","ˈlaɪv")],
        "wind": [.init("air","名词 · 风","ˈwɪnd"), .init("turn","动词 · 缠绕","ˈwaɪnd")],
        "close": [.init("adj","形容词 · 靠近的","ˈkloʊs"), .init("verb","动词 · 关闭","ˈkloʊz")],
        "object": [.init("noun","名词 · 物体","ˈɑbdʒɛkt"), .init("verb","动词 · 反对","əbˈdʒɛkt")],
        "produce": [.init("verb","动词 · 生产","pɹəˈdus"), .init("noun","名词 · 农产品","ˈpɹoʊdus")],
        "sow": [.init("noun","名词 · 母猪","ˈsaʊ"), .init("verb","动词 · 播种","ˈsoʊ")],
        "increase": [.init("noun","名词 · 增幅","ˈɪnˌkɹis"), .init("verb","动词 · 增加","ˌɪnˈkɹis")],
        "conflict": [.init("noun","名词 · 冲突","ˈkɑnflɪkt"), .init("verb","动词 · 抵触","kənˈflɪkt")],
        "estimate": [.init("noun","名词 · 估计值","ˈɛstəmət"), .init("verb","动词 · 估算","ˈɛstəˌmeɪt")],
        "attribute": [.init("noun","名词 · 属性","ˈætɹəˌbjut"), .init("verb","动词 · 归因于","əˈtɹɪˌbjut")],
        "incense": [.init("noun","名词 · 香","ˈɪnˌsɛns"), .init("verb","动词 · 激怒","ˌɪnˈsɛns")],
        "affiliate": [.init("noun","名词 · 附属机构","əˈfɪliət"), .init("verb","动词 · 使隶属","əˈfɪliˌeɪt")],
        "approximate": [.init("adj","形容词 · 大致的","əˈpɹɑksəmət"), .init("verb","动词 · 接近","əˈpɹɑksəˌmeɪt")],
        "articulate": [.init("adj","形容词 · 善表达的","ɑɹˈtɪkjələt"), .init("verb","动词 · 清楚表达","ɑɹˈtɪkjəˌleɪt")],
        "suspect": [.init("noun-adj","嫌疑人或可疑的","ˈsʌˌspɛkt"), .init("verb","动词 · 怀疑","səˈspɛkt")],
        "frequent": [.init("adj","形容词 · 频繁的","ˈfɹikwənt"), .init("verb","动词 · 常去","ˈfɹiˌkwɛnt")],
        "imprint": [.init("noun","名词 · 印记","ˈɪmpɹɪnt"), .init("verb","动词 · 印上","ˌɪmˈpɹɪnt")]
    ]

    static func recommendation(word: String, before: String, after: String) -> ReadingGuide? {
        guard let options = entries[word] else { return nil }
        // Keep punctuation on the left so cues cannot leak in from the previous sentence.
        let previous = before.lowercased().split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        let right = after.lowercased().prefix { !".!?,;:".contains($0) }
        let next = right.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        let modal = ["will","would","can","could","must","should","shall","might","may"].contains(previous)
        let verb = modal || previous == "to"
        let article = ["a","an","the","this","that","my","your","our","his","her","their"].contains(previous)
        let kind: String?
        switch word {
        case "read":
            if ["have","has","had","already"].contains(previous) || right.split(whereSeparator: \.isWhitespace).prefix(4).contains("yesterday") {
                kind = "past"
            } else if verb || ["often","usually"].contains(previous) { kind = "present" }
            else { kind = nil }
        case "live":
            if ["concert","broadcast","stream","music","show","performance"].contains(next) { kind = "adj" }
            else if verb || (["i","we","you","they"].contains(previous) && ["in","at","near","with"].contains(next)) { kind = "verb" }
            else { kind = nil }
        case "lead":
            if ["poisoning","paint","exposure","pipes"].contains(next) || previous == "molten" { kind = "metal" }
            else if verb && ["us","them","the","a","our","to"].contains(next) { kind = "verb" }
            else { kind = nil }
        case "wind":
            if ["strong","cold","the","a","gusty"].contains(previous) { kind = "air" }
            else if verb && ["up","down","the","it","around"].contains(next) { kind = "turn" }
            else { kind = nil }
        case "close":
            if ["very","too","quite","so"].contains(previous) || next == "to" { kind = "adj" }
            else if (verb || previous == "please") && ["the","it","your","this"].contains(next) { kind = "verb" }
            else { kind = nil }
        default:
            if verb && !(previous == "to" && next.isEmpty) { kind = "verb" }
            else if word == "produce" && previous == "fresh" { kind = "noun" }
            else if article { kind = options.first(where: { $0.kind != "verb" })?.kind }
            else { kind = nil }
        }
        return options.first { $0.kind == kind }
    }
}
