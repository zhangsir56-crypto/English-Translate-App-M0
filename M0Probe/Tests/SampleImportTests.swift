#if !SWIFT_PACKAGE
import XCTest
import AVFoundation
import PDFKit
@testable import M0Probe

final class SampleImportTests: XCTestCase {
    @MainActor
    func testRealMP3ImportsWithoutTruncationAndSeeksWhilePaused() async throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "englishpod_C0010pb", withExtension: "mp3"))
        let imported = try await ImportFile.copy(source, media: true)
        let playback = Playback()
        defer {
            playback.pause()
            playback.player.replaceCurrentItem(with: nil)
            try? FileManager.default.removeItem(at: imported.url)
        }
        XCTAssertEqual(imported.url.pathExtension, "mp3")
        XCTAssertFalse(imported.hasVideo)
        XCTAssertEqual(try Data(contentsOf: imported.url), try Data(contentsOf: source))
        let duration = try XCTUnwrap(imported.duration)
        XCTAssertGreaterThan(duration, 915, "The sample must retain content beyond 15 minutes")
        XCTAssertLessThan(duration, 1100)
        print("M0_SAMPLE MP3 duration=\(duration) bytes=\((try Data(contentsOf: source)).count)")
        playback.load(imported.url, duration: duration)
        for _ in 0..<100 {
            if playback.player.currentItem?.status != .unknown { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertEqual(playback.player.currentItem?.status, .readyToPlay)
        for target in [915.0, 15.0, 0.0] {
            playback.seek(to: target)
            for _ in 0..<100 {
                if abs(playback.position - target) < 0.25,
                   abs(playback.player.currentTime().seconds - target) < 0.25 { break }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            XCTAssertEqual(playback.position, target, accuracy: 0.25)
            XCTAssertEqual(playback.player.currentTime().seconds, target, accuracy: 0.25)
            XCTAssertFalse(playback.isPlaying)
            XCTAssertEqual(playback.player.rate, 0)
        }
    }

    func testRealPDFImportsWithEightSelectablePages() async throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "010 - Driving Sales", withExtension: "pdf"))
        let imported = try await ImportFile.copy(source, media: false)
        defer { try? FileManager.default.removeItem(at: imported.url) }
        XCTAssertEqual(imported.url.pathExtension, "pdf")
        XCTAssertNil(imported.duration)
        XCTAssertFalse(imported.hasVideo)
        XCTAssertEqual(try Data(contentsOf: imported.url), try Data(contentsOf: source))
        let document = try XCTUnwrap(PDFDocument(url: imported.url))
        XCTAssertFalse(document.isLocked)
        XCTAssertEqual(document.pageCount, 8)
        for index in 0..<document.pageCount {
            let page = try XCTUnwrap(document.page(at: index))
            let text = try XCTUnwrap(page.string)
            XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            let selection = try XCTUnwrap(page.selection(for: NSRange(location: 0, length: min(20, text.utf16.count))))
            XCTAssertFalse((selection.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        print("M0_SAMPLE PDF pages=\(document.pageCount) selectablePages=8")
    }
}
#endif
