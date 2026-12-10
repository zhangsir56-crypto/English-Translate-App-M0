import Foundation

struct Caption: Equatable, Sendable {
    let start: Double
    let end: Double
    let text: String
    let translation: String?

    init(start: Double, end: Double, text: String, translation: String? = nil) {
        self.start = start
        self.end = end
        self.text = text
        self.translation = translation
    }
}

struct SavedTranscript: Decodable {
    private struct Row: Decodable {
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
            return Caption(start: Double(row.startMs) / 1000, end: end, text: text, translation: translation)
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
