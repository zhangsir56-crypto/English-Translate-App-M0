import Foundation
import CryptoKit

// UTF-16 coordinates in one English cue or PDF page, never in the bilingual display.
struct VocabularySpan: Codable, Equatable, Sendable {
    let index: Int
    let offset: Int
    let length: Int

    func checkedRange(in text: String) -> NSRange? {
        let count = text.utf16.count
        guard index >= 0, offset >= 0, offset < count, length > 0, length <= count - offset else { return nil }
        let range = NSRange(location: offset, length: length)
        guard Range(range, in: text) != nil else { return nil }
        return range
    }

    init(index: Int, range: NSRange) {
        self.index = index
        offset = range.location
        length = range.length
    }
}

// Build once for a decoded transcript when needed, off the playback path.
struct VocabularyTranscript: Sendable {
    let lessonID: UUID
    let displayVersion: Int
    let mediaFingerprint: String
    let revision: String

    @available(macOS 10.15, *)
    init?(lessonID: UUID, displayVersion: Int, mediaFingerprint: String, taskID: String?, captions: [Caption]) {
        guard !mediaFingerprint.isEmpty, !captions.isEmpty else { return nil }
        self.lessonID = lessonID
        self.displayVersion = displayVersion
        self.mediaFingerprint = mediaFingerprint
        // A new task can produce identical English. Adding Chinese to an existing task
        // changes the JSON and global display offsets but must preserve this identity.
        var hash = SHA256()
        let task = taskID ?? ""
        hash.update(data: Data("v1|\(task.utf8.count):\(task)".utf8))
        for cue in captions {
            let start = (cue.start * 1000).rounded()
            let end = (cue.end * 1000).rounded()
            guard start >= 0, start < end, end < Double(Int.max) else { return nil }
            hash.update(data: Data("|\(Int(start)),\(Int(end)),\(cue.text.utf8.count):\(cue.text)".utf8))
        }
        revision = Data(hash.finalize()).base64EncodedString()
    }
}

struct VocabularySource: Codable, Equatable, Sendable {
    enum Location: Codable, Equatable, Sendable {
        case transcript(media: String, revision: String, spans: [VocabularySpan])
        case pdf(fingerprint: String, spans: [VocabularySpan])
        case manual
    }

    struct Playback: Codable, Equatable, Sendable {
        let startMs: Int
        let endMs: Int
        let usesWordTimes: Bool
    }

    enum Availability: Equatable {
        case available, manual, lessonDeleted, mediaChanged, transcriptChanged, pdfChanged
    }

    let lessonID: UUID
    let location: Location
    let playback: Playback?

    init?(selection: QuerySelection, lessonID: UUID, transcript: VocabularyTranscript? = nil) {
        self.lessonID = lessonID
        switch selection.source {
        case let .transcript(id, version, cues, start, end):
            guard id == lessonID, let transcript, transcript.lessonID == id,
                  transcript.displayVersion == version,
                  selection.spans.first?.index == cues.lowerBound,
                  selection.spans.last?.index == cues.upperBound else { return nil }
            location = .transcript(media: transcript.mediaFingerprint, revision: transcript.revision,
                                   spans: selection.spans)
            let left = ((selection.wordWindow?.lowerBound ?? start) * 1000).rounded()
            let right = ((selection.wordWindow?.upperBound ?? end) * 1000).rounded()
            guard left >= 0, left < right, right < Double(Int.max) else { return nil }
            playback = Playback(startMs: Int(left), endMs: Int(right), usesWordTimes: selection.wordWindow != nil)
        case let .pdf(id, fingerprint, page):
            guard id == lessonID, !fingerprint.isEmpty, selection.spans.first?.index == page else { return nil }
            location = .pdf(fingerprint: fingerprint, spans: selection.spans)
            playback = nil
        case .manual:
            location = .manual
            playback = nil
        }
    }

    // Saved offsets refer to English within a cue, never to the combined bilingual string.
    func captionSpans(in rows: [Caption], transcript: VocabularyTranscript,
                      expected: String) -> [VocabularySpan]? {
        guard availability(lessonID: transcript.lessonID, media: transcript.mediaFingerprint,
                           revision: transcript.revision) == .available,
              case let .transcript(_, _, spans) = location, !spans.isEmpty else { return nil }
        var parts: [String] = []
        var previous = -1
        for span in spans {
            guard span.index > previous, rows.indices.contains(span.index),
                  let range = span.checkedRange(in: rows[span.index].text) else { return nil }
            parts.append((rows[span.index].text as NSString).substring(with: range))
            previous = span.index
        }
        guard QuerySelection.manual(parts.joined(separator: "\n\n"))?.text == expected else { return nil }
        return spans
    }

    // The caller must look up the original lesson UUID, never match by title or file name.
    func availability(lessonID currentID: UUID?, media: String? = nil, revision: String? = nil,
                      pdf: String? = nil) -> Availability {
        guard currentID == lessonID else { return .lessonDeleted }
        switch location {
        case let .transcript(expected, version, _):
            guard media == expected else { return .mediaChanged }
            return revision == version ? .available : .transcriptChanged
        case let .pdf(expected, _):
            return pdf == expected ? .available : .pdfChanged
        case .manual:
            return .manual
        }
    }

    @available(macOS 10.15, *)
    func key(for normalizedText: String) throws -> String {
        // No user edits, translation, title, play padding or transient display version in the key.
        struct Identity: Encodable {
            let lesson: UUID
            let location: Location
            let text: String
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let identity = Identity(lesson: lessonID, location: location,
                                text: normalizedText.precomposedStringWithCanonicalMapping)
        return Data(SHA256.hash(data: try encoder.encode(identity))).base64EncodedString()
    }
}
