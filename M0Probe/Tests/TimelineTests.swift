import XCTest
#if SWIFT_PACKAGE
@testable import M0ProbeCore
#else
@testable import M0Probe
#endif

final class TimelineTests: XCTestCase {
    func testHighlightPreviewsFirstCaptionAndFollowsPlaybackPosition() {
        let captions = [Caption(start: 0.5, end: 1, text: "a"), Caption(start: 1.5, end: 2.5, text: "b")]
        for time in [0.0, 0.499, 0.5, 0.999, 1.0, 1.499] {
            XCTAssertEqual(Timeline.activeIndex(at: time, captions: captions), 0)
        }
        for time in [1.5, 2.5, 3.0] {
            XCTAssertEqual(Timeline.activeIndex(at: time, captions: captions), 1)
        }
        XCTAssertEqual(Timeline.activeIndex(at: 0.499, captions: captions), 0)
        for time in [-1.0, .nan, .infinity] {
            XCTAssertNil(Timeline.activeIndex(at: time, captions: captions))
        }
        XCTAssertNil(Timeline.activeIndex(at: 0, captions: []))
    }
    func testSeekClampsBothEndsAndInvalidInputs() {
        XCTAssertEqual(Timeline.clamped(3 - 15, duration: 20), 0)
        XCTAssertEqual(Timeline.clamped(18 + 15, duration: 20), 20)
        XCTAssertEqual(Timeline.clamped(7.5, duration: 20), 7.5)
        XCTAssertEqual(Timeline.clamped(.nan, duration: 20), 0)
        XCTAssertEqual(Timeline.clamped(5, duration: .infinity), 0)
        XCTAssertEqual(Timeline.clamped(5, duration: 0), 0)
    }
    func testFixtureHasOrderedValidRanges() {
        var end = 0.0
        for caption in Timeline.fixture {
            XCTAssertGreaterThanOrEqual(caption.start, end)
            XCTAssertGreaterThan(caption.end, caption.start)
            XCTAssertFalse(caption.text.isEmpty)
            end = caption.end
        }
    }
}

final class MediaFormatTests: XCTestCase {
    func testMP3AndMP4KeepTheirOwnExtension() {
        XCTAssertEqual(MediaFormat(fileExtension: "MP3")?.rawValue, "mp3")
        XCTAssertEqual(MediaFormat(fileExtension: "mp4")?.rawValue, "mp4")
        XCTAssertEqual(MediaFormat(fileExtension: "PDF")?.rawValue, "pdf")
        XCTAssertTrue(MediaFormat.mp3.isMedia)
        XCTAssertTrue(MediaFormat.mp4.isMedia)
        XCTAssertFalse(MediaFormat.pdf.isMedia)
    }

    func testUnsupportedFormatsAreNotSilentlyRenamed() {
        for ext in ["", "txt", "wav", "m4a", ".mp3", "mp3.exe"] {
            XCTAssertNil(MediaFormat(fileExtension: ext))
        }
    }

    #if !SWIFT_PACKAGE
    func testInvalidMP3KeepsOriginalAndCleansTemporaryCopy() async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let source = folder.appendingPathComponent("broken.mp3")
        let contents = Data("This is text, not MP3 audio.".utf8)
        try contents.write(to: source)
        let imports = manager.temporaryDirectory.appendingPathComponent("M0Imports", isDirectory: true)
        let before = Set((try? manager.contentsOfDirectory(atPath: imports.path)) ?? [])
        do {
            let result = try await ImportFile.copy(source, media: true)
            try? manager.removeItem(at: result.url)
            XCTFail("Text renamed to MP3 must not be imported as audio")
        } catch {
            XCTAssertEqual(try Data(contentsOf: source), contents)
            XCTAssertEqual(Set((try? manager.contentsOfDirectory(atPath: imports.path)) ?? []), before)
        }
    }
    #endif
}
