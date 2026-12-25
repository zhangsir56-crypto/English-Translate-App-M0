import XCTest
#if SWIFT_PACKAGE
@testable import M0ProbeCore
#else
import SwiftUI
import UIKit
import PDFKit
@testable import M0Probe
#endif

final class TimelineTests: XCTestCase {
    func testHighlightPreviewsFirstCaptionAndFollowsPlaybackPosition() {
        let captions = [Caption(start: 0.5, end: 1, text: "a"), Caption(start: 1.5, end: 2.5, text: "b")]
        for time in [0.0, 0.499, 0.5, 0.999, 1.0, 1.499] {
            XCTAssertEqual(Timeline.activeIndex(at: time, captions: captions), 0)
        }
        for time in [1.5, 2.5, 3.0] {
            XCTAssertEqual(Timeline.activeIndex(at: time, captions: captions), 1)
        }
        XCTAssertEqual(Timeline.activeIndex(at: 0.499, captions: captions), 0)
        for time in [-1.0, .nan, .infinity] {
            XCTAssertNil(Timeline.activeIndex(at: time, captions: captions))
        }
        XCTAssertNil(Timeline.activeIndex(at: 0, captions: []))
    }
    func testBinarySearchActiveIndexAcrossManyCaptions() {
        let captions = (0..<1_000).map { i in
            Caption(start: Double(i) * 2.0 + 0.5, end: Double(i) * 2.0 + 1.5, text: "Cue \(i)")
        }
        let duration = 2_002.0
        XCTAssertEqual(Timeline.activeIndex(at: 0, captions: captions, duration: duration), 0)
        XCTAssertEqual(Timeline.activeIndex(at: 0.499, captions: captions, duration: duration), 0)
        XCTAssertEqual(Timeline.activeIndex(at: 0.5, captions: captions, duration: duration), 0)
        XCTAssertEqual(Timeline.activeIndex(at: 2.499, captions: captions, duration: duration), 0)
        XCTAssertEqual(Timeline.activeIndex(at: 2.5, captions: captions, duration: duration), 1)
        XCTAssertEqual(Timeline.activeIndex(at: 1_000.5, captions: captions, duration: duration), 500)
        XCTAssertEqual(Timeline.activeIndex(at: 1_002.4, captions: captions, duration: duration), 500)
        XCTAssertEqual(Timeline.activeIndex(at: 2_001.9, captions: captions, duration: duration), 999)
        XCTAssertNil(Timeline.activeIndex(at: duration, captions: captions, duration: duration))
    }

    func testSavedTranscriptDecodesMillisecondsAndFollowsMediaTime() throws {
        let data = Data(#"{"mediaSHA256":"abc","captions":[{"text":"First.","startMs":1470,"endMs":3510},{"text":"Next.","startMs":4100,"endMs":5500}]}"#.utf8)
        let captions = try SavedTranscript.decode(data, fingerprint: "abc", duration: 8)
        XCTAssertEqual(captions, [Caption(start: 1.47, end: 3.51, text: "First."), Caption(start: 4.1, end: 5.5, text: "Next.")])
        for (position, index) in [(0.0, 0), (4.099, 0), (4.1, 1), (7.9, 1), (1.47, 0)] {
            XCTAssertEqual(Timeline.activeIndex(at: position, captions: captions, duration: 8), index)
        }
        XCTAssertNil(Timeline.activeIndex(at: 8, captions: captions, duration: 8))
        XCTAssertThrowsError(try SavedTranscript.decode(data, fingerprint: "different", duration: 8))
        XCTAssertThrowsError(try SavedTranscript.decode(data, fingerprint: "abc", duration: 5))
    }

    func testTimingReportPreservesStoredMillisecondsAndCueOrder() throws {
        let data = Data(#"{"mediaSHA256":"abc","captions":[{"text":"First.\nNext line.","startMs":1001,"endMs":2000,"translation":"第一句。"},{"text":"Definitely.","startMs":691997,"endMs":692999,"translation":"当然。"}]}"#.utf8)
        let captions = try SavedTranscript.decode(data, fingerprint: "abc", duration: 720)
        XCTAssertEqual(Timeline.timingReport(captions), "cue\tstartMs\ttext\n1\t1001\tFirst. Next line.\n2\t691997\tDefinitely.")
    }

    func testBilingualRowsShareOneTimeline() throws {
        let full = Data(#"{"mediaSHA256":"abc","captions":[{"text":"First.","translation":"第一句。","startMs":0,"endMs":1500},{"text":"Next.","translation":"下一句。","startMs":1500,"endMs":3000}]}"#.utf8)
        let captions = try SavedTranscript.decode(full, fingerprint: "abc", duration: 4)
        XCTAssertEqual(captions.map(\.translation), ["第一句。", "下一句。"])
        XCTAssertEqual(Timeline.activeIndex(at: 1.499, captions: captions), 0)
        XCTAssertEqual(Timeline.activeIndex(at: 1.5, captions: captions), 1)

        let partial = Data(#"{"mediaSHA256":"abc","captions":[{"text":"First.","translation":"第一句。","startMs":0,"endMs":1500},{"text":"Next.","startMs":1500,"endMs":3000}]}"#.utf8)
        XCTAssertThrowsError(try SavedTranscript.decode(partial, fingerprint: "abc", duration: 4))
    }

    func testSavedTranscriptRejectsIncompleteOrInvalidRows() {
        for rows in [
            "[]",
            #"[{"text":"Missing end","startMs":0}]"#,
            #"[{"text":" ","startMs":0,"endMs":1000}]"#,
            #"[{"text":"Backwards","startMs":1000,"endMs":900}]"#,
            #"[{"text":"First","startMs":0,"endMs":1000},{"text":"Overlap","startMs":500,"endMs":1500}]"#
        ] {
            let data = Data(#"{"mediaSHA256":"abc","captions":\#(rows)}"#.utf8)
            XCTAssertThrowsError(try SavedTranscript.decode(data, fingerprint: "abc", duration: 8), rows)
        }
    }

    #if !SWIFT_PACKAGE
    @MainActor
    func testProgressLabelFollowsTouchLifecycle() {
        var preview: Double?
        var seeks: [Double] = []
        let slider = UISlider()
        slider.maximumValue = 985
        slider.value = 135
        let coordinator = LessonProgressSlider.Coordinator(LessonProgressSlider(
            position: 135, duration: 985,
            preview: Binding(get: { preview }, set: { preview = $0 }),
            seek: { seeks.append($0) }
        ))
        func label(at time: Double) -> String {
            LessonProgressSlider.timeLabel(position: time, duration: 985, preview: preview)
        }

        XCTAssertEqual(label(at: 0), "00:00 / 16:25")
        XCTAssertEqual(label(at: 985), "16:25 / 16:25")
        XCTAssertEqual(label(at: 135), "02:15 / 16:25")
        coordinator.began(slider)
        XCTAssertEqual(label(at: 135), "拖动到 02:15 / 16:25")
        XCTAssertEqual(label(at: 138), "拖动到 02:15 / 16:25")
        XCTAssertTrue(seeks.isEmpty)
        coordinator.cancelled()
        XCTAssertEqual(label(at: 138), "02:18 / 16:25")
        XCTAssertTrue(seeks.isEmpty)

        coordinator.began(slider)
        slider.value = 140
        coordinator.finished(slider)
        XCTAssertEqual(seeks, [140])
        XCTAssertEqual(label(at: 140), "02:20 / 16:25")
    }

    @MainActor
    func testCaptionTimingRecordsPaintBeforeAnOffscreenCueEntersTheViewport() throws {
        let captions = [
            Caption(start: 0, end: 2, text: Array(repeating: "First line", count: 12).joined(separator: "\n")),
            Caption(start: 2, end: 3, text: "Next")
        ]
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let controller = UIViewController()
        window.rootViewController = controller
        let view = UITextView(frame: CGRect(x: 0, y: 0, width: 240, height: 80))
        view.isEditable = false
        view.font = .preferredFont(forTextStyle: .body)
        controller.view.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        var position = 2.065
        let trace = CaptionTimingTrace { position }
        let coordinator = CaptionReader.Coordinator(CaptionReader(
            captions: captions, active: 0, followsPlayback: true, timing: trace, onSeek: { _ in }
        ))
        defer { coordinator.stopTimingVisibilityCheck() }
        coordinator.render(view)
        coordinator.parent = CaptionReader(
            captions: captions, active: 1, followsPlayback: true, timing: trace,
            sampledPosition: 2.05, onSeek: { _ in }
        )
        coordinator.render(view)
        view.layoutIfNeeded()

        coordinator.checkTimingVisibility(nil)
        XCTAssertEqual(trace.report, "cue\tstartMs\tsampledMs\tpaintedMs\tvisibleMs\n2\t2000\t2050\t2065\t—")

        let bottom = view.contentSize.height - view.bounds.height
        XCTAssertGreaterThan(bottom, 0)
        view.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
        view.layoutIfNeeded()
        XCTAssertGreaterThan(view.contentOffset.y, 0)
        position = 2.14
        coordinator.checkTimingVisibility(nil)
        XCTAssertEqual(trace.report, "cue\tstartMs\tsampledMs\tpaintedMs\tvisibleMs\n2\t2000\t2050\t2065\t2140")
    }

    @MainActor
    func testCaptionHighlightAdvancesAfterSeekWhileSelectionPausesScrolling() {
        let captions = [
            Caption(start: 0.5, end: 1.5, text: "First"),
            Caption(start: 2, end: 3, text: "Seek target"),
            Caption(start: 3, end: 4, text: "Next")
        ]
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        let coordinator = CaptionReader.Coordinator(CaptionReader(
            captions: captions, active: Timeline.activeIndex(at: 2, captions: captions), onSeek: { _ in }
        ))
        coordinator.render(view)

        let targetOffset = ("First\n\n" as NSString).length
        let nextOffset = ("First\n\nSeek target\n\n" as NSString).length
        XCTAssertNotNil(view.textStorage.attribute(.backgroundColor, at: targetOffset, effectiveRange: nil))
        let selection = NSRange(location: targetOffset, length: 4)
        view.selectedRange = selection
        XCTAssertEqual(view.selectedRange, selection)

        coordinator.parent = CaptionReader(
            captions: captions, active: Timeline.activeIndex(at: 3, captions: captions), onSeek: { _ in }
        )
        coordinator.render(view)

        XCTAssertEqual(view.selectedRange, selection)
        XCTAssertNil(view.textStorage.attribute(.backgroundColor, at: targetOffset, effectiveRange: nil))
        XCTAssertNotNil(view.textStorage.attribute(.backgroundColor, at: nextOffset, effectiveRange: nil))
    }

    @MainActor
    func testReaderQueriesEnglishOnlyAndRejectsStaleVersion() throws {
        let lesson = UUID()
        let view = UITextView()
        let reader = CaptionReader(captions: [
            Caption(start: 1, end: 2, text: "First.", translation: "第一句"),
            Caption(start: 3, end: 4, text: "Second.", translation: "第二句")
        ], active: 0, captionVersion: 7, onSeek: { _ in XCTFail("Selection must not seek") })
        let coordinator = reader.makeCoordinator()
        coordinator.render(view)
        let range = (view.text as NSString).range(of: "First.\n第一句\n\nSecond.")
        coordinator.parent.onLookup = { _ in }
        let copy = UIAction(title: "Copy") { _ in }
        let menu = try XCTUnwrap(coordinator.textView(view, editMenuForTextIn: range, suggestedActions: [copy]))
        XCTAssertEqual(menu.children.map { $0.title }, ["查询选文", "Copy"])
        let query = try XCTUnwrap(coordinator.query(range, lessonID: lesson, version: 7))
        XCTAssertEqual(query.text, "First. Second.")
        XCTAssertEqual(query.source, .transcript(lessonID: lesson, version: 7, cues: 0...1, start: 1, end: 4))
        XCTAssertNil(coordinator.query(range, lessonID: lesson, version: 8))
        XCTAssertNil(coordinator.query((view.text as NSString).range(of: "第二句"), lessonID: lesson, version: 7))
    }

    @MainActor
    func testPDFReadingOrderCacheInvalidatesOnDocumentAndFingerprintChange() {
        let readers = LessonReaders()
        let document = PDFDocument()
        XCTAssertTrue(readers.reliableOrder(document: document, fingerprint: "a", index: 0) { true })
        XCTAssertTrue(readers.reliableOrder(document: document, fingerprint: "a", index: 0) {
            XCTFail("Repeated lookup analyzed the same page")
            return false
        })
        XCTAssertFalse(readers.reliableOrder(document: document, fingerprint: "b", index: 0) { false })
        XCTAssertTrue(readers.reliableOrder(document: PDFDocument(), fingerprint: "b", index: 0) { true })
    }

    @MainActor
    func testLessonPDFQueryKeepsPageAnchorAndRejectsCrossPageContext() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "010 - Driving Sales", withExtension: "pdf"))
        let document = try XCTUnwrap(PDFDocument(url: url))
        let page = try XCTUnwrap(document.page(at: 1))
        let text = try XCTUnwrap(page.string)
        let word = (text as NSString).range(of: "[A-Za-z]+", options: .regularExpression)
        XCTAssertNotEqual(word.location, NSNotFound)
        guard word.location != NSNotFound else { return }
        let selection = try XCTUnwrap(page.selection(for: word))
        let id = UUID()
        let readers = LessonReaders()
        let preview = LessonQuery.pdf(selection, document: document, lessonID: id, fingerprint: "fixture", readers: readers)
        let result = try XCTUnwrap(preview.selection)
        XCTAssertEqual(result.text, (text as NSString).substring(with: word))
        XCTAssertEqual(result.source, .pdf(lessonID: id, fingerprint: "fixture", pageIndex: 1))
        let other = try XCTUnwrap(document.page(at: 2)?.selection(for: NSRange(location: 0, length: 10)))
        selection.add(other)
        let mixed = LessonQuery.pdf(selection, document: document, lessonID: id, fingerprint: "fixture", readers: readers)
        XCTAssertNil(mixed.selection)
        XCTAssertFalse(mixed.draft.isEmpty)
    }

    @MainActor
    func testVocabularyUnderlineTracksEnglishAfterTranslationWithoutSeeking() throws {
        let rows = [Caption(start: 0, end: 1, text: "Before.", translation: "前文"),
                    Caption(start: 1, end: 2, text: "go go", translation: "走")]
        let span = VocabularySpan(index: 1, range: NSRange(location: 3, length: 2))
        let reader = CaptionReader(captions: rows, active: 0, captionVersion: 8,
                                   originSpans: [span], onSeek: { _ in XCTFail("Unexpected seek") })
        let view = UITextView()
        let coordinator = CaptionReader.Coordinator(reader)
        coordinator.render(view)
        let offset = CaptionText(rows).ranges[1].location
        XCTAssertNil(view.textStorage.attribute(.underlineStyle, at: offset, effectiveRange: nil))
        XCTAssertNotNil(view.textStorage.attribute(.underlineStyle, at: offset + 3, effectiveRange: nil))
        XCTAssertNil(view.textStorage.attribute(.underlineStyle, at: offset + 6, effectiveRange: nil))
        XCTAssertNotNil(view.textStorage.attribute(.backgroundColor, at: 0, effectiveRange: nil))
    }

    @MainActor
    func testVocabularyPDFMarksEveryPageOrNone() throws {
        let rect = CGRect(x: 0, y: 0, width: 360, height: 400)
        let data = UIGraphicsPDFRenderer(bounds: rect).pdfData { context in
            for line in ["first", "second"] {
                context.beginPage()
                (line as NSString).draw(at: CGPoint(x: 20, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 16)])
            }
        }
        let document = try XCTUnwrap(PDFDocument(data: data))
        var spans = [VocabularySpan(index: 0, range: NSRange(location: 0, length: 5)),
                     VocabularySpan(index: 1, range: NSRange(location: 0, length: 6))]
        let marks = LessonPDFReader.highlights(for: spans, in: document, expected: "first\nsecond")
        XCTAssertTrue(LessonPDFReader.highlights(for: spans, in: document, expected: "other").isEmpty)
        XCTAssertEqual(marks.compactMap { $0.string }, ["first", "second"])
        spans.append(VocabularySpan(index: 2, range: NSRange(location: 0, length: 1)))
        XCTAssertTrue(LessonPDFReader.highlights(for: spans, in: document, expected: "first second").isEmpty)
    }

    @MainActor
    func testSelectionScrollRequiresDownwardTravelNearBottom() {
        typealias Drag = LessonPDFReader.SelectionScroll
        XCTAssertEqual(Drag.step(height: 400, y: 399, travel: 0), 0)
        XCTAssertEqual(Drag.step(height: 400, y: 399, travel: -10), 0)
        XCTAssertEqual(Drag.step(height: 400, y: 320, travel: 70), 0)
        XCTAssertEqual(Drag.step(height: 400, y: 372, travel: 40), 6)
        XCTAssertEqual(Drag.step(height: 400, y: 430, travel: 80), 12)
        XCTAssertEqual(Drag.step(height: 120, y: 85, travel: 40), 0)
    }

    @MainActor
    func testPageEndCompletesOnlyOneMissingCharacter() throws {
        for tail in [".", ",", "?", "r", "？", "é"] {
            let prefix = "🙂 We crossed the rive"
            let text = prefix + tail + " \n"
            let start = ("🙂 " as NSString).length
            let range = NSRange(location: start, length: prefix.utf16.count - start)
            let result = try XCTUnwrap(PDFPageEnd.endRange(in: text, selected: range, crosses: false))
            XCTAssertEqual((text as NSString).substring(with: result), "We crossed the rive" + tail)
            XCTAssertNil(PDFPageEnd.endRange(in: text, selected: result, crosses: false))
        }
        for text in ["Our bank is open.", "Our bank\n7", "Our bank A", "Our bank.\nPage 2"] {
            let range = (text as NSString).range(of: "Our bank")
            XCTAssertNil(PDFPageEnd.endRange(in: text, selected: range, crosses: false))
            XCTAssertNil(PDFPageEnd.endRange(in: text, selected: range, crosses: true))
        }
    }

    @MainActor
    func testPageEndChoicePreservesWordAndCanRestoreAcrossPages() throws {
        let rect = CGRect(x: 0, y: 0, width: 360, height: 400)
        let data = UIGraphicsPDFRenderer(bounds: rect).pdfData { context in
            for line in ["We saw the bank.", "Next page begins."] {
                context.beginPage()
                (line as NSString).draw(at: CGPoint(x: 20, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 16)])
            }
        }
        let document = try XCTUnwrap(PDFDocument(data: data))
        let first = try XCTUnwrap(document.page(at: 0))
        let next = try XCTUnwrap(document.page(at: 1))
        let text = try XCTUnwrap(first.string)
        let view = LessonPDFReader.RestoringPDFView(frame: rect)
        view.document = document
        let readers = LessonReaders()
        let edge = readers.pageEnd
        view.pageEnd = edge
        func choose(_ phrase: String) throws {
            let range = (text as NSString).range(of: phrase)
            XCTAssertNotEqual(range.location, NSNotFound)
            let selection = try XCTUnwrap(first.selection(for: range))
            view.setCurrentSelection(selection, animate: false)
            edge.resolve(in: view)
        }

        try choose("bank")
        XCTAssertEqual(view.currentSelection?.string, "bank")
        XCTAssertEqual(edge.title, "选至页尾")
        edge.toggle(in: view)
        XCTAssertEqual(view.currentSelection?.string, "bank.")
        try choose("We saw the bank")
        XCTAssertEqual(view.currentSelection?.string, "We saw the bank.")
        edge.toggle(in: view)
        edge.resolve(in: view)
        XCTAssertEqual(view.currentSelection?.string, "We saw the bank")

        let mixed = try XCTUnwrap(first.selection(for: (text as NSString).range(of: "the bank.")))
        mixed.add(try XCTUnwrap(next.selection(for: NSRange(location: 0, length: 4))))
        view.setCurrentSelection(mixed, animate: false)
        edge.resolve(in: view)
        let limited = try XCTUnwrap(view.currentSelection)
        XCTAssertEqual(limited.string, "the bank.")
        XCTAssertEqual(edge.title, "保留跨页")
        let id = UUID()
        let query = LessonQuery.pdf(limited, document: document, lessonID: id, fingerprint: "test", readers: readers)
        XCTAssertEqual(query.selection?.source, .pdf(lessonID: id, fingerprint: "test", pageIndex: 0))
        edge.toggle(in: view)
        edge.resolve(in: view)
        let restored = try XCTUnwrap(view.currentSelection)
        XCTAssertEqual(restored.pages.count, 2)
        let draft = LessonQuery.pdf(restored, document: document, lessonID: id, fingerprint: "test", readers: readers)
        XCTAssertNil(draft.selection)
        XCTAssertTrue(draft.draft.contains("the bank."))
        XCTAssertTrue(draft.draft.contains("Next"))
        let preview = try XCTUnwrap(draft.preview(draft.draft))
        XCTAssertEqual(preview.source, .pdf(lessonID: id, fingerprint: "test", pageIndex: 0))
        XCTAssertEqual(preview.spans.first?.index, 0)
        XCTAssertEqual(preview.spans.last?.index, 1)
        XCTAssertFalse(preview.hasContext)
        XCTAssertNil(try XCTUnwrap(VocabularySource(selection: preview, lessonID: id)).playback)
        XCTAssertEqual(draft.preview(draft.draft + " edited")?.source, .manual)
        edge.reset()
        view.setCurrentSelection(mixed, animate: false)
        edge.resolve(in: view, preserveCrossPage: true)
        edge.resolve(in: view)
        XCTAssertEqual(view.currentSelection?.pages.count, 2)
        XCTAssertEqual(edge.title, "选至页尾")
        edge.toggle(in: view)
        XCTAssertEqual(view.currentSelection?.string, "the bank.")
        try choose("We saw")
        XCTAssertNil(edge.title)
        XCTAssertEqual(view.currentSelection?.string, "We saw")
    }

    @MainActor
    func testPDFColumnJumpsDisableContext() {
        let top = CGRect(x: 10, y: 120, width: 100, height: 12)
        let next = CGRect(x: 10, y: 100, width: 90, height: 12)
        XCTAssertTrue(LessonQuery.singleColumn([top, next]))
        XCTAssertFalse(LessonQuery.singleColumn([next, top]))
        XCTAssertFalse(LessonQuery.singleColumn([top, next.offsetBy(dx: 150, dy: 0)]))
        XCTAssertFalse(LessonQuery.singleColumn([]))
    }

    @MainActor
    func testCaptionIndexBinarySearchFindsRangeAndIgnoresGaps() {
        let ranges = [
            NSRange(location: 0, length: 5),
            NSRange(location: 7, length: 11),
            NSRange(location: 20, length: 4)
        ]
        XCTAssertEqual(CaptionReader.Coordinator.captionIndex(at: 0, in: ranges), 0)
        XCTAssertEqual(CaptionReader.Coordinator.captionIndex(at: 4, in: ranges), 0)
        XCTAssertNil(CaptionReader.Coordinator.captionIndex(at: 5, in: ranges))
        XCTAssertNil(CaptionReader.Coordinator.captionIndex(at: 6, in: ranges))
        XCTAssertEqual(CaptionReader.Coordinator.captionIndex(at: 7, in: ranges), 1)
        XCTAssertEqual(CaptionReader.Coordinator.captionIndex(at: 17, in: ranges), 1)
        XCTAssertNil(CaptionReader.Coordinator.captionIndex(at: 19, in: ranges))
        XCTAssertEqual(CaptionReader.Coordinator.captionIndex(at: 20, in: ranges), 2)
        XCTAssertEqual(CaptionReader.Coordinator.captionIndex(at: 23, in: ranges), 2)
        XCTAssertNil(CaptionReader.Coordinator.captionIndex(at: 24, in: ranges))
    }
    #endif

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

final class MediaFormatTests: XCTestCase {
    func testMP3AndMP4KeepTheirOwnExtension() {
        XCTAssertEqual(MediaFormat(fileExtension: "MP3")?.rawValue, "mp3")
        XCTAssertEqual(MediaFormat(fileExtension: "mp4")?.rawValue, "mp4")
        XCTAssertEqual(MediaFormat(fileExtension: "PDF")?.rawValue, "pdf")
        XCTAssertTrue(MediaFormat.mp3.isMedia)
        XCTAssertTrue(MediaFormat.mp4.isMedia)
        XCTAssertFalse(MediaFormat.pdf.isMedia)
    }

    func testUnsupportedFormatsAreNotSilentlyRenamed() {
        for ext in ["", "txt", "wav", "m4a", ".mp3", "mp3.exe"] {
            XCTAssertNil(MediaFormat(fileExtension: ext))
        }
    }

    #if !SWIFT_PACKAGE
    func testInvalidMP3KeepsOriginalAndCleansTemporaryCopy() async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let source = folder.appendingPathComponent("broken.mp3")
        let contents = Data("This is text, not MP3 audio.".utf8)
        try contents.write(to: source)
        let imports = manager.temporaryDirectory.appendingPathComponent("M0Imports", isDirectory: true)
        let before = Set((try? manager.contentsOfDirectory(atPath: imports.path)) ?? [])
        do {
            let result = try await ImportFile.copy(source, media: true)
            try? manager.removeItem(at: result.url)
            XCTFail("Text renamed to MP3 must not be imported as audio")
        } catch {
            XCTAssertEqual(try Data(contentsOf: source), contents)
            XCTAssertEqual(Set((try? manager.contentsOfDirectory(atPath: imports.path)) ?? []), before)
        }
    }
    #endif
}
