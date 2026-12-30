import Foundation

extension URL {
    /// Only secure pages with a real address open from a card.
    var isWebPage: Bool { scheme == "https" && host()?.isEmpty == false && user() == nil }
    /// Where a link leads, short enough to read.
    var site: String { (host() ?? "").replacing(/^www\./, with: "") }

    static func externalHTTPS(_ raw: String) -> URL? {
        guard let url = URL(string: raw, encodingInvalidCharacters: false),
              url.scheme == "https", url.host()?.isEmpty == false,
              url.user() == nil, url.password() == nil else { return nil }
        return url
    }
}
