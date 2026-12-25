#if !SWIFT_PACKAGE
import XCTest
@testable import M0Probe

@MainActor
private final class IMAScenario {
    typealias Object = [String: Any]
    let library = IMATarget(id: "library", name: "合成测试")
    let media = IMATarget(id: "media", name: "学习笔记")
    let batch = UUID()
    var receipt: IMAReceipt?
    var calls: [String] = []
    var text = ""
    var linked = false
    var lostResponse: String?
    var rejection: (String, Int)?
    var blockSave = false

    func writer() throws -> IMAWriter {
        let api = try IMAClient(account: "test", key: "fixture", transport: { request in
            try self.reply(request)
        })
        return IMAWriter(client: api, read: { self.receipt }, save: { record in
            if self.blockSave { throw IMAError.storage }
            self.receipt = record
        })
    }

    func submit(append: Bool = false) async throws {
        try await writer().submit(snapshot: batch, library: library, title: media.name,
                                  media: append ? media : nil, note: append ? "note" : nil,
                                  body: "单词　hello\n例句　Hello! 😀")
    }

    func resume(add: Bool = false) async throws {
        let marker = try XCTUnwrap(receipt?.marker)
        try await writer().resume(marker: marker, allowAdd: add)
    }

    private func reply(_ request: URLRequest) throws -> (Data, Int) {
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host, "ima.qq.com")
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "ima-openapi-clientid"), "test")
        XCTAssertEqual(request.value(forHTTPHeaderField: "ima-openapi-apikey"), "fixture")
        let route = url.lastPathComponent
        calls.append(route)
        let args = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? Object)
        var data: Object = [:]
        if let rejection, rejection.0 == route {
            return (try JSONSerialization.data(withJSONObject: ["code": rejection.1]), 200)
        }
        switch route {
        case "get_addable_knowledge_base_list":
            if args["cursor"] as? String == "" {
                data = ["is_end": false, "next_cursor": "page2", "addable_knowledge_base_list": []]
            } else {
                XCTAssertEqual(args["cursor"] as? String, "page2")
                data = ["is_end": true, "addable_knowledge_base_list": [["id": library.id, "name": library.name]]]
            }
        case "get_knowledge_list":
            XCTAssertEqual(args["knowledge_base_id"] as? String, library.id)
            if args["folder_id"] == nil {
                data = ["knowledge_list": [["folder_id": "nested"]], "is_end": true]
                break
            }
            XCTAssertEqual(args["folder_id"] as? String, "nested")
            let rows = linked ? [["media_id": media.id, "title": media.name]] : []
            data = ["knowledge_list": rows, "is_end": true]
        case "get_media_info":
            XCTAssertEqual(args["media_id"] as? String, media.id)
            data = ["media_type": 11, "notebook_ext_info": ["notebook_id": "note"]]
        case "get_doc_content":
            XCTAssertEqual(args["note_id"] as? String, "note")
            XCTAssertEqual(args["target_content_format"] as? Int, 0)
            data = ["content": text]
        case "search_note":
            data = ["search_note_infos": [["note_book_info": ["note_id": "note"]]], "is_end": true]
        case "import_doc", "append_doc":
            XCTAssertEqual(receipt?.phase, route == "import_doc" ? .importing : .appending)
            XCTAssertEqual(args["content_format"] as? Int, 1)
            XCTAssertEqual(args["note_id"] as? String, route == "import_doc" ? nil : "note")
            let content = try XCTUnwrap(args["content"] as? String)
            let plain = content.replacingOccurrences(of: "\n    ", with: "\n")
            if route == "import_doc" {
                XCTAssertTrue(plain.hasPrefix("# " + media.name))
                text = String(plain.dropFirst(2))
            } else {
                text += plain
            }
            data = ["note_id": "note"]
        case "add_knowledge":
            XCTAssertEqual(receipt?.phase, .adding)
            XCTAssertEqual(args["knowledge_base_id"] as? String, library.id)
            XCTAssertEqual(args["media_type"] as? Int, 11)
            XCTAssertEqual((args["note_info"] as? Object)?["content_id"] as? String, "note")
            linked = true
            data = ["media_id": media.id]
        default:
            XCTFail("Unexpected endpoint")
            throw IMAError.invalid
        }
        if lostResponse == route { throw URLError(.timedOut) }
        return (try JSONSerialization.data(withJSONObject: ["code": 0, "data": data]), 200)
    }
}

final class IMAIntegrationTests: XCTestCase {
    @MainActor
    func testCreateAndPreventRepeatedSubmit() async throws {
        let scenario = IMAScenario()
        try await scenario.submit()
        XCTAssertEqual(scenario.receipt?.phase, .verified)
        do { try await scenario.submit(); XCTFail() } catch IMAError.duplicate {}
        XCTAssertEqual(scenario.calls.filter { $0 == "import_doc" }.count, 1)
        XCTAssertEqual(scenario.calls.filter { $0 == "add_knowledge" }.count, 1)
    }

    @MainActor
    func testSingleLineReadbackRequiresExactContentAndOldPrefix() async throws {
        let scenario = IMAScenario()
        scenario.linked = true
        scenario.text = "旧正文\n第二行"
        let previous = scenario.text
        try await scenario.submit(append: true)
        let receipt = try XCTUnwrap(scenario.receipt)
        let body = "单词　hello例句　Hello! 😀"
        let prefix = previous + receipt.marker
        XCTAssertNoThrow(try receipt.check(prefix + body))
        XCTAssertThrowsError(try receipt.check(prefix + body.replacingOccurrences(of: "　", with: "")))
        XCTAssertThrowsError(try receipt.check(prefix + "单词　hell例句　Hello! 😀"))
        XCTAssertThrowsError(try receipt.check(prefix + body + receipt.marker))
        XCTAssertThrowsError(try receipt.check("旧正文第二行" + receipt.marker + body))
    }

    @MainActor
    func testLostImportReplySearchesBeforeExplicitAdd() async throws {
        let scenario = IMAScenario()
        scenario.lostResponse = "import_doc"
        do { try await scenario.submit(); XCTFail() } catch is URLError {}
        do { try await scenario.submit(); XCTFail() } catch IMAError.uncertain {}
        do { try await scenario.resume(); XCTFail() } catch IMAError.uncertain {}
        XCTAssertEqual(scenario.receipt?.phase, .readyToAdd)
        XCTAssertFalse(scenario.linked)
        try await scenario.resume(add: true)
        XCTAssertEqual(scenario.receipt?.phase, .verified)
        XCTAssertEqual(scenario.calls.filter { $0 == "import_doc" }.count, 1)
    }

    @MainActor
    func testLostAddReplyDoesNotAddTwice() async throws {
        let scenario = IMAScenario()
        scenario.lostResponse = "add_knowledge"
        do { try await scenario.submit(); XCTFail() } catch is URLError {}
        XCTAssertEqual(scenario.receipt?.phase, .adding)
        try await scenario.resume(add: true)
        XCTAssertEqual(scenario.receipt?.phase, .verified)
        XCTAssertEqual(scenario.calls.filter { $0 == "add_knowledge" }.count, 1)
    }

    @MainActor
    func testAppendRetainsOldTextAndRejectsChangedOrRepeatedBody() async throws {
        let scenario = IMAScenario()
        scenario.linked = true
        scenario.text = "旧正文\n第二行"
        scenario.lostResponse = "append_doc"
        do { try await scenario.submit(append: true); XCTFail() } catch is URLError {}
        let content = scenario.text
        XCTAssertTrue(content.hasPrefix("旧正文\n第二行"))
        for invalid in [content + content, String(content.dropFirst()), String(content.dropLast(5))] {
            scenario.text = invalid
            do { try await scenario.resume(); XCTFail() } catch IMAError.uncertain {}
        }
        scenario.text = content
        try await scenario.resume()
        XCTAssertEqual(scenario.receipt?.phase, .verified)
        XCTAssertEqual(scenario.calls.filter { $0 == "append_doc" }.count, 1)
        XCTAssertFalse(scenario.calls.contains("import_doc"))
        XCTAssertFalse(scenario.calls.contains("add_knowledge"))
    }

    @MainActor
    func testRefusalAndLocalFailureDoNotBlindlySend() async throws {
        let scenario = IMAScenario()
        scenario.blockSave = true
        do { try await scenario.submit(); XCTFail() } catch IMAError.storage {}
        XCTAssertFalse(scenario.calls.contains("import_doc"))
        scenario.blockSave = false
        scenario.rejection = ("get_addable_knowledge_base_list", 20004)
        do { try await scenario.submit(); XCTFail() } catch IMAError.rejected(20004) {}
        XCTAssertFalse(scenario.calls.contains("import_doc"))
        scenario.rejection = ("import_doc", 210009)
        do { try await scenario.submit(); XCTFail() } catch IMAError.rejected(210009) {}
        XCTAssertNil(scenario.receipt)
        scenario.rejection = ("add_knowledge", 110030)
        do { try await scenario.submit(); XCTFail() } catch IMAError.rejected(110030) {}
        XCTAssertEqual(scenario.receipt?.phase, .readyToAdd)
        scenario.rejection = nil
        try await scenario.resume(add: true)
        XCTAssertEqual(scenario.receipt?.phase, .verified)
    }
}
#endif
