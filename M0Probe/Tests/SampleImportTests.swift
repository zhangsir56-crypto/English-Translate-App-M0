#if !SWIFT_PACKAGE
import XCTest
import AVFoundation
import PDFKit
@testable import M0Probe

final class SampleImportTests: XCTestCase {
    @MainActor
    func testRealMP3ImportsWithoutTruncationAndSeeksWhilePaused() async throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "englishpod_C0010pb", withExtension: "mp3"))
        try await checkMedia(source, hasVideo: false, durationRange: 915...1100, positions: [915, 15, 0])
    }

    @MainActor
    func testGeneratedMP4ImportsVideoAndSeeksWhilePaused() async throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "englishpod_C0010pb.generated", withExtension: "mp4"))
        try await checkMedia(source, hasVideo: true, durationRange: 986.1...986.3, positions: [0, 15, 915, 984])
    }

    @MainActor
    func testPlaybackRateSwitchesWhilePausedPlayingAndImmediatelyAfterSeek() async throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "englishpod_C0010pb", withExtension: "mp3"))
        let imported = try await ImportFile.copy(source, media: true)
        let playback = Playback()
        defer {
            playback.pause()
            playback.player.replaceCurrentItem(with: nil)
            try? FileManager.default.removeItem(at: imported.url)
        }
        let duration = try XCTUnwrap(imported.duration)
        playback.load(imported.url, duration: duration)
        try await waitForReady(playback.player, source: source)

        let rates: [Float] = PlaybackRateMenu.supportedRates
        XCTAssertEqual(rates, [0.5, 0.75, 1, 1.25, 1.5])
        XCTAssertEqual(PlaybackRateMenu(rate: 1.25) { _ in }, PlaybackRateMenu(rate: 1.25) { _ in })
        XCTAssertNotEqual(PlaybackRateMenu(rate: 1.25) { _ in }, PlaybackRateMenu(rate: 1.5) { _ in })

        // Paused: switching all 5 rates updates state & defaultRate while keeping player paused.
        for rate in rates {
            playback.setRate(rate)
            XCTAssertEqual(playback.rate, rate)
            XCTAssertEqual(playback.player.defaultRate, rate, accuracy: 0.001)
            XCTAssertFalse(playback.isPlaying)
            XCTAssertEqual(playback.player.rate, 0)
        }

        // Starting playback adopts the last rate chosen while paused (1.5x).
        playback.toggle()
        XCTAssertTrue(playback.isPlaying)
        for _ in 0..<60 {
            if abs(playback.player.rate - 1.5) < 0.01 { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(playback.player.rate, 1.5, accuracy: 0.01)

        // Playing: switching all 5 rates immediately updates AVPlayer.rate.
        for rate in rates {
            playback.setRate(rate)
            XCTAssertEqual(playback.rate, rate)
            XCTAssertEqual(playback.player.defaultRate, rate, accuracy: 0.001)
            XCTAssertTrue(playback.isPlaying)
            for _ in 0..<40 {
                if abs(playback.player.rate - rate) < 0.01 { break }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            XCTAssertEqual(playback.player.rate, rate, accuracy: 0.01)
        }

        // Immediately after seek while playing: rate change persists through seek completion.
        playback.seek(to: 120)
        playback.setRate(1.25)
        for _ in 0..<100 {
            if abs(playback.player.currentTime().seconds - 120) < 2.0,
               abs(playback.player.rate - 1.25) < 0.01 { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(playback.rate, 1.25)
        XCTAssertEqual(playback.player.defaultRate, 1.25, accuracy: 0.001)
        XCTAssertTrue(playback.isPlaying)
        XCTAssertEqual(playback.player.rate, 1.25, accuracy: 0.01)

        // Immediately after seek while paused: stays paused and adopts chosen rate on next play.
        playback.pause()
        playback.seek(to: 45)
        playback.setRate(0.75)
        for _ in 0..<100 {
            if abs(playback.position - 45) < 0.25 { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertFalse(playback.isPlaying)
        XCTAssertEqual(playback.player.rate, 0)
        XCTAssertEqual(playback.rate, 0.75)
        XCTAssertEqual(playback.player.defaultRate, 0.75, accuracy: 0.001)
        playback.toggle()
        for _ in 0..<60 {
            if abs(playback.player.rate - 0.75) < 0.01 { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(playback.isPlaying)
        XCTAssertEqual(playback.player.rate, 0.75, accuracy: 0.01)
    }

    @MainActor
    private func waitForReady(_ player: AVPlayer, source: URL, timeout: Duration = .seconds(10)) async throws {
        let item = try XCTUnwrap(player.currentItem)
        let start = ContinuousClock.now
        let deadline = start + timeout
        while item.status == .unknown, player.status != .failed, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }

        let status = item.status
        let state: String
        switch status {
        case .readyToPlay: state = "readyToPlay"
        case .failed: state = "failed"
        case .unknown: state = "unknown"
        @unknown default: state = "unrecognized(\(status.rawValue))"
        }
        let error = item.error ?? player.error
        let details = "M0_READY \(source.pathExtension) status=\(state) elapsed=\(start.duration(to: .now)) error=\(String(describing: error))"
        print(details)
        XCTAssertTrue(player.currentItem === item, details)
        XCTAssertEqual(status, .readyToPlay, details)
    }

    @MainActor
    private func checkMedia(_ source: URL, hasVideo: Bool, durationRange: ClosedRange<Double>, positions: [Double]) async throws {
        let imported = try await ImportFile.copy(source, media: true)
        let playback = Playback()
        defer {
            playback.pause()
            playback.player.replaceCurrentItem(with: nil)
            try? FileManager.default.removeItem(at: imported.url)
        }
        XCTAssertEqual(imported.url.pathExtension, source.pathExtension)
        XCTAssertEqual(imported.hasVideo, hasVideo)
        XCTAssertEqual(try Data(contentsOf: imported.url), try Data(contentsOf: source))
        let duration = try XCTUnwrap(imported.duration)
        XCTAssertTrue(durationRange.contains(duration), "Unexpected imported duration: \(duration)")
        print("M0_SAMPLE \(source.pathExtension.uppercased()) duration=\(duration) bytes=\((try Data(contentsOf: source)).count)")
        playback.load(imported.url, duration: duration)
        try await waitForReady(playback.player, source: source, timeout: hasVideo ? .seconds(30) : .seconds(10))
        for target in positions {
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
