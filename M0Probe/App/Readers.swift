import SwiftUI
import UIKit
import PDFKit
import AVFoundation

@MainActor
final class CaptionTimingTrace {
    struct Sample {
        let cue: Int
        let startMs: Int
        let sampledMs: Int
        let paintedMs: Int
        var visibleMs: Int?
    }

    let readPosition: () -> Double?
    var samples: [Sample] = []

    init(readPosition: @escaping () -> Double?) {
        self.readPosition = readPosition
    }

    var report: String {
        let rows = samples.map { sample in
            let visible = sample.visibleMs.map { String($0) } ?? "—"
            return "\(sample.cue)\t\(sample.startMs)\t\(sample.sampledMs)\t\(sample.paintedMs)\t\(visible)"
        }
        return (["cue\tstartMs\tsampledMs\tpaintedMs\tvisibleMs"] + rows).joined(separator: "\n")
    }
}

struct CaptionReader: UIViewRepresentable {
    let captions: [Caption]
    let active: Int?
    var captionVersion = 0
    var originSpans: [VocabularySpan] = []
    var previewing = false
    var followsPlayback = false
    var timing: CaptionTimingTrace?
    var sampledPosition: Double = 0
    var seekVersion = 0
    var onManualScroll: (() -> Void)?
    var readers: LessonReaders?
    var onLookup: ((NSRange) -> Void)?
    var onQuery: ((String) -> Void)?
    var onSelection: ((String) -> Void)?
    var onPainted: ((String) -> Void)?
    let onSeek: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        readers?.transcript = view
        view.isEditable = false
        view.isSelectable = true
        view.adjustsFontForContentSizeCategory = true
        view.delegate = context.coordinator
        view.font = .preferredFont(forTextStyle: .body)
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 12, left: 14, bottom: 24, right: 14)
        view.accessibilityLabel = "字幕，可长按选文或点句定位"
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.render(view)
    }

    static func dismantleUIView(_ uiView: UITextView, coordinator: Coordinator) {
        coordinator.stopTimingVisibilityCheck()
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CaptionReader
        private var display = CaptionText([])
        private var ranges: [NSRange] { display.ranges }

        func query(_ range: NSRange, lessonID: UUID, version: Int) -> QuerySelection? {
            guard version == renderedVersion else { return nil }
            return display.selection(range, lessonID: lessonID, version: version)
        }

        private var renderedCaptions: [Caption] = []
        private var renderedVersion: Int?
        private var highlighted: Int?
        #if DEBUG
        private var sawPaintedPreview = false
        #endif
        private var wasFollowing = false
        private var lastSelection = ""
        private var timingLink: CADisplayLink?
        private weak var timingView: UITextView?
        private var pendingTiming: (trace: CaptionTimingTrace, sample: Int, range: NSRange)?
        private var lastSeekVersion: Int?

        init(_ parent: CaptionReader) { self.parent = parent }

        private func translationRange(for index: Int, limit: Int) -> NSRange? {
            guard renderedCaptions.indices.contains(index),
                  let translation = renderedCaptions[index].translation else { return nil }
            let start = ranges[index].location + renderedCaptions[index].text.utf16.count + 1
            let length = translation.utf16.count
            guard start >= 0, start + length <= limit else { return nil }
            return NSRange(location: start, length: length)
        }

        func render(_ view: UITextView) {
            let canMeasure = parent.timing != nil && parent.followsPlayback && !parent.previewing
                && view.selectedRange.length == 0 && lastSeekVersion == parent.seekVersion
            lastSeekVersion = parent.seekVersion
            if let pendingTiming, !canMeasure || pendingTiming.trace !== parent.timing || highlighted != parent.active {
                stopTimingVisibilityCheck()
            }
            let captionsChanged: Bool
            if parent.captionVersion != 0 {
                captionsChanged = renderedVersion != parent.captionVersion
            } else {
                captionsChanged = renderedVersion != 0 || renderedCaptions != parent.captions
            }
            if captionsChanged {
                stopTimingVisibilityCheck()
                renderedCaptions = parent.captions
                renderedVersion = parent.captionVersion
                highlighted = nil
                display = CaptionText(renderedCaptions)
                let paragraph = NSMutableParagraphStyle()
                paragraph.lineSpacing = 4
                paragraph.paragraphSpacing = 4
                let attributed = NSMutableAttributedString(string: display.text, attributes: [
                    .font: UIFont.preferredFont(forTextStyle: .body),
                    .foregroundColor: AppTheme.captionTextUIColor,
                    .paragraphStyle: paragraph
                ])
                let translationFont = UIFont.preferredFont(forTextStyle: .subheadline)
                for index in renderedCaptions.indices {
                    if let range = translationRange(for: index, limit: attributed.length) {
                        attributed.addAttributes([
                            .font: translationFont,
                            .foregroundColor: AppTheme.captionSecondaryUIColor
                        ], range: range)
                    }
                }
                // Underline only English. Playback continues to own the cue background.
                var firstMark: NSRange?
                for span in parent.originSpans where ranges.indices.contains(span.index) {
                    guard let local = span.checkedRange(in: renderedCaptions[span.index].text) else { continue }
                    let range = NSRange(location: ranges[span.index].location + local.location, length: local.length)
                    attributed.addAttributes([.underlineStyle: NSUnderlineStyle.thick.rawValue,
                                              .underlineColor: AppTheme.originUnderlineUIColor], range: range)
                    if firstMark == nil { firstMark = range }
                }
                view.attributedText = attributed
                if let firstMark, !parent.followsPlayback {
                    let version = renderedVersion
                    DispatchQueue.main.async { [weak self, weak view] in
                        guard let self, let view, self.renderedVersion == version,
                              !self.parent.followsPlayback, !view.isDragging else { return }
                        view.layoutIfNeeded()
                        view.scrollRangeToVisible(firstMark)
                    }
                }
            }
            let changed = highlighted != parent.active
            if changed {
                let previous = highlighted
                highlighted = parent.active
                view.textStorage.beginEditing()
                if let previous {
                    view.textStorage.removeAttribute(.backgroundColor, range: ranges[previous])
                    view.textStorage.addAttribute(.foregroundColor, value: AppTheme.captionTextUIColor, range: ranges[previous])
                    if let range = translationRange(for: previous, limit: view.textStorage.length) {
                        view.textStorage.addAttribute(.foregroundColor, value: AppTheme.captionSecondaryUIColor, range: range)
                    }
                }
                if let highlighted {
                    view.textStorage.addAttributes([
                        .backgroundColor: AppTheme.highlightUIColor,
                        .foregroundColor: AppTheme.captionHighlightTextUIColor
                    ], range: ranges[highlighted])
                }
                view.textStorage.endEditing()
                if canMeasure, let previous, let highlighted, highlighted == previous + 1 {
                    startTimingVisibilityCheck(view, cue: highlighted)
                }
                if let report = parent.onPainted {
                    let painted = ranges.indices.filter {
                        view.textStorage.attribute(.backgroundColor, at: ranges[$0].location, effectiveRange: nil) != nil
                    }.map { String($0 + 1) }.joined(separator: ",")
                    DispatchQueue.main.async { report(painted.isEmpty ? "—" : painted) }
                }
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-M2DragProbe") {
                let drawn = ranges.indices.filter {
                    view.textStorage.attribute(.backgroundColor, at: ranges[$0].location, effectiveRange: nil) != nil
                }
                if parent.previewing, changed, let active = parent.active, drawn == [active] {
                    sawPaintedPreview = true
                }
                view.accessibilityIdentifier = "cue-\(parent.active ?? -1)-drawn-" + drawn.map { String($0) }.joined(separator: ",") + (sawPaintedPreview ? "-previewed" : "")
            }
            #endif
            let canFollow = parent.followsPlayback && view.selectedRange.length == 0
            if canFollow, changed || !wasFollowing {
                DispatchQueue.main.async { [weak self, weak view] in
                    guard let self, let view, self.parent.followsPlayback,
                          view.selectedRange.length == 0, !view.isDragging,
                          let active = self.parent.active,
                          self.ranges.indices.contains(active) else { return }
                    view.scrollRangeToVisible(self.ranges[active])
                }
            }
            wasFollowing = canFollow
        }

        private func startTimingVisibilityCheck(_ view: UITextView, cue: Int) {
            guard let trace = parent.timing, let painted = trace.readPosition(),
                  parent.sampledPosition >= renderedCaptions[cue].start else { return }
            let sample = CaptionTimingTrace.Sample(
                cue: cue + 1,
                startMs: Int((renderedCaptions[cue].start * 1_000).rounded()),
                sampledMs: Int((parent.sampledPosition * 1_000).rounded()),
                paintedMs: Int((painted * 1_000).rounded())
            )
            trace.samples.append(sample)
            pendingTiming = (trace, trace.samples.count - 1, ranges[cue])
            timingView = view
            let link = CADisplayLink(target: self, selector: #selector(checkTimingVisibility(_:)))
            timingLink = link
            link.add(to: .main, forMode: .common)
        }

        @objc func checkTimingVisibility(_ link: CADisplayLink?) {
            guard let pendingTiming, let view = timingView,
                  let position = pendingTiming.trace.readPosition(),
                  view.selectedRange.length == 0 else {
                stopTimingVisibilityCheck()
                return
            }
            let visibleMs = Int((position * 1_000).rounded())
            let paintedMs = pendingTiming.trace.samples[pendingTiming.sample].paintedMs
            guard (0...1_000).contains(visibleMs - paintedMs) else {
                stopTimingVisibilityCheck()
                return
            }
            let bounds = view.bounds.insetBy(dx: 1, dy: 1)
            guard view.window != nil, !bounds.isEmpty,
                  let first = view.closestPosition(to: CGPoint(x: bounds.minX, y: bounds.minY)),
                  let last = view.closestPosition(to: CGPoint(x: bounds.maxX, y: bounds.maxY)) else { return }
            let lower = view.offset(from: view.beginningOfDocument, to: first)
            let upper = view.offset(from: view.beginningOfDocument, to: last)
            if lower < NSMaxRange(pendingTiming.range), upper > pendingTiming.range.location {
                pendingTiming.trace.samples[pendingTiming.sample].visibleMs = visibleMs
                stopTimingVisibilityCheck()
            }
        }

        func stopTimingVisibilityCheck() {
            timingLink?.invalidate()
            timingLink = nil
            timingView = nil
            pendingTiming = nil
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            stopTimingVisibilityCheck()
            parent.onManualScroll?()
        }
        func textViewDidChangeSelection(_ textView: UITextView) {
            let range = textView.selectedRange
            guard range.location != NSNotFound, NSMaxRange(range) <= (textView.text as NSString).length else { return }
            let selected = (textView.text as NSString).substring(with: range)
            guard selected != lastSelection else { return }
            lastSelection = selected
            parent.onSelection?(selected)
            if selected.isEmpty { render(textView) }
            else { wasFollowing = false }
        }
        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            if parent.onLookup != nil, range.length > 0 {
                let version = renderedVersion
                let action = UIAction(title: "查询选文") { [weak self] _ in
                    guard let self, self.renderedVersion == version else { return }
                    self.parent.onLookup?(range)
                }
                return UIMenu(children: [action] + suggestedActions)
            }
            guard parent.onQuery != nil, range.length > 0,
                  NSMaxRange(range) <= (textView.text as NSString).length else { return nil }
            let selected = (textView.text as NSString).substring(with: range)
            return UIMenu(children: suggestedActions + [UIAction(title: "查询所选内容（验证）") { [weak self] _ in self?.parent.onQuery?(selected) }])
        }
        static func captionIndex(at offset: Int, in ranges: [NSRange]) -> Int? {
            var low = 0
            var high = ranges.count
            while low < high {
                let mid = low + (high - low) / 2
                let range = ranges[mid]
                if offset < range.location {
                    high = mid
                } else if offset >= NSMaxRange(range) {
                    low = mid + 1
                } else {
                    return mid
                }
            }
            return nil
        }

        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? UITextView, view.selectedRange.length == 0,
                  let point = view.closestPosition(to: recognizer.location(in: view)) else { return }
            let offset = view.offset(from: view.beginningOfDocument, to: point)
            if let index = Self.captionIndex(at: offset, in: ranges) {
                parent.onSeek(renderedCaptions[index].start)
            }
        }
    }
}

struct PDFReader: UIViewRepresentable {
    let document: PDFDocument
    let onSelection: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onSelection) }
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = document
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.changed(_:)), name: .PDFViewSelectionChanged, object: view)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.onSelection = onSelection
        if view.document !== document { view.document = document }
    }
    final class Coordinator: NSObject {
        var onSelection: (String) -> Void
        init(_ onSelection: @escaping (String) -> Void) { self.onSelection = onSelection }
        @objc func changed(_ note: Notification) {
            onSelection((note.object as? PDFView)?.currentSelection?.string ?? "")
        }
        deinit { NotificationCenter.default.removeObserver(self) }
    }
}
// 使用同一组播放控件，避免原生控件另行修改倍率及播放状态。
struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.isAccessibilityElement = true
        view.accessibilityLabel = "视频画面，播放操作请使用下方控件"
        return view
    }
    func updateUIView(_ view: PlayerView, context: Context) {
        view.playerLayer.player = player
    }
    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
