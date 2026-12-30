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
    /// Bold, code and links within a line, as the server writes them. A link with the address of another site as its name stays text.
    var inlineMarkdown: AttributedString? {
        guard var text = try? AttributedString(markdown: self, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return nil }
        for (link, range) in text.runs[\.link] {
            guard let link else { continue }
            let name = String(text[range].characters).trimmingCharacters(in: .whitespaces).lowercased()
            let named = name.hasPrefix("www.") ? "https://" + name : name
            let honest = !named.contains("://") || URL(string: named)?.site == link.site.lowercased()
            if !link.opensFromText || !honest { text[range].link = nil }
        }
        return text
    }
}
