import Foundation
import XCTest
#if SWIFT_PACKAGE
@testable import M0ProbeCore
#else
@testable import M0Probe
#endif

@available(macOS 10.15, *)
final class VocabularySourceTests: XCTestCase {
    private let lesson = UUID()

    private func transcript(_ rows: [Caption], task: String? = "job", version: Int = 1) throws -> VocabularyTranscript {
        try XCTUnwrap(VocabularyTranscript(lessonID: lesson, displayVersion: version, mediaFingerprint: "media",
                                           taskID: task, captions: rows))
    }

    private func anchor(_ rows: [Caption], version: Int = 1, last: Bool = false) throws -> VocabularySource {
        let display = CaptionText(rows)
        let range = (display.text as NSString).range(of: "really", options: last ? .backwards : [])
        let selected = try XCTUnwrap(display.selection(range, lessonID: lesson, version: version))
        return try XCTUnwrap(VocabularySource(selection: selected, lessonID: lesson,
                                              transcript: transcript(rows, version: version)))
    }

    func testSameEnglishPositionSurvivesBilingualOffsetsAndReload() throws {
        func rows(_ chinese: String?) -> [Caption] {
            [Caption(start: 0, end: 1, text: "Before.", translation: chinese),
             Caption(start: 1, end: 2, text: "🙂 really really", translation: chinese)]
        }
        let first = try anchor(rows(nil))
        let second = try anchor(rows(nil), last: true)
        let translated = try anchor(rows("中文"), version: 42, last: true)
        XCTAssertEqual(second, translated)
        XCTAssertEqual(try second.key(for: "really"), try translated.key(for: "really"))
        XCTAssertNotEqual(try first.key(for: "really"), try second.key(for: "really"))
        XCTAssertEqual(second.playback, .init(startMs: 1000, endMs: 2000, usesWordTimes: false))
        XCTAssertEqual(try JSONDecoder().decode(VocabularySource.self, from: JSONEncoder().encode(second)), second)
    }

    func testRevisionSeparatesRetranscriptionAndOldLocalSubtitles() throws {
        let rows = [Caption(start: 0, end: 1, text: "really", translation: nil)]
        let source = try anchor(rows)
        let current = try transcript(rows)
        let newer = try transcript(rows, task: "next")
        XCTAssertEqual(source.availability(lessonID: lesson, media: "media", revision: current.revision), .available)
        XCTAssertEqual(source.availability(lessonID: lesson, media: "media", revision: newer.revision), .transcriptChanged)
        XCTAssertEqual(source.availability(lessonID: lesson, media: "media"), .transcriptChanged)
        XCTAssertEqual(source.availability(lessonID: lesson, media: "other"), .mediaChanged)
        XCTAssertEqual(source.availability(lessonID: nil), .lessonDeleted)
        XCTAssertEqual(source.availability(lessonID: UUID(), media: "media", revision: current.revision), .lessonDeleted)
        let legacy = try transcript(rows, task: nil)
        let changed = [Caption(start: 0, end: 1, text: "edited", translation: nil)]
        let retimed = [Caption(start: 0, end: 2, text: "really", translation: nil)]
        XCTAssertNotEqual(legacy.revision, try transcript(changed, task: nil).revision)
        XCTAssertNotEqual(legacy.revision, try transcript(retimed, task: nil).revision)
        let selection = try XCTUnwrap(CaptionText(rows).selection(NSRange(location: 0, length: 6),
                                                                 lessonID: lesson, version: 1))
        let replacement = try XCTUnwrap(VocabularySource(selection: selection, lessonID: lesson, transcript: newer))
        XCTAssertNotEqual(try source.key(for: "really"), try replacement.key(for: "really"))
        XCTAssertNil(VocabularySource(selection: selection, lessonID: lesson, transcript: try transcript(rows, version: 2)))
        XCTAssertNil(VocabularySource(selection: selection, lessonID: UUID(), transcript: current))
    }

    func testRestoringRepeatedWordChecksCurrentEnglishAndRevision() throws {
        let rows = [Caption(start: 0, end: 1, text: "really really", translation: nil)]
        let source = try anchor(rows, last: true)
        let translated = [Caption(start: 0, end: 1, text: "really really", translation: "真的")]
        let current = try transcript(translated, version: 5)
        let spans = try XCTUnwrap(source.captionSpans(in: translated, transcript: current, expected: "really"))
        XCTAssertEqual(spans, [VocabularySpan(index: 0, range: NSRange(location: 7, length: 6))])
        XCTAssertNil(source.captionSpans(in: translated, transcript: current, expected: "other"))
        XCTAssertNil(source.captionSpans(in: [], transcript: current, expected: "really"))
        let changed = try transcript(translated, task: "different")
        XCTAssertNil(source.captionSpans(in: translated, transcript: changed, expected: "really"))
    }

    func testSavedClipRequiresMatchingLessonFileAndDuration() throws {
        let media = URL(fileURLWithPath: "/fixture.mp3")
        let word = try anchor([Caption(start: 0, end: 1, text: "really nice", translation: nil,
                                       wordTimes: [[0, 360], [600, 1000]])])
        let sentence = try anchor([Caption(start: 0, end: 1, text: "really nice", translation: nil)])
        func clip(_ source: VocabularySource, id: UUID, hash: String = "media", duration: Double = 1) -> PodcastClip? {
            PodcastClip(source: source, lessonID: id, fingerprint: hash, media: media, duration: duration)
        }
        let precise = try XCTUnwrap(clip(word, id: lesson))
        XCTAssertTrue(precise.usesWordTimes)
        XCTAssertEqual(precise.end, 0.44, accuracy: 0.001)
        let fallback = try XCTUnwrap(clip(sentence, id: lesson))
        XCTAssertFalse(fallback.usesWordTimes)
        XCTAssertEqual(fallback.end, 1)
        XCTAssertNil(clip(word, id: UUID()))
        XCTAssertNil(clip(word, id: lesson, hash: "new"))
        XCTAssertNil(clip(word, id: lesson, duration: 0.3))
        XCTAssertNil(clip(word, id: lesson, duration: .nan))
    }

    func testStoredRangeRejectsInvalidUnicodeAndOverflow() {
        let text = "🙂 go"
        func range(_ offset: Int, _ length: Int) -> NSRange? {
            VocabularySpan(index: 0, range: NSRange(location: offset, length: length)).checkedRange(in: text)
        }
        XCTAssertNil(range(1, 1))
        XCTAssertNil(range(0, 1))
        XCTAssertEqual(range(0, 2), NSRange(location: 0, length: 2))
        let accent = "e\u{301}"
        let partial = VocabularySpan(index: 0, range: NSRange(location: 0, length: 1))
        let full = VocabularySpan(index: 0, range: NSRange(location: 0, length: 2))
        XCTAssertNil(partial.checkedRange(in: accent))
        XCTAssertEqual(full.checkedRange(in: accent), NSRange(location: 0, length: 2))
        XCTAssertNil(range(Int.max, 1))
        XCTAssertNil(range(2, Int.max))
        XCTAssertNil(range(0, 0))
        XCTAssertEqual(range(3, 2), NSRange(location: 3, length: 2))
    }

    func testWordPlaybackIsSeparateFromPosition() throws {
        let rows = [Caption(start: 0, end: 1, text: "really nice", translation: nil,
                            wordTimes: [[0, 360], [600, 1000]])]
        let precise = try anchor(rows)
        let legacy = try anchor([Caption(start: 0, end: 1, text: "really nice", translation: nil)])
        XCTAssertEqual(precise.playback, .init(startMs: 0, endMs: 440, usesWordTimes: true))
        XCTAssertEqual(try precise.key(for: "really"), try legacy.key(for: "really"))
    }

    func testPDFPositionsAndReplacementHaveNoFabricatedPlayback() throws {
        func pdf(_ page: Int, _ offset: Int) throws -> VocabularySource {
            let selected = try XCTUnwrap(QuerySelection.pdf("go go", range: NSRange(location: offset, length: 2),
                                                            lessonID: lesson, fingerprint: "book",
                                                            pageIndex: page, reliableOrder: false))
            return try XCTUnwrap(VocabularySource(selection: selected, lessonID: lesson))
        }
        let source = try pdf(0, 0)
        XCTAssertNil(source.playback)
        XCTAssertEqual(source.availability(lessonID: lesson, pdf: "book"), .available)
        XCTAssertEqual(source.availability(lessonID: lesson, pdf: "other"), .pdfChanged)
        XCTAssertNotEqual(try source.key(for: "go"), try pdf(0, 3).key(for: "go"))
        XCTAssertNotEqual(try source.key(for: "go"), try pdf(1, 0).key(for: "go"))
    }

    func testManualTextIsScopedToLessonAndNormalizedWithoutFoldingCase() throws {
        func key(_ input: String, _ id: UUID) throws -> String {
            let selection = try XCTUnwrap(QuerySelection.manual(input))
            let source = try XCTUnwrap(VocabularySource(selection: selection, lessonID: id))
            XCTAssertNil(source.playback)
            XCTAssertEqual(source.availability(lessonID: id), .manual)
            return try source.key(for: selection.text)
        }
        XCTAssertEqual(try key("  Go\nnow ", lesson), try key("Go now", lesson))
        XCTAssertNotEqual(try key("Go now", lesson), try key("go now", lesson))
        XCTAssertNotEqual(try key("Go now", lesson), try key("Go now", UUID()))
    }
}
