import Foundation

extension URL {
    /// Only secure pages with a real address open from a card.
    var isWebPage: Bool { scheme == "https" && host()?.isEmpty == false && user() == nil }
    /// Where a link leads, short enough to read.
    var site: String { (host() ?? "").replacing(/^www\./, with: "") }

    /// What a link in a text may open. Everything else stays text.
    var opensFromText: Bool {
        ["http", "https"].contains(scheme?.lowercased()) && host()?.isEmpty == false && user() == nil && password() == nil
    }

    static func externalHTTPS(_ raw: String) -> URL? {
        guard let url = URL(string: raw, encodingInvalidCharacters: false),
              url.scheme == "https", url.host()?.isEmpty == false,
              url.user() == nil, url.password() == nil else { return nil }
        return url
    }
}

extension String {
    /// Bold, code and links within a line, as the server writes them.
    var inlineMarkdown: AttributedString? {
        guard var text = try? AttributedString(markdown: self, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return nil }
        for run in text.runs where run.link?.opensFromText == false { text[run.range].link = nil }
        return text
    }

    /// Where its links lead, each once.
    var linkedPages: [URL] {
        guard contains("://"), let text = inlineMarkdown else { return [] }
        return text.runs.compactMap(\.link).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
