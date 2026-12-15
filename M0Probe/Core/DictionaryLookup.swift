import Foundation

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

struct WiktionaryEntry: Decodable, Sendable {
    let revision: Int
    let senses: [String]
    let usIPA: String?

    var url: URL? {
        URL(string: "https://en.wiktionary.org/w/index.php?oldid=\(revision)")
    }

    static let entries: [String: WiktionaryEntry]? = {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let file = bundle.url(forResource: "Wiktionary", withExtension: "json"),
              let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode([String: WiktionaryEntry].self, from: data)
    }()

    static func lookup(_ text: String) -> WiktionaryEntry? {
        let key = text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return entries?[key]
    }
}
