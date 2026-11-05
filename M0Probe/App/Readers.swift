import SwiftUI
import UIKit
import PDFKit
import AVFoundation

struct CaptionReader: UIViewRepresentable {
    let active: Int?
    let onQuery: (String) -> Void
    let onSelection: (String) -> Void
    let onSeek: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.adjustsFontForContentSizeCategory = true
        view.delegate = context.coordinator
        view.accessibilityLabel = "测试字幕，可长按选文或点句定位"
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        // 选文期间保留系统选区，不跟随播放重绘。
        guard view.selectedRange.length == 0 else { return }
        let text = NSMutableAttributedString()
        var ranges: [NSRange] = []
        for (index, caption) in Timeline.fixture.enumerated() {
            let range = NSRange(location: text.length, length: (caption.text as NSString).length)
            ranges.append(range)
            let highlighted = index == active
            text.append(NSAttributedString(string: caption.text + "\n\n", attributes: [
                .font: UIFont.preferredFont(forTextStyle: highlighted ? .headline : .body),
                .foregroundColor: UIColor.label,
                .backgroundColor: highlighted ? UIColor.systemYellow.withAlphaComponent(0.4) : UIColor.clear,
                .underlineStyle: highlighted ? NSUnderlineStyle.single.rawValue : 0
            ]))
        }
        context.coordinator.ranges = ranges
        let offset = view.contentOffset
        view.attributedText = text
        view.setContentOffset(offset, animated: false)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CaptionReader
        var ranges: [NSRange] = []
        private var lastSelection = ""
        init(_ parent: CaptionReader) { self.parent = parent }
        func textViewDidChangeSelection(_ textView: UITextView) {
            let range = textView.selectedRange
            guard range.location != NSNotFound, NSMaxRange(range) <= (textView.text as NSString).length else { return }
            let selected = (textView.text as NSString).substring(with: range)
            guard selected != lastSelection else { return }
            lastSelection = selected
            parent.onSelection(selected)
        }
        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.length > 0, NSMaxRange(range) <= (textView.text as NSString).length else { return nil }
            let selected = (textView.text as NSString).substring(with: range)
            return UIMenu(children: suggestedActions + [UIAction(title: "查询所选内容（验证）") { [weak self] _ in self?.parent.onQuery(selected) }])
        }
        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? UITextView, view.selectedRange.length == 0,
                  let point = view.closestPosition(to: recognizer.location(in: view)) else { return }
            let offset = view.offset(from: view.beginningOfDocument, to: point)
            if let index = ranges.firstIndex(where: { NSLocationInRange(offset, $0) }) {
                parent.onSeek(Timeline.fixture[index].start)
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
