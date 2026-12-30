import SwiftUI
import UniformTypeIdentifiers

/// A part of what was copied, in reading order.
nonisolated enum CopiedPiece {
    case text(String)
    case image(AttachmentSource)
}

nonisolated struct CopiedItem {
    var text: String?
    var html: String?
    /// In the format it was copied in. A screenshot also offers an uncompressed copy.
    var image: Data?
    /// Rich text that contains its images, for example from Notes.
    var richText: Data?

    static let imageTypes = [UTType.png, .jpeg, .heic, .gif, .webP, .tiff].map(\.identifier)

    /// A browser copies an image with its address, and an <img> alone in the HTML.
    /// A copied message has its text and images there. Spreadsheets and documents
    /// add a picture of their own text, and there only the text is meant.
    var pieces: [CopiedPiece] {
        let words = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let image else {
            if let richText, let pieces = Self.pieces(in: richText) { return pieces }
            return text.map { [.text($0)] } ?? []
        }
        let picture = CopiedPiece.image(.image(image))
        guard !words.isEmpty, let text else { return [picture] }
        if let html, let tag = html.range(of: "<img\\b[^>]*>", options: [.regularExpression, .caseInsensitive]) {
            let all = Self.letters(html)
            guard !all.isEmpty else { return [picture] }
            var place = text.endIndex
            let again = html.range(of: "<img\\b", options: [.regularExpression, .caseInsensitive], range: tag.upperBound..<html.endIndex)
            // Only then is it certain where the image was.
            if again == nil, all == text.filter({ !$0.isWhitespace }) {
                var before = Self.letters(String(html[..<tag.lowerBound])).count
                place = text.startIndex
                while before > 0 {
                    if !text[place].isWhitespace { before -= 1 }
                    place = text.index(after: place)
                }
            }
            return [.text(String(text[..<place])), picture, .text(String(text[place...]))].filter {
                if case .text("") = $0 { false } else { true }
            }
        }
        let scheme = words.contains(where: \.isWhitespace) ? nil : URL(string: words)?.scheme?.lowercased()
        return ["http", "https", "data", "blob"].contains(scheme) ? [picture] : [.text(text)]
    }

    private static func letters(_ html: String) -> String {
        var out = html.replacingOccurrences(of: "(?s)<!--.*?-->|<(head|style|script)\\b.*?</\\1>|<[^>]*>", with: "", options: [.regularExpression, .caseInsensitive])
        for (name, sign) in [("&nbsp;", " "), ("&#160;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
            out = out.replacingOccurrences(of: name, with: sign)
        }
        return out.filter { !$0.isWhitespace }
    }

    private static func pieces(in richText: Data) -> [CopiedPiece]? {
        guard let text = try? NSAttributedString(data: richText, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil) else { return nil }
        var found: [CopiedPiece] = [], images = false
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard value != nil else { found.append(.text(text.attributedSubstring(from: range).string)); return }
            guard let file = (value as? NSTextAttachment)?.fileWrapper, let data = file.regularFileContents,
                  let name = file.preferredFilename, let type = UTType(filenameExtension: (name as NSString).pathExtension), type.conforms(to: .image)
            else { return }
            images = true
            found.append(.image(.image(data)))
        }
        return images ? found : nil
    }
}

nonisolated extension ImageMarker {
    /// Joins copied text and images, with a space between a marker and a word.
    static func joined(_ pieces: [CopiedPiece], first: Int, before: Character?, after: Character?) -> String {
        var out = "", number = first
        func open(_ last: Character?) -> Bool { last.map { !$0.isWhitespace } ?? false }
        var closing = false
        for piece in pieces {
            switch piece {
            case .text(let text):
                if closing, let start = text.first, !start.isWhitespace { out += " " }
                out += text
                closing = false
            case .image:
                if open(out.last ?? before) { out += " " }
                out += Self.text(number)
                number += 1
                closing = true
            }
        }
        if closing, after.map({ !$0.isWhitespace || $0.isNewline }) ?? true { out += " " }
        return out
    }
}

#if os(macOS)
extension NSPasteboard {
    /// Copied image files, or text and images in their order. Empty if a plain paste will do.
    var piecesWithImages: [CopiedPiece] {
        let files = readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]
        ]) as? [URL] ?? []
        if !files.isEmpty { return files.map { .image(.file($0)) } }
        let items = (pasteboardItems ?? []).filter { !$0.types.contains(.fileURL) }.map { item in
            CopiedItem(text: item.string(forType: .string), html: item.string(forType: .html),
                       image: CopiedItem.imageTypes.lazy.compactMap { item.data(forType: .init($0)) }.first,
                       richText: item.data(forType: .init(UTType.flatRTFD.identifier)))
        }
        return items.withImages
    }
}
#else
extension UIPasteboard {
    var mayHaveImages: Bool { hasImages || contains(pasteboardTypes: [UTType.flatRTFD.identifier]) }

    var piecesWithImages: [CopiedPiece] {
        guard mayHaveImages else { return [] }
        return (0..<numberOfItems).map { index in
            func data(_ type: String) -> Data? { self.data(forPasteboardType: type, inItemSet: [index])?.first }
            let words = values(forPasteboardType: UTType.utf8PlainText.identifier, inItemSet: [index])?.first
            return CopiedItem(text: words as? String ?? (words as? Data ?? data(UTType.utf8PlainText.identifier)).map { String(decoding: $0, as: UTF8.self) },
                              html: data(UTType.html.identifier).map { String(decoding: $0, as: UTF8.self) },
                              image: CopiedItem.imageTypes.lazy.compactMap(data).first, richText: data(UTType.flatRTFD.identifier))
        }.withImages
    }
}
#endif

nonisolated extension [CopiedItem] {
    var withImages: [CopiedPiece] {
        let pieces = flatMap(\.pieces)
        return pieces.contains { if case .image = $0 { true } else { false } } ? pieces : []
    }
}
