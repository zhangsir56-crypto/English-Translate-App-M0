import SwiftUI
import UIKit
import PDFKit
import AVFoundation

struct CaptionReader: UIViewRepresentable {
    let captions: [Caption]
    let active: Int?
    var previewing = false
    var followsPlayback = false
    var onManualScroll: (() -> Void)?
    var onQuery: ((String) -> Void)?
    var onSelection: ((String) -> Void)?
    var onPainted: ((String) -> Void)?
    let onSeek: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.adjustsFontForContentSizeCategory = true
        view.delegate = context.coordinator
        view.font = .preferredFont(forTextStyle: .body)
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

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CaptionReader
        private var ranges: [NSRange] = []
        private var renderedCaptions: [Caption] = []
        private var highlighted: Int?
        #if DEBUG
        private var sawPaintedPreview = false
        #endif
        private var wasFollowing = false
        private var lastSelection = ""
        init(_ parent: CaptionReader) { self.parent = parent }

        func render(_ view: UITextView) {
            if renderedCaptions != parent.captions {
                renderedCaptions = parent.captions
                highlighted = nil
                let text = NSMutableString(capacity: 0)
                ranges = renderedCaptions.map { caption in
                    let lines = caption.translation.map { caption.text + "\n" + $0 } ?? caption.text
                    let range = NSRange(location: text.length, length: (lines as NSString).length)
                    text.append(lines + "\n\n")
                    return range
                }
                view.text = text as String
            }
            let changed = highlighted != parent.active
            if changed {
                let previous = highlighted
                highlighted = parent.active
                view.textStorage.beginEditing()
                if let previous {
                    view.textStorage.removeAttribute(.backgroundColor, range: ranges[previous])
                    view.textStorage.removeAttribute(.underlineStyle, range: ranges[previous])
                }
                if let highlighted {
                    view.textStorage.addAttributes([
                        .backgroundColor: UIColor.systemYellow.withAlphaComponent(0.4),
                        .underlineStyle: NSUnderlineStyle.single.rawValue
                    ], range: ranges[highlighted])
                }
                view.textStorage.endEditing()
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

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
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
            guard parent.onQuery != nil, range.length > 0,
                  NSMaxRange(range) <= (textView.text as NSString).length else { return nil }
            let selected = (textView.text as NSString).substring(with: range)
            return UIMenu(children: suggestedActions + [UIAction(title: "查询所选内容（验证）") { [weak self] _ in self?.parent.onQuery?(selected) }])
        }
        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? UITextView, view.selectedRange.length == 0,
                  let point = view.closestPosition(to: recognizer.location(in: view)) else { return }
            let offset = view.offset(from: view.beginningOfDocument, to: point)
            if let index = ranges.firstIndex(where: { NSLocationInRange(offset, $0) }) {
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
