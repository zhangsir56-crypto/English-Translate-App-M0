import Foundation
import XCTest
#if SWIFT_PACKAGE
@testable import M0ProbeCore
#else
@testable import M0Probe
#endif

final class QuerySelectionTests: XCTestCase {
    private let lesson = UUID()

    func testOriginalAudioUsesSelectedCueBoundaries() throws {
        let rows = [Caption(start: 0, end: 1.25, text: "Hello there.", translation: "你好"),
                    Caption(start: 2, end: 4.5, text: "Hello again.", translation: "又见面了")]
        let display = CaptionText(rows)
        let range = NSRange(location: display.ranges[1].location, length: 5)
        let selected = try XCTUnwrap(display.selection(range, lessonID: lesson, version: 3))
        let mp3 = URL(fileURLWithPath: "/sample.mp3")
        let single = try XCTUnwrap(PodcastClip(selection: selected, lessonID: lesson, version: 3,
                                              captions: rows, media: mp3, duration: 4.5))
        XCTAssertEqual(single.start, 2)
        XCTAssertEqual(single.end, 4.5)
        XCTAssertEqual(single.cueCount, 1)
        let both = try XCTUnwrap(display.selection(NSRange(location: 6, length: range.location - 1),
                                                   lessonID: lesson, version: 3))
        let clip = try XCTUnwrap(PodcastClip(selection: both, lessonID: lesson, version: 3, captions: rows,
                                            media: URL(fileURLWithPath: "/lesson.MP4"), duration: 5))
        XCTAssertEqual(clip.start, 0)
        XCTAssertEqual(clip.end, 4.5)
        XCTAssertEqual(clip.cueCount, 2)
        XCTAssertNil(PodcastClip(selection: selected, lessonID: UUID(), version: 3, captions: rows, media: mp3, duration: 5))
        XCTAssertNil(PodcastClip(selection: selected, lessonID: lesson, version: 4, captions: rows, media: mp3, duration: 5))
        XCTAssertNil(PodcastClip(selection: selected, lessonID: lesson, version: 3, captions: [], media: mp3, duration: 5))
        for duration in [4.0, Double.nan, Double.infinity] {
            XCTAssertNil(PodcastClip(selection: selected, lessonID: lesson, version: 3, captions: rows,
                                     media: mp3, duration: duration))
        }
        for url in [URL(fileURLWithPath: "/sample.pdf"), try XCTUnwrap(URL(string: "https://example.org/a.mp3"))] {
            XCTAssertNil(PodcastClip(selection: selected, lessonID: lesson, version: 3, captions: rows,
                                     media: url, duration: 5))
        }
        let pdf = try XCTUnwrap(QuerySelection.pdf("Hello", range: NSRange(location: 0, length: 5), lessonID: lesson,
                                                   fingerprint: "pdf", pageIndex: 0, reliableOrder: true))
        for other in [pdf, try XCTUnwrap(QuerySelection.manual("Hello"))] {
            XCTAssertNil(PodcastClip(selection: other, lessonID: lesson, version: 3, captions: rows, media: mp3, duration: 5))
        }
    }

    func testTimedWordsByOccurrenceAndCrossCueSelection() throws {
        let rows = [Caption(start: 0, end: 0.9, text: "Go, go now.", translation: "走",
                            wordTimes: [[0,200],[350,550],[700,900]]),
                    Caption(start: 1, end: 2, text: "Stay here.", wordTimes: [[1000,1500],[1600,2000]])]
        let display = CaptionText(rows)
        func clip(_ range: NSRange) throws -> PodcastClip {
            let selection = try XCTUnwrap(display.selection(range, lessonID: lesson, version: 1))
            return try XCTUnwrap(PodcastClip(selection: selection, lessonID: lesson, version: 1,
                                             captions: rows, media: URL(fileURLWithPath: "/a.mp3"), duration: 2))
        }
        let word = try clip(NSRange(location: 4, length: 2))
        XCTAssertTrue(word.usesWordTimes)
        XCTAssertEqual(word.start, 0.29, accuracy: 0.001)
        XCTAssertEqual(word.end, 0.625, accuracy: 0.001)
        let phrase = try clip(NSRange(location: 4, length: 7))
        XCTAssertEqual(phrase.end, 0.9)
        let both = try clip(NSRange(location: 4, length: display.ranges[1].location))
        XCTAssertEqual(both.start, word.start)
        XCTAssertEqual(both.end, 1.55, accuracy: 0.001)
        XCTAssertFalse(try clip(NSRange(location: 5, length: 1)).usesWordTimes)
    }

    func testSpokenGroupsAndLiteralCurrency() {
        let caption = Caption(start: 0, end: 1, text: "MP3 e.g., $5.",
                              wordTimes: [[0,400],[430,610],[640,1000]])
        XCTAssertEqual(caption.words.map { $0.range }, [NSRange(location: 0, length: 3),
            NSRange(location: 4, length: 3), NSRange(location: 10, length: 2)])
        XCTAssertNil(caption.wordSpan(covering: NSRange(location: 1, length: 2)))
    }

    func testOptionalWordTimesCannotBreakOldCaptions() throws {
        for extra in ["", ",\"wordTimes\":\"invalid\"", ",\"wordTimes\":[[0,250],[200,400]]",
                      ",\"wordTimes\":[[0,400]]", ",\"wordTimes\":[[0,100],[150,500]]"] {
            let json = "{\"mediaSHA256\":\"abc\",\"captions\":[{\"text\":\"Go now.\",\"startMs\":0,\"endMs\":400\(extra)}]}"
            let rows = try SavedTranscript.decode(Data(json.utf8), fingerprint: "abc", duration: 1)
            XCTAssertTrue(rows[0].words.isEmpty)
        }
    }

    private func transcript(_ lines: [String], bilingual: Bool = false) -> CaptionText {
        CaptionText(lines.enumerated().map { index, text in
            Caption(start: Double(index) + 0.5, end: Double(index + 1), text: text,
                    translation: bilingual ? "译文 \(index)" : nil)
        })
    }

    func testRepeatedWordUsesSelectedOccurrenceAndOneNeighborOnEachSide() throws {
        let display = transcript(["Too early.", "Before.", "We record a record.", "After.", "Too late."])
        let range = (display.text as NSString).range(of: "record", options: .backwards)
        let result = try XCTUnwrap(display.selection(range, lessonID: lesson, version: 7))
        XCTAssertEqual(result.source, .transcript(lessonID: lesson, version: 7, cues: 2...2, start: 2.5, end: 3))
        XCTAssertEqual(result.range, range)
        XCTAssertEqual(result.text, "record")
        XCTAssertEqual(result.spans, [VocabularySpan(index: 2, range: NSRange(location: 12, length: 6))])
        XCTAssertEqual(result.before, "Before. We record a")
        XCTAssertEqual(result.after, ". After.")
        XCTAssertTrue(result.hasContext)
    }

    func testLateSelectionStartsInGapAndSkipsTranslation() throws {
        let display = transcript(Array(repeating: "Hello.", count: 10_000), bilingual: true)
        let last = try XCTUnwrap(display.ranges.last)
        let range = NSRange(location: last.location - 2, length: 7)
        let selected = try XCTUnwrap(display.selection(range, lessonID: lesson, version: 4))
        XCTAssertEqual(selected.text, "Hello")
        XCTAssertEqual(selected.source, .transcript(lessonID: lesson, version: 4, cues: 9999...9999,
                                                     start: 9999.5, end: 10000))
        XCTAssertNil(display.selection(NSRange(location: last.location - 2, length: 2), lessonID: lesson, version: 4))
    }

    func testEdgesAndWholeSelection() throws {
        let display = transcript(["First.", "Second.", "Third."])
        let first = try XCTUnwrap(display.selection(display.ranges[0], lessonID: lesson, version: 1))
        XCTAssertEqual(first.before, "")
        XCTAssertEqual(first.after, "Second.")
        let last = try XCTUnwrap(display.selection(display.ranges[2], lessonID: lesson, version: 1))
        XCTAssertEqual(last.before, "Second.")
        XCTAssertEqual(last.after, "")
        let all = try XCTUnwrap(display.selection(NSRange(display.text.startIndex..., in: display.text),
                                                  lessonID: lesson, version: 1))
        XCTAssertEqual(all.text, "First. Second. Third.")
        XCTAssertFalse(all.hasContext)
    }

    func testBilingualRangeMapsOnlyEnglishAcrossThreeCues() throws {
        let display = transcript(["Before.", "We need help.", "Call now.", "Do it today.", "After."], bilingual: true)
        let visible = display.text as NSString
        let start = visible.range(of: "need").location
        let end = NSMaxRange(visible.range(of: "Do it"))
        let result = try XCTUnwrap(display.selection(NSRange(location: start, length: end - start),
                                                     lessonID: lesson, version: 9))
        XCTAssertEqual(result.text, "need help. Call now. Do it")
        XCTAssertEqual(result.before, "Before. We")
        XCTAssertEqual(result.after, "today. After.")
        XCTAssertEqual(result.source, .transcript(lessonID: lesson, version: 9, cues: 1...3, start: 1.5, end: 4))
        XCTAssertFalse(result.original.contains("译文"))
    }

    func testTranslationOnlyAndGapsDoNotCreateQueries() throws {
        let display = transcript(["One.", "Two."], bilingual: true)
        XCTAssertEqual(display.text, "One.\n译文 0\n\nTwo.\n译文 1\n\n")
        let visible = display.text as NSString
        XCTAssertEqual(display.ranges.map { visible.substring(with: $0) }, ["One.\n译文 0", "Two.\n译文 1"])
        for value in ["译文 0", "\n\n", "译文 0\n\n"] {
            XCTAssertNil(display.selection(visible.range(of: value), lessonID: lesson, version: 1))
        }
        let result = try XCTUnwrap(display.selection(visible.range(of: "译文 0\n\nTwo."), lessonID: lesson, version: 1))
        XCTAssertEqual(result.text, "Two.")
        XCTAssertEqual(result.before, "One.")
        XCTAssertEqual(result.source, .transcript(lessonID: lesson, version: 1, cues: 1...1, start: 1.5, end: 2))
    }

    func testUTF16PositionsAndInvalidRanges() throws {
        let display = transcript(["🎧 Try U.S. English.", "A well-known cafe\u{301}."], bilingual: true)
        let visible = display.text as NSString
        for phrase in ["🎧", "U.S.", "well-known cafe\u{301}"] {
            let result = try XCTUnwrap(display.selection(visible.range(of: phrase), lessonID: lesson, version: 1))
            XCTAssertEqual(result.text, phrase)
        }
        let accent = visible.range(of: "e\u{301}")
        let invalid = [
            NSRange(location: 0, length: 0), NSRange(location: 1, length: 1),
            NSRange(location: accent.location, length: 1), NSRange(location: -1, length: 1),
            NSRange(location: 1, length: -1), NSRange(location: NSNotFound, length: 1),
            NSRange(location: 2, length: Int.max), NSRange(location: visible.length, length: 1),
            visible.range(of: " ")
        ]
        for range in invalid {
            XCTAssertNil(display.selection(range, lessonID: lesson, version: 1), "\(range)")
        }
    }

    func testReliablePDFKeepsRawLinesAndOnlyImmediateNeighbors() throws {
        let page = "Older. Before. We keep our\ncosts down here. After. Later."
        let range = (page as NSString).range(of: "keep our\ncosts down")
        let result = try XCTUnwrap(QuerySelection.pdf(page, range: range, lessonID: lesson,
                                                      fingerprint: "pdf-v1", pageIndex: 0, reliableOrder: true))
        XCTAssertEqual(result.source, .pdf(lessonID: lesson, fingerprint: "pdf-v1", pageIndex: 0))
        XCTAssertEqual(result.range, range)
        XCTAssertEqual(result.original, "keep our\ncosts down")
        XCTAssertEqual(result.text, "keep our costs down")
        XCTAssertEqual(result.before, "Before. We")
        XCTAssertEqual(result.after, "here. After.")
    }

    func testPDFUnknownOrderNeverUsesOtherColumns() throws {
        let page = "Left column.\nWell-\r\nknown facts.\nRight column."
        let range = (page as NSString).range(of: "Well-\r\nknown facts.")
        let result = try XCTUnwrap(QuerySelection.pdf(page, range: range, lessonID: lesson,
                                                      fingerprint: "pdf-v2", pageIndex: 1, reliableOrder: false))
        XCTAssertEqual(result.original, "Well-\r\nknown facts.")
        XCTAssertEqual(result.text, "Well-known facts.")
        XCTAssertFalse(result.hasContext)
        XCTAssertEqual(result.before, "")
        XCTAssertEqual(result.after, "")
        XCTAssertNil(QuerySelection.pdf(page, range: NSRange(location: 0, length: Int.max),
                                        lessonID: lesson, fingerprint: "pdf-v2", pageIndex: 1, reliableOrder: true))
    }

    func testLeadingSpaceDoesNotPullAnExtraSentenceIntoContext() throws {
        let display = transcript(["Older. Before. Target. After. Later."])
        let range = (display.text as NSString).range(of: " Target.")
        let result = try XCTUnwrap(display.selection(range, lessonID: lesson, version: 1))
        XCTAssertEqual(result.text, "Target.")
        XCTAssertEqual(result.before, "Before.")
        XCTAssertEqual(result.after, "After.")
    }

    func testCrossSentencePDFPreservesPartialEdges() throws {
        let page = "Older. First. Part of it. Finish here. Next. Later."
        let range = (page as NSString).range(of: "of it. Finish")
        let result = try XCTUnwrap(QuerySelection.pdf(page, range: range, lessonID: lesson,
                                                      fingerprint: "pdf-v3", pageIndex: 3, reliableOrder: true))
        XCTAssertEqual(result.text, "of it. Finish")
        XCTAssertEqual(result.before, "First. Part")
        XCTAssertEqual(result.after, "here. Next.")
    }

    func testLongTextAndSameWordInDifferentCuesKeepTheirAnchors() throws {
        let long = String(repeating: "very ", count: 1_100) + "long."
        let display = transcript(["Again.", long, "Again."])
        let result = try XCTUnwrap(display.selection(display.ranges[1], lessonID: lesson, version: 2))
        XCTAssertEqual(result.text, long)
        let first = try XCTUnwrap(display.selection(display.ranges[0], lessonID: lesson, version: 2))
        let last = try XCTUnwrap(display.selection(display.ranges[2], lessonID: lesson, version: 2))
        XCTAssertEqual(first.text, last.text)
        XCTAssertNotEqual(first.range, last.range)
        XCTAssertNotEqual(first.source, last.source)
    }

    func testManualInputHasNoAnchorOrInventedContext() throws {
        XCTAssertNil(QuerySelection.manual(" \t\n"))
        let input = "  We're ready & waiting.  "
        let result = try XCTUnwrap(QuerySelection.manual(input))
        XCTAssertEqual(result.source, .manual)
        XCTAssertNil(result.range)
        XCTAssertEqual(result.original, input)
        XCTAssertEqual(result.text, "We're ready & waiting.")
        XCTAssertFalse(result.hasContext)
    }
}
