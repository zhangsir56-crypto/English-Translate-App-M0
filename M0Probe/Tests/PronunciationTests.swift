import Foundation
import XCTest
#if SWIFT_PACKAGE
@testable import M0ProbeCore
#else
@testable import M0Probe
#endif

final class PronunciationTests: XCTestCase {
    func testContextRecommendationsAndFallback() throws {
        for (word, choices) in ReadingGuide.entries {
            let known = try LocalPronunciation.lookup(word).readings
            XCTAssertTrue(choices.allSatisfy { known.contains($0.ipa) }, word)
            XCTAssertNil(ReadingGuide.recommendation(word: word, before: "", after: ""))
        }
        for (word, left, right, expected) in [
            ("record", "We will", "the show.", "verb"), ("record", "a", "of events", "noun"),
            ("lead", "to", "the way", "verb"), ("lead", "contains", "paint", "metal"),
            ("read", "I", "it yesterday.", "past"), ("read", "I will", "it.", "present"),
            ("live", "I", "in China.", "verb"), ("live", "a", "broadcast.", "adj"),
            ("wind", "a cold", "blew.", "air"), ("wind", "to", "it up", "turn")
        ] {
            XCTAssertEqual(ReadingGuide.recommendation(word: word, before: left, after: right)?.kind, expected)
        }
        XCTAssertNil(ReadingGuide.recommendation(word: "read", before: "I", after: "books."))
    }

    func testM0StressAndVariants() throws {
        let result = try LocalPronunciation.lookup(" COMPLIMENTARY ")
        XCTAssertEqual(result.readings, ["ˌkɑmpləˈmɛntɚi"])
        XCTAssertTrue(result.license.contains("Carnegie Mellon University"))
        XCTAssertEqual(try LocalPronunciation.lookup("record").readings,
                       ["ɹəˈkɔɹd", "ˈɹɛkɚd", "ɹɪˈkɔɹd"])
        XCTAssertEqual(try LocalPronunciation.lookup("read").readings, ["ˈɹɛd", "ˈɹid"])
    }

    func testOriginalWordAndIndependentIPA() throws {
        XCTAssertEqual(try WiktionaryEntry.lookup("children")?.headword, "child")
        XCTAssertEqual(try LocalPronunciation.lookup("children").readings, ["ˈtʃɪldɹən"])
        XCTAssertEqual(try WiktionaryEntry.lookup("complimentary")?.usIPA, "/ˌkɑmplɪˈmɛnt(ə)ɹi/")
        XCTAssertEqual(try LocalPronunciation.lookup("banana").readings, ["bəˈnænə"])
        XCTAssertEqual(try LocalPronunciation.lookup("computer").readings, ["kəmˈpjutɚ"])
    }

    func testPunctuationAndMissingSelections() throws {
        XCTAssertEqual(try LocalPronunciation.lookup("don’t").readings, ["ˈdoʊnt", "ˈdoʊn"])
        XCTAssertEqual(try LocalPronunciation.lookup("well‑known").readings, ["ˈwɛlˈnoʊn"])
        for text in ["zzqvnotaword", "keep our costs down", "a runny nose", "bank\u{0}x", ""] {
            XCTAssertTrue(try LocalPronunciation.lookup(text).readings.isEmpty)
        }
    }

    func testMissingResourceIsNotAMissingWord() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertThrowsError(try LocalPronunciation.lookup("record", in: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
