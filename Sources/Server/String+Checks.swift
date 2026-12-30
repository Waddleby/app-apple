import Foundation

extension Unicode.Scalar {
    /// Changes how a text reads without being seen. The same set as `invisible` on the server, which refuses a text with one.
    var hides: Bool {
        switch value {
        case 0x09, 0x0a, 0x0d: false
        case 0..<0x20, 0x7f..<0xa0, 0x061c, 0x200b, 0x200e, 0x200f, 0x2028...0x202e, 0x2060, 0x2066...0x2069, 0xfeff: true
        default: false
        }
    }
}

extension String {
    var hidesSomething: Bool { unicodeScalars.contains(where: \.hides) }
    /// Writes out what can't be seen, as the server does.
    var plainly: String { unicodeScalars.map { $0.hides ? String(format: "\\u%04x", $0.value) : String($0) }.joined() }
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
    var nonBlank: String? { isBlank ? nil : self }
}
