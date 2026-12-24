import Foundation

struct Caption: Equatable, Sendable {
    let start: Double
    let end: Double
    let text: String
    let translation: String?

    struct TimedWord: Equatable, Sendable {
        let range: NSRange
        let start: Double
        let end: Double
    }
    let words: [TimedWord]

    private static func aligned(_ text: String, times: [[Int]], start: Double, end: Double) -> [TimedWord] {
        guard !times.isEmpty else { return [] }
        let tokens = text.split(whereSeparator: \.isWhitespace)
        guard tokens.count == times.count else { return [] }
        let edges = CharacterSet(charactersIn: ".,!?:;()[]\"“”")
        var result: [TimedWord] = []
        var previous = start
        for (token, pair) in zip(tokens, times) {
            guard pair.count == 2 else { return [] }
            let left = Double(pair[0]) / 1000
            let right = Double(pair[1]) / 1000
            let trimmed = token.trimmingCharacters(in: edges)
            guard previous <= left, left < right, right <= end,
                  trimmed.range(of: #"^(?:[a-zA-Z0-9]+(?:['’-][a-zA-Z0-9]+)*|(?:[a-zA-Z]\.)+[a-zA-Z]|\$[0-9]+(?:\.[0-9]{1,2})?)\z"#, options: .regularExpression) != nil,
                  let range = token.range(of: trimmed) else { return [] }
            result.append(TimedWord(range: NSRange(range, in: text), start: left, end: right))
            previous = right
        }
        return result.first?.start == start && previous == end ? result : []
    }

    func wordSpan(covering selection: NSRange) -> ClosedRange<Double>? {
        guard let first = words.firstIndex(where: { NSIntersectionRange(selection, $0.range).length > 0 }),
              let last = words.lastIndex(where: { NSIntersectionRange(selection, $0.range).length > 0 }),
              selection.location <= words[first].range.location,
              NSMaxRange(selection) >= NSMaxRange(words[last].range) else { return nil }
        // Keep at most half the available silence; never include another timed word.
        let head = words[first].start
        let tail = words[last].end
        let before = first == 0 ? start : words[first - 1].end
        let after = last + 1 == words.count ? end : words[last + 1].start
        return (head - min(0.06, (head - before) / 2))...(tail + min(0.08, (after - tail) / 2))
    }

    init(start: Double, end: Double, text: String, translation: String? = nil, wordTimes: [[Int]] = []) {
        self.words = Self.aligned(text, times: wordTimes, start: start, end: end)
        self.start = start
        self.end = end
        self.text = text
        self.translation = translation
    }
}

struct SavedTranscript: Decodable {
    // Invalid optional timing must not invalidate an otherwise readable M2 course.
    private struct OptionalTimes: Decodable {
        let pairs: [[Int]]
        init(from decoder: Decoder) throws {
            pairs = (try? [[Int]](from: decoder)) ?? []
        }
    }

    private struct Row: Decodable {
        let wordTimes: OptionalTimes?
        let text: String
        let startMs: Int
        let endMs: Int
        let translation: String?
    }

    private let mediaSHA256: String
    private let captions: [Row]
    static let maximumBytes = 2 * 1024 * 1024

    enum ImportError: LocalizedError {
        case format, wrongMedia, invalidTimeline, tooLarge

        var errorDescription: String? {
            switch self {
            case .format: return "无法读取字幕 JSON，请选择已保存的课程转写文件。"
            case .wrongMedia: return "字幕与这门课程的音频或视频不匹配。"
            case .invalidTimeline: return "字幕为空，或时间戳重叠、倒序或超出媒体时长。"
            case .tooLarge: return "已保存的字幕文件超过 2 MB。"
            }
        }
    }

    static func decode(_ data: Data, fingerprint: String, duration: Double) throws -> [Caption] {
        guard data.count <= maximumBytes else { throw ImportError.tooLarge }
        guard let transcript = try? JSONDecoder().decode(Self.self, from: data) else { throw ImportError.format }
        guard transcript.mediaSHA256 == fingerprint else { throw ImportError.wrongMedia }
        guard duration.isFinite, duration > 0, !transcript.captions.isEmpty else { throw ImportError.invalidTimeline }

        let isBilingual = transcript.captions.contains { $0.translation != nil }
        var previousEnd = 0
        return try transcript.captions.map { row in
            let end = Double(row.endMs) / 1000
            let text = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard row.startMs >= previousEnd, row.endMs > row.startMs, end <= duration, !text.isEmpty else {
                throw ImportError.invalidTimeline
            }
            let translation = row.translation?.trimmingCharacters(in: .whitespacesAndNewlines)
            if isBilingual, translation?.isEmpty ?? true { throw ImportError.invalidTimeline }
            previousEnd = row.endMs
            return Caption(start: Double(row.startMs) / 1000, end: end, text: text, translation: translation,
                           wordTimes: row.wordTimes?.pairs ?? [])
        }
    }
}

enum Timeline {
    // 测试字幕与导入音轨无关，不是语音转写结果。
    static let fixture = [
        Caption(start: 0.5, end: 3, text: "This is a timing test, not a transcript."),
        Caption(start: 4, end: 8, text: "Select a word or a sentence to open the query card."),
        Caption(start: 8, end: 12, text: "Playback remains paused after closing the card.")
    ]

    static func activeIndex(at time: Double, captions: [Caption], duration: Double = .infinity) -> Int? {
        guard time.isFinite, time >= 0, time < duration, !captions.isEmpty else { return nil }
        var low = 0
        var high = captions.count
        while low < high {
            let mid = low + (high - low) / 2
            if captions[mid].start <= time {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low == 0 ? captions.startIndex : low - 1
    }

    static func timingReport(_ captions: [Caption]) -> String {
        let rows = captions.enumerated().map { index, caption in
            let startMs = Int((caption.start * 1_000).rounded())
            let text = caption.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return "\(index + 1)\t\(startMs)\t\(text)"
        }
        return (["cue\tstartMs\ttext"] + rows).joined(separator: "\n")
    }

    static func clamped(_ time: Double, duration: Double) -> Double {
        guard time.isFinite, duration.isFinite, duration > 0 else { return 0 }
        return min(max(time, 0), duration)
    }
}
