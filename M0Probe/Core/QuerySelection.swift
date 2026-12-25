import Foundation

// Older transcripts have only cue boundaries. Never estimate words from text length.
struct PodcastClip: Equatable, Sendable {
    let url: URL
    let start: Double
    let end: Double
    let cueCount: Int
    let usesWordTimes: Bool

    // Replaying an archived interval requires the same media, even if the transcript changed.
    init?(source: VocabularySource, lessonID: UUID, fingerprint: String, media: URL, duration: Double) {
        guard source.lessonID == lessonID,
              case let .transcript(expected, _, spans) = source.location,
              !expected.isEmpty, expected == fingerprint, !spans.isEmpty,
              let window = source.playback, window.startMs >= 0, window.endMs > window.startMs,
              media.isFileURL, MediaFormat(fileExtension: media.pathExtension)?.isMedia == true,
              duration.isFinite, Double(window.endMs) / 1000 <= duration else { return nil }
        url = media
        start = Double(window.startMs) / 1000
        end = Double(window.endMs) / 1000
        cueCount = spans.count
        usesWordTimes = window.usesWordTimes
    }

    init?(selection: QuerySelection, lessonID: UUID, version: Int, captions: [Caption],
          media: URL, duration: Double) {
        guard case let .transcript(id, revision, cues, start, end) = selection.source,
              id == lessonID, revision == version, media.isFileURL,
              MediaFormat(fileExtension: media.pathExtension)?.isMedia == true,
              duration.isFinite, start.isFinite, end.isFinite,
              start >= 0, start < end, end <= duration,
              captions.indices.contains(cues.lowerBound), captions.indices.contains(cues.upperBound),
              captions[cues.lowerBound].start == start, captions[cues.upperBound].end == end
        else { return nil }
        self.url = media
        let window = selection.wordWindow
        self.usesWordTimes = window != nil
        self.start = window?.lowerBound ?? start
        self.end = window?.upperBound ?? end
        self.cueCount = cues.count
    }
}

struct QuerySelection: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case transcript(lessonID: UUID, version: Int, cues: ClosedRange<Int>, start: Double, end: Double)
        case pdf(lessonID: UUID, fingerprint: String, pageIndex: Int)
        case manual
    }

    let source: Source
    let spans: [VocabularySpan]
    let wordWindow: ClosedRange<Double>?
    // UTF-16 offsets in the displayed transcript or the original PDF page, never in the normalized text.
    let range: NSRange?
    let original: String
    let text: String
    let before: String
    let after: String
    var hasContext: Bool { !before.isEmpty || !after.isEmpty }

    fileprivate init?(source: Source, range: NSRange?, original: String, before: String = "", after: String = "",
                      wordWindow: ClosedRange<Double>? = nil, spans: [VocabularySpan] = []) {
        self.spans = spans
        self.wordWindow = wordWindow
        self.source = source
        self.range = range
        self.original = original
        self.text = Self.normalized(original)
        guard !text.isEmpty else { return nil }
        self.before = Self.normalized(before)
        self.after = Self.normalized(after)
    }

    static func manual(_ input: String) -> QuerySelection? {
        QuerySelection(source: .manual, range: nil, original: input)
    }

    static func pdf(_ page: String, range: NSRange, lessonID: UUID, fingerprint: String,
                    pageIndex: Int, reliableOrder: Bool) -> QuerySelection? {
        guard pageIndex >= 0, let bounds = range.checkedBounds(in: page) else { return nil }
        let source = Source.pdf(lessonID: lessonID, fingerprint: fingerprint, pageIndex: pageIndex)
        let original = String(page[bounds])
        let spans = [VocabularySpan(index: pageIndex, range: range)]
        guard reliableOrder else {
            return QuerySelection(source: source, range: range, original: original, spans: spans)
        }

        let (before, after) = context(in: page, target: range)
        return QuerySelection(source: source, range: range, original: original, before: before, after: after,
                              spans: spans)
    }

    static func crossPagePDF(_ original: String, lessonID: UUID, fingerprint: String,
                             spans: [VocabularySpan]) -> QuerySelection? {
        guard let first = spans.first, let last = spans.last, first.index >= 0, first.index < last.index,
              spans.allSatisfy({ $0.offset >= 0 && $0.length > 0 }) else { return nil }
        return QuerySelection(source: .pdf(lessonID: lessonID, fingerprint: fingerprint, pageIndex: first.index),
                              range: nil, original: original, spans: spans)
    }

    private static func normalized(_ value: String) -> String {
        // Join a line-wrapped compound without guessing whether the printed hyphen is discretionary.
        let joined = value.replacingOccurrences(of: #"-[ \t]*\R[ \t]*"#, with: "-", options: .regularExpression)
        return joined.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    fileprivate static func context(in text: String, target: NSRange) -> (String, String) {
        // Layout breaks must not create sentences. Keep UTF-16 offsets unchanged, including CRLF.
        let flat = text.replacingOccurrences(of: #"[\r\n]"#, with: " ", options: .regularExpression)
        let string = flat as NSString
        var sentences: [NSRange] = []
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length),
                                   options: [.bySentences, .substringNotRequired]) { _, range, _, _ in
            sentences.append(range)
        }
        let original = text as NSString
        func overlapsContent(_ sentence: NSRange) -> Bool {
            let overlap = NSIntersectionRange(sentence, target)
            return overlap.length > 0 && !original.substring(with: overlap).allSatisfy(\.isWhitespace)
        }
        guard let first = sentences.firstIndex(where: overlapsContent),
              let last = sentences.lastIndex(where: overlapsContent) else {
            return ("", "")
        }
        let start = min(target.location, sentences[max(0, first - 1)].location)
        let end = max(NSMaxRange(target), NSMaxRange(sentences[min(sentences.count - 1, last + 1)]))
        return (original.substring(with: NSRange(location: start, length: target.location - start)),
                original.substring(with: NSRange(location: NSMaxRange(target), length: end - NSMaxRange(target))))
    }
}

// Same display contract as CaptionReader: highlight both lines, query only the English portions.
struct CaptionText {
    private let captions: [Caption]
    let text: String
    let ranges: [NSRange]

    init(_ captions: [Caption]) {
        self.captions = captions
        let display = NSMutableString(capacity: 0)
        ranges = captions.map { caption in
            let lines = caption.translation.map { caption.text + "\n" + $0 } ?? caption.text
            let range = NSRange(location: display.length, length: lines.utf16.count)
            display.append(lines + "\n\n")
            return range
        }
        text = display as String
    }

    func selection(_ range: NSRange, lessonID: UUID, version: Int) -> QuerySelection? {
        guard range.checkedBounds(in: text) != nil else { return nil }
        let visible = text as NSString
        var pieces: [(index: Int, range: NSRange)] = []
        var low = 0
        var high = ranges.count
        while low < high {
            let mid = low + (high - low) / 2
            if NSMaxRange(ranges[mid]) <= range.location { low = mid + 1 }
            else { high = mid }
        }
        for index in low..<ranges.count {
            let start = ranges[index].location
            if start >= NSMaxRange(range) { break }
            let english = NSRange(location: start, length: captions[index].text.utf16.count)
            let part = NSIntersectionRange(range, english)
            if part.length > 0, !visible.substring(with: part).allSatisfy(\.isWhitespace) {
                pieces.append((index, part))
            }
        }
        guard let first = pieces.first, let last = pieces.last else { return nil }
        let original = pieces.map { visible.substring(with: $0.range) }.joined(separator: "\n\n")
        let start = first.index
        let end = last.index
        let prefix = (captions[start].text as NSString).substring(to: first.range.location - ranges[start].location)
        let suffix = (captions[end].text as NSString).substring(from: NSMaxRange(last.range) - ranges[end].location)
        let left = start > 0 ? captions[start - 1].text + " " + prefix : prefix
        let right = end + 1 < captions.count ? suffix + " " + captions[end + 1].text : suffix
        // A cue can contain multiple sentences. Restrict the context without searching for the selected word.
        let target = NSRange(location: left.utf16.count, length: original.utf16.count)
        let (before, after) = QuerySelection.context(in: left + original + right, target: target)
        let source = QuerySelection.Source.transcript(lessonID: lessonID, version: version, cues: start...end,
                                                       start: captions[start].start, end: captions[end].end)
        func span(_ piece: (index: Int, range: NSRange)) -> ClosedRange<Double>? {
            let local = NSRange(location: piece.range.location - ranges[piece.index].location,
                                length: piece.range.length)
            return captions[piece.index].wordSpan(covering: local)
        }
        var window: ClosedRange<Double>?
        if let leftSpan = span(first), let rightSpan = span(last),
           leftSpan.lowerBound < rightSpan.upperBound,
           leftSpan.lowerBound >= captions[start].start, rightSpan.upperBound <= captions[end].end {
            // Intermediate cues are played in full, so only both selection edges require word times.
            window = leftSpan.lowerBound...rightSpan.upperBound
        }
        let spans = pieces.map { piece in
            VocabularySpan(index: piece.index, range: NSRange(
                location: piece.range.location - ranges[piece.index].location, length: piece.range.length))
        }
        return QuerySelection(source: source, range: range, original: original, before: before, after: after,
                              wordWindow: window, spans: spans)
    }
}

private extension NSRange {
    func checkedBounds(in text: String) -> Range<String.Index>? {
        let count = text.utf16.count
        guard location >= 0, location <= count, length > 0, length <= count - location else { return nil }
        guard (text as NSString).rangeOfComposedCharacterSequences(for: self) == self else { return nil }
        return Range(self, in: text)
    }
}
