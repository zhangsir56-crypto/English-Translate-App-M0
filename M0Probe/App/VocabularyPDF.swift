import Foundation
import CoreText
import CoreGraphics

enum VocabularyPDF {
    private static func text(_ value: String, heading: Bool = false) -> NSAttributedString {
        let font = CTFontCreateWithName((heading ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString,
                                        heading ? 13 : 11, nil)
        let color = heading ? CGColor(red: 0, green: 0.36, blue: 0.38, alpha: 1)
                            : CGColor(gray: 0.12, alpha: 1)
        return NSAttributedString(string: value, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ])
    }

    static func data(_ export: VocabularyExport) throws -> Data {
        let bytes = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: bytes as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &page, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var number = 0
        var top: CGFloat = 0
        defer {
            if number > 0 {
                context.endPDFPage()
                context.closePDF()
            }
        }

        func newPage(entry: Int, continued: Bool) {
            if number > 0 { context.endPDFPage() }
            number += 1
            context.beginPDFPage(nil)
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: 40, y: 795)
            let suffix = continued ? "    ·    第 \(entry) 条（续）" : ""
            let title = "生词本    /    \(export.rows.count) 条" + suffix
            CTLineDraw(CTLineCreateWithAttributedString(text(title, heading: true)), context)
            context.textPosition = CGPoint(x: 495, y: 30)
            CTLineDraw(CTLineCreateWithAttributedString(text("第 \(number) 页")), context)
            top = 766
        }

        for (index, row) in export.rows.enumerated() {
            try autoreleasepool {
                let body = NSMutableAttributedString(string: "")
                body.append(text("第 \(index + 1) 条\n", heading: true))
                for (label, field) in zip(VocabularyExport.headers, row.fields) {
                    body.append(text(label + "　", heading: true))
                    body.append(text(field + "\n"))
                }
                let setter = CTFramesetterCreateWithAttributedString(body)
                var offset = 0
                while offset < body.length {
                    if top < 60 + (offset == 0 ? 80 : 30) {
                        newPage(entry: index + 1, continued: offset > 0)
                    }
                    let rect = CGRect(x: 40, y: 60, width: 515, height: top - 60)
                    let frame = CTFramesetterCreateFrame(setter, CFRange(location: offset, length: 0),
                                                         CGPath(rect: rect, transform: nil), nil)
                    let visible = CTFrameGetVisibleStringRange(frame)
                    guard visible.length > 0 else { throw CocoaError(.fileWriteUnknown) }
                    context.saveGState()
                    CTFrameDraw(frame, context)
                    context.restoreGState()
                    offset += visible.length
                    if offset < body.length {
                        top = 0
                    } else {
                        let last = CFArrayGetCount(CTFrameGetLines(frame)) - 1
                        guard last >= 0 else { throw CocoaError(.fileWriteUnknown) }
                        var origin = CGPoint.zero
                        CTFrameGetLineOrigins(frame, CFRange(location: last, length: 1), &origin)
                        top = rect.minY + origin.y - 24
                    }
                }
            }
        }
        context.endPDFPage()
        context.closePDF()
        number = 0
        return bytes as Data
    }
}
