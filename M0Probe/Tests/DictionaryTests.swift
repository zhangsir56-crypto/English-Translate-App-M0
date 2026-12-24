import XCTest
#if SWIFT_PACKAGE
@testable import M0ProbeCore
#else
@testable import M0Probe
#endif

final class DictionaryTests: XCTestCase {
    func testPackAndWholeSelection() throws {
        XCTAssertEqual(try WiktionaryEntry.lookup(" Complimentary ")?.usIPA, "/ˌkɑmplɪˈmɛnt(ə)ɹi/")
        XCTAssertEqual(try WiktionaryEntry.lookup("GO\nWITH")?.match, .exact)
        XCTAssertNil(try WiktionaryEntry.lookup("come down with")?.usIPA)
        let hospital = try XCTUnwrap(WiktionaryEntry.lookup("hospital"))
        XCTAssertTrue(hospital.senses.contains("名词 · 医院"))
        XCTAssertEqual(hospital.url?.host, "zh.wiktionary.org")
        XCTAssertEqual(try WiktionaryEntry.lookup("go with")?.url?.host, "en.wiktionary.org")
    }

    func testRelatedPhrasesAreExplicitAndPreserveText() throws {
        let selection = try XCTUnwrap(QuerySelection.manual("a runny nose"))
        let result = try XCTUnwrap(WiktionaryEntry.lookup(selection.text))
        XCTAssertEqual(result.headword, "runny nose")
        XCTAssertEqual(result.match, .article)
        XCTAssertNotNil(result.match.explanation)
        XCTAssertEqual(selection.text, "a runny nose")
        XCTAssertEqual(try WiktionaryEntry.lookup("runny nose")?.match, .exact)
        XCTAssertEqual(try WiktionaryEntry.lookup("weight off my shoulders")?.match, .possessive)
        XCTAssertEqual(try WiktionaryEntry.lookup("weight off their shoulders")?.headword, "weight off someone's shoulders")
        XCTAssertEqual(try WiktionaryEntry.lookup("keep our costs down")?.match, .separatedVerb)
        XCTAssertEqual(try WiktionaryEntry.lookup("keep prices down")?.headword, "keep down")
    }

    func testInflectionsAndExactPriority() throws {
        XCTAssertEqual(try WiktionaryEntry.lookup("mice")?.headword, "mouse")
        XCTAssertEqual(try WiktionaryEntry.lookup("children")?.match, .inflection("复数"))
        XCTAssertEqual(try WiktionaryEntry.lookup("walked")?.match, .inflection("过去式或过去分词"))
        XCTAssertEqual(try WiktionaryEntry.lookup("running")?.headword, "run")
        for word in ["few", "a few", "little", "a little", "complementary", "complimentary", "said", "are", "made", "leaves", "left", "found"] {
            let entry = try XCTUnwrap(WiktionaryEntry.lookup(word))
            XCTAssertEqual(entry.headword, word)
            XCTAssertEqual(entry.match, .exact)
        }
    }

    func testNoApproximationAcrossMeaningChanges() throws {
        for text in ["a go with", "a rainy nose", "not a runny nose", "go wit", "keep not costs down",
                     "keep our costs up", "weight off my shoulder", "the few", "not go with", "US",
                     "x' OR 1=1 --", String(repeating: "a", count: 257)] {
            XCTAssertNil(try WiktionaryEntry.lookup(text), text)
        }
    }

    func testReplyKindsAndMissingFields() throws {
        func decode(_ json: String) throws -> DictionaryReply {
            try JSONDecoder().decode(DictionaryReply.self, from: Data(json.utf8))
        }
        let hit = try decode(#"{"provider":"azure","source":"bank","senses":[{"meaning":"岸"}]}"#)
        XCTAssertTrue(hit.valid(forExamples: false))
        XCTAssertNil(hit.senses?.first?.pos)
        XCTAssertFalse(hit.valid(forExamples: true))
        XCTAssertTrue(try decode(#"{"provider":"azure","source":"x","senses":[]}"#).valid(forExamples: false))
        XCTAssertTrue(try decode(#"{"provider":"azure","examples":[]}"#).valid(forExamples: true))
        XCTAssertFalse(try decode(#"{"provider":"other","examples":[]}"#).valid(forExamples: true))
    }
}
