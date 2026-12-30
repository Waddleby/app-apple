import Foundation
import CoreText

/// Selectable text, paginated using the actual glyphs, independent of display mode.
enum DocumentPDF {
    static func make(title: String, text: String) -> Data? {
        let bytes = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: bytes),
              let context = CGContext(consumer: consumer, mediaBox: &page,
                                      [kCGPDFContextTitle: title] as CFDictionary) else { return nil }
        let ink = CGColor(gray: 0.13, alpha: 1)
        let accent = CGColor(red: 0.05, green: 0.22, blue: 0.75, alpha: 1)
        func run(_ line: String, size: CGFloat, bold: Bool = false, blue: Bool = false) -> NSAttributedString {
            let name = (bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString
            return NSAttributedString(string: line, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(name, size, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): blue ? accent : ink
            ])
        }
        let source = NSMutableAttributedString(string: "")
        if text.components(separatedBy: "\n").first?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")) != title {
            source.append(run(title + "\n\n", size: 22, bold: true))
        }
        for line in text.components(separatedBy: "\n") {
            let heading = line.prefix(while: { $0 == "#" }).count
            if (1...6).contains(heading), line.dropFirst(heading).first == " " {
                source.append(run(String(line.dropFirst(heading + 1)) + "\n", size: heading == 1 ? 22 : 15, bold: true))
            } else {
                let body = line.hasPrefix("- ") || line.hasPrefix("* ") ? "• " + String(line.dropFirst(2)) : line
                source.append(run(body.replacing("**", with: "") + "\n", size: 12))
            }
        }
        let framesetter = CTFramesetterCreateWithAttributedString(source)
        let bounds = CGPath(rect: page.insetBy(dx: 46, dy: 65), transform: nil)
        var start = 0, number = 1
        while start < source.length {
            context.beginPDFPage(nil)
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: 46, y: 800)
            CTLineDraw(CTLineCreateWithAttributedString(run("Waddleby", size: 11, bold: true, blue: true)), context)
            let frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(start, 0), bounds, nil)
            CTFrameDraw(frame, context)
            context.textPosition = CGPoint(x: 46, y: 34)
            CTLineDraw(CTLineCreateWithAttributedString(run("Page \(number)", size: 10)), context)
            context.endPDFPage()
            let used = CTFrameGetVisibleStringRange(frame)
            guard used.length > 0 else { context.closePDF(); return nil }
            start += used.length
            number += 1
        }
        context.closePDF()
        return bytes as Data
    }
}
