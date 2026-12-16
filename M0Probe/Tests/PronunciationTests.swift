import Foundation
import XCTest
#if SWIFT_PACKAGE
@testable import M0ProbeCore
#else
@testable import M0Probe
#endif

final class PronunciationTests: XCTestCase {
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
