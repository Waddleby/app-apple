import Foundation

struct AttentionProfile: Decodable {
    var adaptive: Bool?
    var meetingLead: Int?
    var learned: [LearnedPreference]?
    var hoursSet: Bool?
    struct Rule: Decodable { let mode: String; var digest: String? }
    let rev: Int
    let days: [String]
    let start, end: String
    let quietStart, quietEnd, loginCodes: String
    let areas: [String: Rule]
}

struct AttentionEdit: Encodable {
    let mode: String
    var account: String?
    var area, digest: String?
    var days: [String]?
    var start, end: String?
    /// The complete list for a GitHub account. Nil leaves it unchanged.
    var repositories: [RepositoryArea]?
}

struct AttentionSnooze: Decodable, Identifiable {
    let target, kind: String
    let until: Date
    var id: String { kind + "/" + target }
}

struct LearnedPreference: Decodable, Identifiable {
    let id, text, kind: String
}

struct NotificationArea: Identifiable, Decodable {
    let id, source, label, area: String
}

struct NotificationRule: Decodable, Identifiable {
    var rating: String?
    var ratingRev: Int?
    var source: String?
    var revision: Int?
    var learned: Bool?
    var why, suggestion, evidence: String?
    var related: String?
    let preference: Bool?
    let id, label, choice, messageId: String

    /// A sender, the title of a watch, a device or an issue. Without one the server sends its own ID of a channel, a mail or a notice,
    /// such as "slack:C0EXAMPLE", which says nothing to anyone.
    var name: String? { label.wholeMatch(of: /[a-z0-9_]+:[^\s\/@]+/) == nil ? label.nonBlank : nil }
}

struct DeliveryRule: Decodable, Identifiable {
    let id, connector, scope, delivery: String
    let rev: Int
}

struct ResearchRating: Decodable, Identifiable, Equatable {
    let id, topicId, messageId, detail, rating: String
    let rev: Int
    let brief: Bool
}

struct Highlight: Decodable, Identifiable {
    var seq: Int?
    var join: String?

    // Only a current conference supplied by the server gets an action.
    // Agenda text and model output can never manufacture a Join button.
    var meetingURL: URL? {
        guard kind == "meeting", let join,
              join.wholeMatch(of: /https:\/\/meet\.google\.com\/[a-z]{3}-[a-z]{4}-[a-z]{3}/) != nil
        else { return nil }
        return URL(string: join)
    }

    let id, topicId, body, kind: String
    let date: Date
}
