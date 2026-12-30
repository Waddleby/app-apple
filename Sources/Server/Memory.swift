import Foundation

struct ChatMemory: Decodable, Equatable {
    var book: String?
    let version: Int
    let notes: [MemoryNote]
}

struct MemoryNote: Identifiable, Decodable, Equatable {
    var lesson, recalledAt: String?
    var profilePage, concise: String?
    var savedBy: String?
    var area: String?
    var examples: [String]?
    var category, origin, sourceTopic, observed, expires: String?
    var revision, evidence: Int?
    var disputed: Bool?
    let id: String
    let body: String
}

struct MemoryChange: Encodable {
    var area: String?
    var topicId: String?
    var category: String?
    enum Action: String, Encodable {
        case add, edit, forget, decline
        case forgetSource = "forget_source"
        var removes: Bool { self != .add && self != .edit }
    }
    let chatId: String
    let version: Int
    let action: Action
    let id: String
    let body: String?
}

struct LearningEvent: Identifiable, Decodable {
    let id, kind: String
    let at: Date
    let noteId, skillId, explanation: String?
}

struct PersonalSkill: Decodable, Identifiable {
    let id, topicId, title, body, state: String
    let rev, uses: Int
    var rating: String?
}

struct KnowledgeEdge: Identifiable, Decodable {
    let id, topicId, src, subject, relation, dst, object, proof, certainty: String
    let rev: Int
    let observed: Date
    let correction: String?
    let hidden: Bool?
    var label: String { [subject, relation, object].joined(separator: " · ") }
}

struct ContactProfile: Decodable, Identifiable {
    struct Fact: Decodable { let kind, detail: String }
    let id, name: String
    let organization, note: String?
    let rev: Int
    let identities: [String]
    let activity: [Fact]
}

struct MatterNode: Decodable, Identifiable {
    let id, topicId, cluster, kind, ref, label, source: String
    let rev: Int
    let independent: Bool
    let priority, linked: Bool?
    let promises, related: [String]?
    var title: String { label.isEmpty ? ref : label }
    var origin: String { source + " · " + ref }
}

struct MatterReport: Decodable, Identifiable {
    let id, phase, summary: String
    let issue, person: String?
    let at: Date
    let duplicate: Bool
}
