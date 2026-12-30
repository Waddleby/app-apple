import Foundation

/// A message points at its images with markers such as [Image 2]. The composer and the
/// bubble draw a small preview there. Everything else keeps the plain text.
nonisolated enum ImageMarker {
    static func text(_ number: Int) -> String { "[Image \(number)]" }

    /// The markers of images the message has, in order.
    static func ranges(in text: String, count: Int) -> [(range: NSRange, number: Int)] {
        guard count > 0, text.contains("[Image ") else { return [] }
        let source = text as NSString
        return pattern.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap {
            guard let number = Int(source.substring(with: $0.range(at: 1))), number <= count else { return nil }
            return ($0.range, number)
        }
    }
    private static let pattern = try! NSRegularExpression(pattern: #"\[Image ([1-6])\]"#)

    /// Whether anything is written besides the markers.
    static func hasWords(_ text: String, count: Int) -> Bool {
        let rest = NSMutableString(string: text)
        for marker in ranges(in: text, count: count).reversed() { rest.deleteCharacters(in: marker.range) }
        return !(rest as String).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Drops the markers of a removed image and gives the later ones their new number.
    static func removing(_ removed: Int, from text: String, count: Int) -> String {
        let out = NSMutableString(string: text)
        for (range, number) in ranges(in: text, count: count).reversed() where number >= removed {
            guard number == removed else { out.replaceCharacters(in: range, with: Self.text(number - 1)); continue }
            var gap = range
            let before = range.location == 0 ? " " : out.substring(with: NSRange(location: range.location - 1, length: 1))
            if NSMaxRange(range) < out.length, out.character(at: NSMaxRange(range)) == 32, before == " " || before == "\n" { gap.length += 1 }
            out.deleteCharacters(in: gap)
        }
        return out as String
    }
}
