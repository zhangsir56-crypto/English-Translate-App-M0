#if !SWIFT_PACKAGE
import XCTest
import AVFoundation
import SwiftData
import UIKit
import PDFKit
import CryptoKit
@testable import M0Probe

final class LessonTests: XCTestCase {
    @MainActor
    func testSignedRecordingPackRejectsDamageAndOlderVersions() throws {
        let key = Curve25519.Signing.PrivateKey()
        let publicKey = key.publicKey.rawRepresentation
        let url = try XCTUnwrap(QueryAudio.recording("work"))
        let audio = try Data(contentsOf: url)
        let digest = SHA256.hash(data: audio).map { String(format: "%02x", $0) }.joined()
        func signed(_ word: String = "book", hash: String) throws -> Data {
            let entry: [String: Any] = ["word": word, "author": "Fixture", "embedded": [String](),
                "codec": "aac", "license": "CC BY-SA 3.0", "size": audio.count, "sha256": hash,
                "source": "https://commons.wikimedia.org/wiki/File:En-us-\(word).ogg"]
            let json = try JSONSerialization.data(withJSONObject: ["version": 2, "entries": [entry]])
            var body = Data("USA1".utf8)
            var length = UInt32(json.count).bigEndian
            withUnsafeBytes(of: &length) { body.append(contentsOf: $0) }
            body.append(json)
            body.append(audio)
            return try key.signature(for: body) + body
        }
        let data = try signed(hash: digest)
        let pack = try USRecordingPack(data: data, publicKey: publicKey)
        XCTAssertEqual(pack.audio("book"), audio)
        XCTAssertNil(pack.audio("books"))
        var corrupt = data
        corrupt[0] ^= 1
        XCTAssertThrowsError(try USRecordingPack(data: corrupt, publicKey: publicKey))
        XCTAssertThrowsError(try USRecordingPack(data: Data(data.dropLast()), publicKey: publicKey))
        XCTAssertThrowsError(try USRecordingPack(data: signed("../book", hash: digest), publicKey: publicKey))
        XCTAssertThrowsError(try USRecordingPack(data: signed(hash: "bad"), publicKey: publicKey))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = dir.appendingPathComponent("audio.uspack")
        try pack.install(at: target, replacing: 1)
        XCTAssertThrowsError(try pack.install(at: target, replacing: 2))
        XCTAssertThrowsError(try pack.install(at: target, replacing: 3))
        XCTAssertEqual(try Data(contentsOf: target), data)
    }

    @MainActor
    func testWholePhraseRecording() throws {
        for (text, key) in [("“FIGURE\n  out!”", "figure out"), ("Don’t", "don't"),
                            ("'I’m'", "i'm"), ("part‑time", "part-time"), ("work.", "work"),
                            ("a world of", "a world of"), ("ice cream", "ice cream")] {
            let match = try XCTUnwrap(QueryAudio.match(text), text)
            XCTAssertFalse(match.related)
            XCTAssertEqual(match.word, key)
            let url = try XCTUnwrap(match.url)
            XCTAssertEqual(url.lastPathComponent, key + ".m4a")
            XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: url).duration, 0.25)
            XCTAssertEqual(match.credit.source, QueryAudio.credit(key)?.source)
        }
        for (text, key) in [("An ice cream.", "ice cream"), ("the ICE\nCREAM", "ice cream"),
                            ("a phone number", "phone number")] {
            let match = try XCTUnwrap(QueryAudio.match(text), text)
            XCTAssertTrue(match.related)
            XCTAssertEqual(match.word, key)
            XCTAssertEqual(match.url, QueryAudio.recording(key))
            XCTAssertEqual(QueryAudio.credit(text)?.source, QueryAudio.credit(key)?.source)
        }
        for text in ["figure it out", "an apple", "the figure out", "the a cappella", "ice, cream",
                     "no ice cream", "ice creams", "the ice cream truck", "ice-cream",
                     "ice/cream", "ice..cream", "../ice cream", "work'", "a part-time"] {
            XCTAssertNil(QueryAudio.match(text), text)
        }
    }

    @MainActor
    func testExplicitHumanReadings() throws {
        for (text, first, second) in [("Close!", "形容词 · 靠近的", "动词 · 关闭"), ("object", "名词 · 物体", "动词 · 反对"),
                                      ("WIND", "名词 · 风", "动词 · 缠绕"), ("the", "弱读", "重读")] {
            let main = try XCTUnwrap(QueryAudio.match(text))
            let other = try XCTUnwrap(QueryAudio.alternate(for: main))
            XCTAssertEqual(main.word, other.word)
            XCTAssertEqual(main.credit.readingLabel, first)
            XCTAssertEqual(other.credit.readingLabel, second)
            XCTAssertNotEqual(main.credit.source, other.credit.source)
            XCTAssertNotEqual(main.url, other.url)
            XCTAssertNil(QueryAudio.alternate(for: other))
            XCTAssertEqual(QueryAudio.match(text)?.url, main.url)
            for match in [main, other] {
                let url = try XCTUnwrap(match.url)
                XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: url).duration, 0.25)
            }
        }
        for (word, label) in [("record", "名词 · 记录"), ("live", "动词 · 生活"), ("sow", "名词 · 母猪"),
                              ("coffee", "多读音示例")] {
            let match = try XCTUnwrap(QueryAudio.match(word))
            XCTAssertEqual(match.credit.readingLabel, label)
            if word == "record" || word == "live" {
                XCTAssertEqual(QueryAudio.alternate(for: match)?.credit.reading, word == "record" ? "verb" : "adj")
            } else {
                XCTAssertNil(QueryAudio.alternate(for: match))
            }
        }
        for text in ["work", "complimentary", "the ice cream"] {
            let match = try XCTUnwrap(QueryAudio.match(text))
            XCTAssertNil(QueryAudio.alternate(for: match))
        }
        XCTAssertNil(QueryAudio.match("wind@2"))
        XCTAssertFalse(QueryAudio.builtInWords.contains("wind@2"))
    }

    @MainActor
    func testNoSubstitutionForUnavailableContextReading() throws {
        let noun = try XCTUnwrap(QueryAudio.match("record"))
        let guide = try XCTUnwrap(ReadingGuide.recommendation(word: "record", before: "will", after: "the show"))
        XCTAssertNotEqual(noun.credit.reading, guide.kind)
        XCTAssertEqual(QueryAudio.alternate(for: noun)?.credit.reading, guide.kind)
        let present = try XCTUnwrap(QueryAudio.match("read"))
        XCTAssertEqual(present.credit.reading, "present")
        XCTAssertNil(QueryAudio.alternate(for: present))
        let past = try XCTUnwrap(ReadingGuide.recommendation(word: "read", before: "I", after: "it yesterday."))
        XCTAssertNotEqual(present.credit.reading, past.kind)
        let wind = try XCTUnwrap(QueryAudio.match("wind"))
        XCTAssertEqual(QueryAudio.alternate(for: wind)?.credit.reading, "turn")
    }

    @MainActor
    func testPreferredSpeakerIsTheOnlyChoice() throws {
        for text in ["Happy!", "DOG", "one", "teens", "irony"] {
            let main = try XCTUnwrap(QueryAudio.match(text))
            XCTAssertNil(QueryAudio.alternate(for: main))
            XCTAssertNil(QueryAudio.match(main.word + "@2"))
            XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: XCTUnwrap(main.url)).duration, 0.25)
        }
    }

    @MainActor
    func testOfflineRecordingPackAndCredits() throws {
        let indexURL = try XCTUnwrap(Bundle.main.url(forResource: "index", withExtension: "json",
                                                     subdirectory: "USRecordings"))
        let index = try JSONDecoder().decode([String: QueryAudio.Credit].self, from: Data(contentsOf: indexURL))
        let manifest = try Data(contentsOf: indexURL.deletingLastPathComponent().appendingPathComponent("manifest.json"))
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: manifest) as? [String: Any])
        XCTAssertEqual(index.count, try XCTUnwrap(fields["count"] as? Int))
        XCTAssertGreaterThanOrEqual(index.count, 3601)
        XCTAssertLessThanOrEqual(QueryAudio.bundledCount, 5000)
        for word in ["apple", "book", "home", "water", "friend", "brilliant", "ADHD"] {
            let local = try XCTUnwrap(QueryAudio.recording(word))
            XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: local).duration, 0)
        }
        for word in index.keys {
            let alternate = word.hasSuffix("@2")
            let head = alternate ? String(word.dropLast(2)) : word
            let primary = try XCTUnwrap(QueryAudio.match(head))
            let resolved = alternate ? QueryAudio.alternate(for: primary) : primary
            let match = try XCTUnwrap(resolved)
            XCTAssertEqual(match.url?.lastPathComponent, (index[word]?.asset ?? word) + ".m4a")
            XCTAssertEqual(match.credit.source, index[word]?.source)
            XCTAssertEqual(match.credit.source.host, "commons.wikimedia.org")
            XCTAssertTrue(match.credit.source.path.hasPrefix("/wiki/File:"))
        }
        if fields["assets"] != nil {
            for (first, second) in [("mail", "male"), ("sail", "sale")] {
                let a = try XCTUnwrap(QueryAudio.match(first))
                let b = try XCTUnwrap(QueryAudio.match(second))
                XCTAssertEqual(a.url, b.url)
                XCTAssertNotEqual(a.credit.source, b.credit.source)
            }
        }
        let work = try XCTUnwrap(QueryAudio.recording(" WORK\n"))
        XCTAssertEqual(work.lastPathComponent, "work.m4a")
        XCTAssertEqual(QueryAudio.credit("work")?.author, "Dvortygirl")
        XCTAssertEqual(QueryAudio.credit("algorithm")?.license, "CC0")
        XCTAssertEqual(QueryAudio.credit("magazine")?.embedded, ["Creative Commons BY"])
        for word in ["", "a work", "works", "../work", "potassium", "lead", "resume"] {
            XCTAssertNil(QueryAudio.recording(word))
            XCTAssertNil(QueryAudio.credit(word))
        }
        let audio = QueryAudio()
        for (word, duration) in [("thumb", 0.546), ("interruption", 0.731), ("subtle", 1.660)] {
            let player = try AVAudioPlayer(contentsOf: XCTUnwrap(QueryAudio.recording(word)))
            XCTAssertEqual(player.duration, duration + 0.25, accuracy: 0.04)
            for rate in PlaybackRateMenu.supportedRates {
                audio.rate = rate
                audio.configure(player)
                XCTAssertEqual(player.rate, rate, accuracy: 0.001)
            }
        }
    }

    @MainActor
    func testBundledAmericanAudioAndRates() throws {
        let url = try XCTUnwrap(QueryAudio.recording(" Complimentary "))
        XCTAssertNil(QueryAudio.recording("complementary"))
        XCTAssertNil(QueryAudio.recording("a complimentary gift"))
        let player = try AVAudioPlayer(contentsOf: url)
        XCTAssertEqual(player.duration, 1.5, accuracy: 0.01)
        let audio = QueryAudio()
        XCTAssertEqual(audio.rate, 1)
        for rate in PlaybackRateMenu.supportedRates {
            audio.rate = rate
            audio.configure(player)
            XCTAssertTrue(player.enableRate)
            XCTAssertEqual(player.rate, rate, accuracy: 0.001)
        }
    }

    @MainActor
    func testSpeechSelectionLimitsAndStop() {
        XCTAssertTrue(QueryAudio.accepts("keep our costs down"))
        XCTAssertTrue(QueryAudio.accepts("I’m ready!"))
        XCTAssertTrue(QueryAudio.accepts(String(repeating: "a", count: 100)))
        for invalid in ["", "123", "<voice>", String(repeating: "a", count: 101)] {
            XCTAssertFalse(QueryAudio.accepts(invalid))
        }
        let audio = QueryAudio()
        audio.toggle(.human, text: "complimentary")
        XCTAssertEqual(audio.active, .human)
        audio.toggle(.human, text: "complimentary")
        XCTAssertNil(audio.active)
    }

    @MainActor
    func testSpeechSendsOnlySelectionAndChecksWAV() async throws {
        let fixture = try Data(contentsOf: XCTUnwrap(QueryAudio.recording("complimentary")))
        var status = 200
        var body = fixture
        let client = CloudTranscription(uploads: RetryUploads(), requestData: { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.path, "/v1/pronunciation")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            let fields = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
            XCTAssertEqual(fields, ["text": "complimentary"])
            return (body, try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                                        headerFields: ["Content-Type": "audio/wav"])))
        }, readCredential: { "fixture" })
        let data = try await client.pronunciation("complimentary")
        XCTAssertEqual(data, fixture)
        body = Data("not audio".utf8)
        for (code, expected) in [(200, CloudTranscription.SpeechFailure.invalid), (409, .quota),
                                 (429, .busy), (502, .upstream), (503, .disabled)] {
            status = code
            do {
                _ = try await client.pronunciation("complimentary")
                XCTFail("Expected speech failure")
            } catch let error as CloudTranscription.SpeechFailure {
                XCTAssertEqual(error, expected)
            }
        }
    }

    @MainActor
    func testDictionaryUsesOnlySelectedTextAndExplicitExamplePair() async throws {
        var bodies: [[String: String]] = []
        let client = CloudTranscription(uploads: RetryUploads(), requestData: { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.path, "/v1/dictionary")
            XCTAssertEqual(request.httpMethod, "POST")
            let fields = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
            bodies.append(fields)
            let lookup = #"{"provider":"azure","source":"bank","senses":[{"meaning":"银行","target":"银行"}]}"#
            let example = #"{"provider":"azure","examples":[{"source":"A bank.","target":"一家银行。"}]}"#
            let data = Data((fields["translation"] == nil ? lookup : example).utf8)
            return (data, try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
        }, readCredential: { "fixture" })
        let reply = try await client.dictionary("Bank")
        XCTAssertEqual(bodies, [["text": "Bank"]])
        let source = try XCTUnwrap(reply.source)
        let target = try XCTUnwrap(reply.senses?.first?.target)
        let examples = try await client.dictionary(source, translation: target)
        XCTAssertEqual(bodies, [["text": "Bank"], ["text": "bank", "translation": "银行"]])
        XCTAssertEqual(examples.examples?.first?.target, "一家银行。")
    }

    @MainActor
    func testDictionaryLimitsDoNotBlockLocalEntryOrRetry() async throws {
        var count = 0
        let client = CloudTranscription(uploads: RetryUploads(), requestData: { request in
            count += 1
            let url = try XCTUnwrap(request.url)
            return (Data(), try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 409, httpVersion: nil, headerFields: nil)))
        }, readCredential: { "fixture" })
        do {
            _ = try await client.dictionary(String(repeating: "a", count: 101))
            XCTFail("Overlong input was sent")
        } catch CloudTranscription.SelectionFailure.tooLong {}
        XCTAssertEqual(count, 0)
        do {
            _ = try await client.dictionary("bank")
            XCTFail("Quota error was ignored")
        } catch CloudTranscription.Failure.translationQuota {}
        XCTAssertEqual(count, 1)
        XCTAssertNotNil(try WiktionaryEntry.lookup("bank"))
    }

    @MainActor
    func testSelectionTranslationCoalescesAndSeparatesContexts() async throws {
        var count = 0
        let client = CloudTranscription(uploads: RetryUploads(), requestData: { request in
            count += 1
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.path, "/v1/selection-translations")
            XCTAssertEqual(request.httpMethod, "POST")
            let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
            XCTAssertEqual(body["text"], "bank")
            let provider = try XCTUnwrap(body["provider"])
            let text = body["before"]?.contains("river") == true ? "河岸" : "银行"
            let reply = try JSONEncoder().encode(["provider": provider, "translation": text,
                                                  "mode": text == "河岸" ? "context" : "direct"])
            try await Task.sleep(for: .milliseconds(30))
            return (reply, try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
        }, readCredential: { "fixture" })
        let line = "On the river bank."
        let bank = try XCTUnwrap(QuerySelection.pdf(line, range: (line as NSString).range(of: "bank"),
                                                   lessonID: UUID(), fingerprint: "a", pageIndex: 0, reliableOrder: true))
        async let a = client.translateSelection(bank, provider: "azure")
        async let b = client.translateSelection(bank, provider: "azure")
        let pair = try await (a, b)
        XCTAssertEqual(pair.0.translation, "河岸")
        XCTAssertEqual(pair.0.methodLabel, "上下文翻译")
        XCTAssertEqual(pair.1.translation, "河岸")
        _ = try await client.translateSelection(bank, provider: "azure")
        XCTAssertEqual(count, 1)
        let manual = try XCTUnwrap(QuerySelection.manual("bank"))
        let other = try await client.translateSelection(manual, provider: "azure")
        XCTAssertEqual(other.translation, "银行")
        XCTAssertEqual(other.methodLabel, "选区直译")
        _ = try await client.translateSelection(manual, provider: "youdao")
        _ = try await client.translateSelection(manual, provider: "youdao")
        XCTAssertEqual(count, 4)
    }

    @MainActor
    func testSelectionFallbackLabelAndLegacyReply() throws {
        let data = Data(#"{"provider":"azure","translation":"银行","mode":"fallback"}"#.utf8)
        let answer = try JSONDecoder().decode(CloudTranscription.SelectionResult.self, from: data)
        XCTAssertEqual(answer.methodLabel, "选区直译（上下文提取失败）")
        let legacy = Data(#"{"provider":"azure","translation":"银行"}"#.utf8)
        let old = try JSONDecoder().decode(CloudTranscription.SelectionResult.self, from: legacy)
        XCTAssertEqual(old.methodLabel, "翻译方式未提供")
    }

    @MainActor
    func testSelectionTranslationRejectsWrongSourceAndDoesNotRetry() async throws {
        var count = 0
        let client = CloudTranscription(uploads: RetryUploads(), requestData: { request in
            count += 1
            let url = try XCTUnwrap(request.url)
            let data = Data(#"{"provider":"youdao","translation":"银行"}"#.utf8)
            return (data, try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
        }, readCredential: { "fixture" })
        do {
            _ = try await client.translateSelection(XCTUnwrap(QuerySelection.manual("bank")), provider: "azure")
            XCTFail("Unexpected provider was displayed")
        } catch CloudTranscription.SelectionFailure.missing {}
        XCTAssertEqual(count, 1)
    }

    @MainActor
    func testManualTranscriptionRetryChoosesOneProviderAndRecoversOriginalTask() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let configuration = ModelConfiguration(url: folder.appendingPathComponent("retry.store"))
        try FileManager.default.createDirectory(at: LessonFiles.directory, withIntermediateDirectories: true)
        let file = LessonFiles.url(UUID().uuidString + ".mp3")
        try Data("offline audio fixture".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let fingerprint = try LessonFiles.fingerprint(file)
        let taskID = String(repeating: "a", count: 32)
        let path = "/v1/tasks/\(taskID)"
        let fakeToken = String(repeating: "x", count: 43)
        let interrupted = Data(#"{"state":"interrupted","retry":{"number":0,"durationMs":7000,"azureUsedMs":19000,"azureQuotaMs":25000,"youdaoEnabled":true}}"#.utf8)
        var status = interrupted
        var queriedPaths: [String] = []
        let uploads = RetryUploads()

        func makeClient() -> CloudTranscription {
            CloudTranscription(uploads: uploads, requestData: { request in
                let url = try XCTUnwrap(request.url)
                queriedPaths.append(url.path)
                XCTAssertEqual(request.httpMethod, "GET")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer " + fakeToken)
                let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                return (status, response)
            }, readCredential: { fakeToken })
        }

        do {
            let store = try ModelContainer(for: Lesson.self, configurations: configuration)
            let lesson = Lesson(title: "Retry fixture")
            lesson.mediaPath = file.lastPathComponent
            lesson.mediaFingerprint = fingerprint
            lesson.duration = 7
            lesson.cloudMediaSHA256 = fingerprint
            lesson.cloudTaskID = taskID
            lesson.cloudBilingual = true
            store.mainContext.insert(lesson)
            try store.mainContext.save()
            let client = makeClient()

            await client.refresh(lesson, in: store.mainContext)
            let offer = try XCTUnwrap(client.retryOffers[lesson.id])
            XCTAssertEqual((offer.durationMs), 7000)
            XCTAssertEqual(offer.azureUsedMs, 19000)
            XCTAssertEqual(offer.azureQuotaMs, 25000)
            XCTAssertTrue(offer.youdaoEnabled)
            XCTAssertTrue(uploads.requests.isEmpty)

            try client.restart(lesson, in: store.mainContext, offer: offer, provider: .azure)
            XCTAssertThrowsError(try client.restart(lesson, in: store.mainContext, offer: offer, provider: .youdao))
            XCTAssertEqual(uploads.requests.count, 1)
            uploads.responseStatus = 409
            await client.refresh(lesson, in: store.mainContext)
            XCTAssertEqual(client.messages[lesson.id], "本月转写额度不足。")

            let rejected = try XCTUnwrap(client.retryOffers[lesson.id])
            try client.restart(lesson, in: store.mainContext, offer: rejected, provider: .youdao)
            XCTAssertEqual(uploads.requests.map { $0.url?.path }, [path + "/retry", path + "/retry"])
            XCTAssertEqual(uploads.requests.map { $0.value(forHTTPHeaderField: "X-Retry-Provider") }, ["azure", "youdao"])
            for request in uploads.requests {
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-Retry-Number"), "0")
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-Media-SHA256"), fingerprint)
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-Subtitle-Language"), "en-zh")
            }
        }

        status = Data(#"{"state":"polling","provider":"youdao"}"#.utf8)
        let store = try ModelContainer(for: Lesson.self, configurations: configuration)
        let reopened = try XCTUnwrap(store.mainContext.fetch(FetchDescriptor<Lesson>()).first)
        let client = makeClient()
        await client.refresh(reopened, in: store.mainContext)
        XCTAssertEqual(client.messages[reopened.id], "有道整集转写中")
        XCTAssertNil(client.retryOffers[reopened.id])
        XCTAssertEqual(reopened.cloudTaskID, taskID)
        XCTAssertEqual(queriedPaths, [path, path, path])
        XCTAssertEqual(uploads.requests.count, 2)
    }

    @MainActor
    func testCourseSurvivesReopeningStoreWithProgressAndPDFPage() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = ModelConfiguration(url: directory.appendingPathComponent("test.store"))
        let id: UUID
        let transcript = Data(#"{"mediaSHA256":"abc","captions":[{"text":"First.","startMs":1470,"endMs":3510}]}"#.utf8)
        do {
            let container = try ModelContainer(for: Lesson.self, configurations: configuration)
            let lesson = Lesson(title: "课程一")
            lesson.mediaPath = "sample.mp3"
            lesson.mediaFingerprint = "abc"
            lesson.duration = 985
            lesson.transcriptData = transcript
            lesson.cloudMediaSHA256 = "abc"
            lesson.cloudTaskID = String(repeating: "a", count: 32)
            lesson.lastCloudTaskID = String(repeating: "b", count: 32)
            lesson.cloudReceiptSHA256 = SHA256.hash(data: transcript).map { String(format: "%02x", $0) }.joined()
            lesson.position = 915
            lesson.pdfPage = 7
            id = lesson.id
            container.mainContext.insert(lesson)
            try container.mainContext.save()
        }
        let reopened = try ModelContainer(for: Lesson.self, configurations: configuration)
        let lesson = try XCTUnwrap(reopened.mainContext.fetch(FetchDescriptor<Lesson>()).first)
        XCTAssertEqual(lesson.id, id)
        XCTAssertEqual(lesson.title, "课程一")
        XCTAssertEqual(lesson.position, 915)
        XCTAssertEqual(lesson.pdfPage, 7)
        XCTAssertEqual(lesson.mediaPath, "sample.mp3")
        XCTAssertEqual(lesson.transcriptData, transcript)
        XCTAssertEqual(lesson.cloudMediaSHA256, "abc")
        XCTAssertEqual(lesson.cloudTaskID, String(repeating: "a", count: 32))
        XCTAssertEqual(lesson.lastCloudTaskID, String(repeating: "b", count: 32))
        let digest = try XCTUnwrap(lesson.cloudReceiptSHA256)
        XCTAssertEqual(try CloudTranscription.validateResult(
            transcript, digest: digest, fingerprint: "abc", duration: lesson.duration
        ), digest)
        XCTAssertThrowsError(try CloudTranscription.validateResult(
            transcript, digest: digest, fingerprint: "wrong", duration: lesson.duration
        ))
        XCTAssertThrowsError(try CloudTranscription.validateResult(
            transcript, digest: "wrong", fingerprint: "abc", duration: lesson.duration
        ))
        XCTAssertEqual(try SavedTranscript.decode(transcript, fingerprint: "abc", duration: lesson.duration).first?.start, 1.47)
    }

    @MainActor
    func testNotificationFindsOnlyAnExistingMatchingCourse() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let store = try ModelContainer(for: Lesson.self, configurations: config)
        let lesson = Lesson(title: "现有课程")
        let task = String(repeating: "a", count: 32)
        let fingerprint = String(repeating: "b", count: 64)
        let payload = ["taskId": task, "mediaSHA256": fingerprint]
        let route = try XCTUnwrap(TranscriptionNotificationRoute(payload: payload))
        XCTAssertNil(TranscriptionNotificationRoute(payload: ["taskId": "invalid", "mediaSHA256": fingerprint]))
        store.mainContext.insert(lesson)
        lesson.mediaFingerprint = fingerprint
        try store.mainContext.save()

        XCTAssertFalse(route.matches(lesson))
        lesson.cloudMediaSHA256 = fingerprint
        XCTAssertTrue(route.matches(lesson))
        lesson.cloudTaskID = String(repeating: "c", count: 32)
        XCTAssertFalse(route.matches(lesson))
        lesson.lastCloudTaskID = task
        lesson.cloudTaskID = nil
        lesson.cloudMediaSHA256 = nil
        XCTAssertTrue(route.matches(lesson))
        store.mainContext.delete(lesson)
        try store.mainContext.save()
        XCTAssertFalse(route.matches(lesson))
    }

    @MainActor
    func testExistingTaskSkipsUploadAndPausesUntilResumed() async throws {
        let store = try ModelContainer(for: Lesson.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let fingerprint = String(repeating: "f", count: 64)
        let id = String(repeating: "a", count: 32)
        let uploads = RetryUploads()
        for state in ["unknown", "quota_review", "delivered", "expired", "running"] {
            let lesson = Lesson(title: state)
            lesson.mediaFingerprint = fingerprint
            store.mainContext.insert(lesson)
            try store.mainContext.save()
            let client = CloudTranscription(uploads: uploads, requestData: { request in
                let url = try XCTUnwrap(request.url)
                let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                let body = url.path == "/v1/tasks/by-media/\(fingerprint)" ? ["taskId": id] : ["state": state]
                return (try JSONEncoder().encode(body), response)
            }, readCredential: { "mock" })
            try await client.start(lesson, in: store.mainContext, bilingual: true)
            XCTAssertEqual(lesson.cloudTaskID, id)
            await client.refresh(lesson, in: store.mainContext)
            XCTAssertEqual(client.shouldPoll(lesson), state == "running")
            client.resumePolling(for: lesson)
            XCTAssertTrue(client.shouldPoll(lesson))
        }
        XCTAssertTrue(uploads.requests.isEmpty)
    }

    @MainActor
    func testOnlyExplicitMissingTaskStartsUpload() async throws {
        let store = try ModelContainer(for: Lesson.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let lesson = Lesson(title: "Preflight")
        let name = UUID().uuidString + ".mp3"
        let file = LessonFiles.url(name)
        try FileManager.default.createDirectory(at: LessonFiles.directory, withIntermediateDirectories: true)
        try Data("sample".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        lesson.mediaPath = name
        lesson.mediaFingerprint = try LessonFiles.fingerprint(file)
        lesson.duration = 5
        store.mainContext.insert(lesson)
        try store.mainContext.save()
        let uploads = RetryUploads()
        for reason in ["not_found", "media_task_not_found"] {
            let client = CloudTranscription(uploads: uploads, requestData: { request in
                let url = try XCTUnwrap(request.url)
                let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil))
                return (try JSONEncoder().encode(["error": reason]), response)
            }, readCredential: { "mock" })
            do {
                try await client.start(lesson, in: store.mainContext, bilingual: false)
                XCTAssertEqual(reason, "media_task_not_found")
            } catch CloudTranscription.Failure.invalidReply {
                XCTAssertEqual(reason, "not_found")
                XCTAssertTrue(uploads.requests.isEmpty)
            }
        }
        XCTAssertEqual(uploads.requests.count, 1)
    }

    func testRecoveryKeepsReferencedFilesAndRemovesOrphans() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let kept = directory.appendingPathComponent("saved.mp3")
        let orphan = directory.appendingPathComponent("interrupted.mp4")
        let importing = directory.appendingPathComponent(LessonFiles.importPrefix + "new.mp3")
        try Data("active".utf8).write(to: importing)
        try Data("keep".utf8).write(to: kept)
        try Data("orphan".utf8).write(to: orphan)
        try LessonFiles.removeUnreferenced(in: directory, keeping: ["saved.mp3"])
        XCTAssertEqual(try Data(contentsOf: kept), Data("keep".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
        XCTAssertEqual(try Data(contentsOf: importing), Data("active".utf8))
    }

    @MainActor
    func testCloudRefreshDeduplicatesConcurrentRequestsForSameLesson() async throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let store = try ModelContainer(for: Lesson.self, configurations: config)
        let lesson = Lesson(title: "Concurrent poll")
        let fingerprint = String(repeating: "f", count: 64)
        let taskID = String(repeating: "a", count: 32)
        let fakeToken = String(repeating: "x", count: 43)
        lesson.mediaFingerprint = fingerprint
        lesson.cloudMediaSHA256 = fingerprint
        lesson.cloudTaskID = taskID
        store.mainContext.insert(lesson)
        try store.mainContext.save()

        var requestCount = 0
        let client = CloudTranscription(uploads: RetryUploads(), requestData: { request in
            requestCount += 1
            try await Task.sleep(for: .milliseconds(80))
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data(#"{"state":"queued"}"#.utf8), response)
        }, readCredential: { fakeToken })

        async let first: Void = client.refresh(lesson, in: store.mainContext)
        async let second: Void = client.refresh(lesson, in: store.mainContext)
        _ = await (first, second)
        XCTAssertEqual(requestCount, 1)
        XCTAssertEqual(client.messages[lesson.id], "云端排队中")
    }

    func testTotalBytesCountsOnlyRegularFilesInDirectory() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertEqual(LessonFiles.totalBytes(in: directory), 0)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data(repeating: 1, count: 128).write(to: directory.appendingPathComponent("a.mp3"))
        try Data(repeating: 2, count: 256).write(to: directory.appendingPathComponent("b.pdf"))
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("nested"), withIntermediateDirectories: true)
        XCTAssertEqual(LessonFiles.totalBytes(in: directory), 384)
    }

    func testFingerprintUsesBytesRegardlessOfName() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("one.mp3")
        let second = folder.appendingPathComponent("renamed.mp3")
        try Data("abc".utf8).write(to: first)
        try FileManager.default.copyItem(at: first, to: second)
        XCTAssertEqual(try LessonFiles.fingerprint(first), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(try LessonFiles.fingerprint(first), try LessonFiles.fingerprint(second))
        try Data("abcd".utf8).write(to: second)
        XCTAssertNotEqual(try LessonFiles.fingerprint(first), try LessonFiles.fingerprint(second))
    }

    func testPersistentImportAndInvalidPDFCleanup() async throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "010 - Driving Sales", withExtension: "pdf"))
        let imported = try await ImportFile.copy(source, media: false, persistent: true)
        defer { try? FileManager.default.removeItem(at: imported.url) }
        XCTAssertEqual(imported.url.deletingLastPathComponent(), LessonFiles.directory)
        XCTAssertEqual(try Data(contentsOf: source), try Data(contentsOf: imported.url))
        let invalid = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try Data("invalid".utf8).write(to: invalid)
        defer { try? FileManager.default.removeItem(at: invalid) }
        let before = try FileManager.default.contentsOfDirectory(atPath: LessonFiles.directory.path).sorted()
        do {
            _ = try await ImportFile.copy(invalid, media: false, persistent: true)
            XCTFail("Corrupt PDF should fail")
        } catch {
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: LessonFiles.directory.path).sorted(), before)
            XCTAssertTrue(FileManager.default.fileExists(atPath: invalid.path))
        }
    }

    @MainActor
    func testPDFReaderRestoresInitialPageAfterFirstLayoutWithoutClobberingToZero() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "010 - Driving Sales", withExtension: "pdf"))
        let document = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertGreaterThan(document.pageCount, 3)

        for target in [1, 2] {
            var reportedPages: [Int] = []
            let view = LessonPDFReader.RestoringPDFView(frame: .zero)
            view.autoScales = true
            view.displayMode = .singlePageContinuous
            let coordinator = LessonPDFReader.Coordinator { reportedPages.append($0) }
            view.onReadyToRestore = { [weak coordinator] pdfView in
                coordinator?.restorePendingPage(in: pdfView)
            }
            coordinator.load(document: document, initialPage: target, in: view)
            NotificationCenter.default.addObserver(
                coordinator,
                selector: #selector(LessonPDFReader.Coordinator.changed(_:)),
                name: .PDFViewPageChanged,
                object: view
            )

            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 540))
            defer { window.isHidden = true }
            window.addSubview(view)
            view.frame = window.bounds
            window.makeKeyAndVisible()
            view.setNeedsLayout()
            view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(150))

            let currentPage = try XCTUnwrap(view.currentPage)
            XCTAssertEqual(document.index(for: currentPage), target)
            XCTAssertFalse(reportedPages.contains(0))

            let nextPage = try XCTUnwrap(document.page(at: target + 1))
            view.go(to: nextPage)
            view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertEqual(reportedPages.last, target + 1)
        }
    }
}

@MainActor
private final class RetryUploads: TranscriptionUploading {
    var requests: [URLRequest] = []
    var responseStatus: Int?

    func enqueue(_ request: URLRequest, file: URL, fingerprint: String) {
        requests.append(request)
        responseStatus = nil
    }

    func contains(_ fingerprint: String) async -> Bool { false }
    func rejection(_ fingerprint: String) -> Int? { responseStatus }
    func clearRejection(_ fingerprint: String) { responseStatus = nil }
}
#endif
