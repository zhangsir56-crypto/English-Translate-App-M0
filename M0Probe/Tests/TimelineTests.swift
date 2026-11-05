import XCTest
#if SWIFT_PACKAGE
@testable import M0ProbeCore
#else
@testable import M0Probe
#endif

final class TimelineTests: XCTestCase {
    func testHalfOpenBoundariesAndSilence() {
        let captions = [Caption(start: 0, end: 1, text: "a"), Caption(start: 1.5, end: 2.5, text: "b")]
        for time in [0.0, 0.999] { XCTAssertEqual(Timeline.activeIndex(at: time, captions: captions), 0) }
        for time in [-1.0, 1, 1.499, 2.5, .nan, .infinity] { XCTAssertNil(Timeline.activeIndex(at: time, captions: captions)) }
        XCTAssertEqual(Timeline.activeIndex(at: 1.5, captions: captions), 1)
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