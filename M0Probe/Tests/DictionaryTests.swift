import XCTest
#if SWIFT_PACKAGE
@testable import M0ProbeCore
#else
@testable import M0Probe
#endif

final class DictionaryTests: XCTestCase {
    func testPackAndWholeSelection() throws {
        let entries = try XCTUnwrap(WiktionaryEntry.entries)
        XCTAssertTrue(entries.values.allSatisfy { !$0.senses.isEmpty && $0.revision > 0 && $0.url != nil })
        XCTAssertEqual(WiktionaryEntry.lookup(" Complimentary ")?.usIPA, "/ˌkɑmplɪˈmɛnt(ə)ɹi/")
        XCTAssertNotNil(WiktionaryEntry.lookup("GO\nWITH"))
        XCTAssertNil(WiktionaryEntry.lookup("keep our costs down"))
        XCTAssertNil(WiktionaryEntry.lookup("a runny nose"))
        XCTAssertNil(WiktionaryEntry.lookup("come down with")?.usIPA)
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
