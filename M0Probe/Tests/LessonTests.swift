#if !SWIFT_PACKAGE
import XCTest
import SwiftData
import UIKit
import PDFKit
import CryptoKit
@testable import M0Probe

final class LessonTests: XCTestCase {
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

    func testRecoveryKeepsReferencedFilesAndRemovesOrphans() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let kept = directory.appendingPathComponent("saved.mp3")
        let orphan = directory.appendingPathComponent("interrupted.mp4")
        try Data("keep".utf8).write(to: kept)
        try Data("orphan".utf8).write(to: orphan)
        try LessonFiles.removeUnreferenced(in: directory, keeping: ["saved.mp3"])
        XCTAssertEqual(try Data(contentsOf: kept), Data("keep".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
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
#endif
