import Foundation

struct ServerMessage: Identifiable, Decodable, Equatable {
    struct Quote: Decodable, Equatable {
        let id: String
        let seq: Int
        var text, correctionFor: String?
    }
    var call: CallInfo?
    var callId: String?
    var quote: Quote?
    var widget: Widget?
    /// Jobs in the shared browser that stand under this message.
    var jobs: [BrowserWork]?
    /// The job in the shared browser that this earlier message is a summary of.
    var browsed: BrowserWork?
    /// The job in the shared browser that this message has the complete result of.
    var session: BrowserWork?
    var loginCode: LoginCode?
    var brief: MessageBrief?
    var steeredInto: String?
    var hasSources: Bool?
    var memoriesSaved, memoriesSuggested: Int?

    var memoryReceipt: String? {
        guard author == .assistant else { return nil }
        var parts = [String]()
        if let count = memoriesSaved, count > 0 {
            parts.append(count == 1 ? "1 memory saved" : "\(count) memories saved")
        }
        if let count = memoriesSuggested, count > 0 {
            parts.append(count == 1 ? "1 memory suggested" : "\(count) memories suggested")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    var rev = 0
    var canRetry, retrying: Bool?
    /// When the reply to this message took long and went on beside the conversation.
    var movedAt: Date?
    var file: SharedFile?
    var moreImages: [SharedFile]?
    var records: [RecordLink]?
    enum Author: String, Decodable { case owner, assistant }
    enum State: String, Decodable { case queued, running, completed, failed, historical = "stored" }
    let id: String
    let seq: Int
    let author: Author
    let body: String
    let createdAt: Date
    var state: State?
    var replyTo: String?
    var fromMainChat: Bool?
    var destinations: [String: MessageAnchor]?
    var forwardedFrom: MessageAnchor?
    var topicLinks: [String]?
    struct BriefLink: Decodable, Equatable, Identifiable {
        let id, kind: String
    }
    var documents: [SavedDocument]?
    var briefLinks: [BriefLink]?
    var scheduleLinks: [ScheduleLink]?
    /// What this message asked. The list of the page is newer.
    var prompts: Prompts?
    var topicId: String?

    var waiting: Bool { state == .queued || state == .running }
}

struct MessageAnchor: Decodable, Equatable {
    let id: String
    let seq: Int
    var request: Bool?
}

struct MessageBrief: Decodable, Equatable {
    var morning: Bool?
    let title, day: String
    let sections: [Section]

    struct Section: Decodable, Equatable {
        let title: String
        let items: [Item]
    }

    struct Item: Decodable, Equatable {
        let text, kind: String
        var id, topicId, action: String?
        /// The notifications this line is about. Missing from a server before contract 1.18.
        var updates: [String]?
    }
}

struct CallInfo: Decodable, Equatable {
    let seconds: Int
    let summary: String
    let summarized: Bool
}

struct CallRecord: Codable {
    struct Turn: Codable {
        let owner: Bool
        let startMs: Int
        let text: String
    }
    let id, chatId: String
    let topicId: String?
    let seconds: Int
    let turns: [Turn]
}

/// Only ever held in memory. The server deletes it at the same time.
struct LoginCode: Decodable, Equatable {
    let code: String
    let expiresAt: Date
}

struct ReplyEvidence: Decodable {
    struct Source: Decodable {
        let kind, title, status, excerpt: String
        let date: Date
    }
    let messageId, topicId: String
    let items: [Source]
    let unavailable: Int
}

struct SavedDocument: Decodable, Identifiable, Equatable {
    struct Sheet: Decodable, Equatable {
        let header: [String]
        let first: Int
        let rows: [[String]]
    }
    var tables: [Sheet]?
    var editableBody: String?
    var addedLinks, removedLinks: [String]?
    var outdated, following, updating, research: Bool?
    var checked: Date?
    var source, sourceId: String?
    var links: [String]?
    var rev, current: Int?
    var saved: Date?
    let id, topicId, title: String
    let body: String?
}
