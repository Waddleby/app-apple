import Foundation

struct DayPlan: Decodable {
    struct Capacity: Decodable {
        struct Block: Decodable, Identifiable {
            let id, topicId, title, basis: String
            let rev, minutes: Int
            let start: Date?
        }
        let known: Bool
        let free, needed: Int
        let blocks: [Block]
    }
    var capacity: Capacity?
    var suggestions: [Opportunity]?
    var hiddenSuggestion: Opportunity?
    struct Focus: Decodable {
        let title, reason: String
        let window, taskId: String?
        var detail: String { [window, reason].compactMap { $0 }.joined(separator: " · ") }
    }
    var focus: Focus?
    struct Brief: Decodable {
        let period: String
        let refresh: Date
        let changes, finished, upcoming: [String]
    }

    var brief: Brief?
    struct Item: Identifiable, Decodable {
        let id, kind, topicId, group, title: String
        let project, when: String?
        var starter: String?
        let rev: Int?
        let moves: [String]?
        var key: String { kind + "/" + id }
    }

    let day, zone: String
    let ends: Date
    let items: [Item]
}
