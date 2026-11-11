import Foundation

struct Caption: Equatable {
    let start: Double
    let end: Double
    let text: String
}

enum Timeline {
    // 测试字幕与导入音轨无关，不是语音转写结果。
    static let fixture = [
        Caption(start: 0.5, end: 3, text: "This is a timing test, not a transcript."),
        Caption(start: 4, end: 8, text: "Select a word or a sentence to open the query card."),
        Caption(start: 8, end: 12, text: "Playback remains paused after closing the card.")
    ]

    static func activeIndex(at time: Double, captions: [Caption]) -> Int? {
        guard time.isFinite, time >= 0, !captions.isEmpty else { return nil }
        return captions.lastIndex { $0.start <= time } ?? captions.startIndex
    }

    static func clamped(_ time: Double, duration: Double) -> Double {
        guard time.isFinite, duration.isFinite, duration > 0 else { return 0 }
        return min(max(time, 0), duration)
    }
}