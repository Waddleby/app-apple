import Foundation

struct ConnectorHealth: Decodable, Identifiable, Equatable {
    var area: String?
    var reads: String?
    let id, name, status: String
    let gaps: Int
    var since, recoveredAt, readAt, seenAt: Date?
}

struct ContextLink: Identifiable, Decodable {
    let id, topicId, kind, title, reference: String
    let source: String?
    let rev: Int
    let inactive: Bool?
}

struct AppCatalog: Decodable {
    struct Setup: Decodable, Identifiable {
        let service, title, symbol, warning, description, authorization: String
        var id: String { service }
        struct Profile: Decodable, Identifiable {
            let id, label, summary: String
            let connected: Bool
        }
        let profiles: [Profile]
    }
    let setups: [Setup]?
    struct Entry: Decodable, Identifiable {
        let id, service, label, title, symbol: String
        let warning: String?
        let events: Bool?
        let actions, writes: [String]?
        let revision: String?
        let tools, reads, review: Int
        let poll: Bool
        let issue: String?
    }
    let settings: Bool
    let items: [Entry]
}

/// What Pip filed without a screen of its own, and who decided it.
struct LinkedFacts: Decodable {
    struct Day: Decodable { let mode, origin: String; var detail: String? }
    struct Account: Decodable, Identifiable {
        let id, area, origin: String
        /// Only a GitHub account has this list.
        var repositories: [RepositoryArea]?
    }
    let day: Day
    let accounts: [Account]
}

/// The area of one repository, or of all repositories of an owner, written as owner/*.
/// An empty area keeps it out of every area.
struct RepositoryArea: Codable, Equatable {
    static let limit = 64
    let name, area: String
}
