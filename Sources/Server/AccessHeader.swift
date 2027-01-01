import Foundation

/// A key for a proxy in front of the server, such as NetBird. The proxy checks it and Waddleby never sees it.
struct AccessHeader: Codable, Equatable {
    let name: String
    let value: String

    /// What the connection itself needs can't double as the key.
    private static let taken = ["authorization", "connection", "content-length", "content-type", "cookie", "host", "if-match",
                                "origin", "te", "trailer", "transfer-encoding", "upgrade"]

    init(name: String, value: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = name.lowercased()
        guard (1...64).contains(name.utf8.count), name.wholeMatch(of: /[A-Za-z0-9_-]+/) != nil,
              !Self.taken.contains(lower), !lower.hasPrefix("sec-"), !lower.hasPrefix("x-waddleby-"),
              (1...1024).contains(value.utf8.count), value.utf8.allSatisfy({ (0x20...0x7e).contains($0) })
        else { throw ChatError.accessHeader }
        self.name = name
        self.value = value
    }
}
