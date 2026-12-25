import Foundation
import CryptoKit

struct IMAReceipt: Codable {
    enum Phase: String, Codable {
        case importing, readyToAdd, adding, appending, verified
    }

    let snapshot: UUID
    let library: IMATarget
    let title: String
    let marker: String
    let bodyHash: Data
    var singleLineHash: Data? = nil
    let previousHash: Data
    let isAppend: Bool
    var mediaID: String?
    var noteID: String?
    var phase: Phase

    static func hash(_ value: String) -> Data {
        Data(SHA256.hash(data: Data(value.utf8)))
    }

    // Markdown is read back as plain text. Paragraph separators may change in transit.
    static func normalized(_ value: String) -> String {
        value.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func check(_ content: String) throws {
        let parts = content.components(separatedBy: marker)
        guard parts.count == 2 else { throw IMAError.uncertain }
        // ima can concatenate Markdown lines. Only accept an exact precomputed rendering.
        let digest = Self.hash(Self.normalized(parts[1]))
        guard digest == bodyHash || singleLineHash == digest else { throw IMAError.uncertain }
        let prefix = Self.normalized(parts[0])
        // A service may lift the first Markdown heading into the note title.
        guard Self.hash(prefix) == previousHash || (!isAppend && prefix == title) else { throw IMAError.uncertain }
    }

    static func load(_ account: String) throws -> IMAReceipt? {
        guard let data = try IMAVault.read("receipt." + account) else { return nil }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}

@MainActor
struct IMAWriter {
    private static var busy = false
    let client: IMAClient
    let read: () throws -> IMAReceipt?
    let save: (IMAReceipt?) throws -> Void

    init(client: IMAClient) {
        self.init(client: client, read: { try IMAReceipt.load(client.account) }, save: { receipt in
            let data = try receipt.map { try JSONEncoder().encode($0) }
            try IMAVault.save(data, as: "receipt." + client.account)
        })
    }

    init(client: IMAClient, read: @escaping () throws -> IMAReceipt?, save: @escaping (IMAReceipt?) throws -> Void) {
        self.client = client
        self.read = read
        self.save = save
    }

    func submit(snapshot: UUID, library: IMATarget, title: String, media: IMATarget?,
                note: String?, body: String) async throws {
        guard !Self.busy else { throw IMAError.busy }
        Self.busy = true
        defer { Self.busy = false }
        let last = try read()
        if let last {
            guard last.phase == .verified else { throw IMAError.uncertain }
            guard last.snapshot != snapshot else { throw IMAError.duplicate }
        }
        guard !body.isEmpty, !title.isEmpty, (media == nil) == (note == nil),
              try await client.libraries().contains(library) else { throw IMAError.invalid }
        var previous = ""
        if let note, let media {
            guard try await client.media(in: library.id).contains(media),
                  try await client.noteID(media.id) == note else { throw IMAError.invalid }
            previous = try await client.content(note)
        }

        let marker = "IMABATCH" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        var receipt = IMAReceipt(snapshot: snapshot, library: library, title: title, marker: marker,
                                 bodyHash: IMAReceipt.hash(IMAReceipt.normalized(body)),
                                 previousHash: IMAReceipt.hash(IMAReceipt.normalized(previous)),
                                 isAppend: note != nil, mediaID: media?.id, noteID: note, phase: note == nil ? .importing : .appending)
        receipt.singleLineHash = IMAReceipt.hash(IMAReceipt.normalized(body).replacingOccurrences(of: "\n", with: ""))
        // Literal Markdown blocks prevent links, HTML or formatting in pasted text becoming active.
        let literal = IMAReceipt.normalized(body).components(separatedBy: "\n").map { "    " + $0 }
        guard title.rangeOfCharacter(from: .newlines) == nil else { throw IMAError.invalid }
        try VocabularyExport.checkSensitive([title, body])
        let escaped = title.unicodeScalars.map { scalar -> String in
            let asciiPunctuation = scalar.isASCII && !CharacterSet.alphanumerics.contains(scalar) && scalar != " "
            return (asciiPunctuation ? "\\" : "") + String(scalar)
        }.joined()
        let heading = note == nil ? "# " + escaped : ""
        let markdown = heading + "\n\n" + marker + "\n\n" + literal.joined(separator: "\n") + "\n"
        try Task.checkCancellation()
        try save(receipt)
        let result: String
        do {
            result = try await client.write(markdown, note: note)
        } catch IMAError.rejected(let code) {
            try save(last)
            throw IMAError.rejected(code)
        }
        if let note, result != note { throw IMAError.uncertain }
        receipt.noteID = result
        if note == nil {
            receipt.phase = .readyToAdd
            try save(receipt)
        }
        try await reconcile(receipt, allowAdd: true)
    }

    func resume(marker: String, allowAdd: Bool) async throws {
        guard !Self.busy else { throw IMAError.busy }
        Self.busy = true
        defer { Self.busy = false }
        guard let receipt = try read(), receipt.marker == marker, receipt.phase != .verified else {
            throw IMAError.invalid
        }
        try await reconcile(receipt, allowAdd: allowAdd && receipt.phase == .readyToAdd)
    }

    private func reconcile(_ saved: IMAReceipt, allowAdd: Bool) async throws {
        var receipt = saved
        if receipt.phase == .importing {
            let found = try await client.locate(receipt.marker)
            try receipt.check(await client.content(found))
            receipt.noteID = found
            receipt.phase = .readyToAdd
            try save(receipt)
        }
        guard let note = receipt.noteID else { throw IMAError.uncertain }
        if receipt.phase == .readyToAdd {
            guard allowAdd else { throw IMAError.uncertain }
            try receipt.check(await client.content(note))
            guard try await client.libraries().contains(receipt.library) else { throw IMAError.invalid }
            receipt.phase = .adding
            try save(receipt)
            do {
                receipt.mediaID = try await client.add(note, to: receipt.library.id, title: receipt.title)
            } catch IMAError.rejected(let code) {
                receipt.phase = .readyToAdd
                try save(receipt)
                throw IMAError.rejected(code)
            }
            try save(receipt)
        }
        let items = try await client.media(in: receipt.library.id)
        let matches = items.filter { item in
            if let id = receipt.mediaID { return item.id == id }
            return item.name == receipt.title
        }
        var ids = Set<String>()
        for item in matches {
            if try await client.noteID(item.id) == note { ids.insert(item.id) }
        }
        guard ids.count == 1 else { throw IMAError.uncertain }
        try receipt.check(await client.content(note))
        receipt.mediaID = ids.first
        receipt.phase = .verified
        try save(receipt)
    }
}
