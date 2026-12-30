import Foundation

/// One thing the assistant does for the owner. The server decides state, order and actions.
struct WorkItem: Decodable, Identifiable, Equatable {
    /// A complete command. It is sent as it is, so nothing here has to know which engine runs the item.
    struct Command: Decodable, Equatable {
        let action, target: String
        let rev: Int
    }
    struct Actions: Decodable, Equatable {
        var stop, reopen, check, done, start: Command?
        /// Reopen can’t undo this stop.
        var final: Bool?
    }
    let id, kind, topicId, title: String
    var group, phase: String
    var line, `repeat`, promptId, messageId: String?
    var nextAt: Date?
    var actions: Actions?

    var closed: Bool { group == "closed" }
    /// What is left of an item once the server stops listing it.
    var finished: WorkItem {
        var item = self
        item.group = "closed"
        item.phase = "done"
        item.line = "Finished"
        item.nextAt = nil
        item.promptId = nil
        item.actions = nil
        return item
    }
}

struct WorkDetail: Decodable, Equatable {
    struct Step: Decodable, Equatable {
        let at: Date
        let kind, line: String
    }
    let item: WorkItem
    var detail, doneWhen, result: String?
    var unconfirmed: Bool?
    var documentIds: [String]?
    /// Newest first.
    let log: [Step]
}

struct WorkTask: Identifiable, Decodable {
    var plan: TaskPlan?
    let id: String
    let topicId: String
    let title: String
    let status: String
    let state: String
    let rev: Int
    let result: String?
    var originMessage: String?
    var turnId: String?

    var closed: Bool { state == "done" || state == "cancelled" }
}

struct TaskPlan: Decodable {
    var signal: PlanSource?
    let mode, status: String
    let detail, scheduleId: String?
    let deadline: Date?
    let ready: Bool
    let dependencies: [PlanRequirement]?
}

struct PlanRequirement: Identifiable, Decodable {
    let id, topicId, title, state, kind: String
    let rev: Int
}

struct PlanSource: Decodable {
    let kind, id, title: String
    let topicId, version: String?
    let matched, unavailable: Bool?

    var key: String { kind + "/" + id }
    var name: String {
        switch kind {
        case "monitor": "Web monitor"
        case "homeassistant": "Home Assistant"
        case "github": "GitHub"
        default: kind.capitalized
        }
    }
}

struct PlanEdit: Encodable {
    struct Reference: Encodable {
        let id: String
        let rev: Int
    }
    let mode: String
    let detail, deadline: String?
    let after: [Reference]?
    struct Signal: Encodable { let kind, id, version: String }
    var signal: Signal?
}

struct Commitment: Identifiable, Decodable {
    struct Source: Decodable {
        let kind, label: String
        let title, id, ref: String?
        let rev: Int?
    }
    var trail: [Source]?
    var checkOnly: Bool?
    var goal, waitingOn, blocker, nextStep: String?
    let id, topicId, origin, title, state: String
    let dueAt: Date
    let rev: Int
    var alsoWatch: String?
    let source, cue, notice, evidence: String?
    var active: Bool { state == "waiting" || state == "due" }
}

struct WorkChange: Encodable {
    var attention: AttentionEdit?
    var area, responsibility: String?
    var brief: RoutineEdit?
    var scenario: ScenarioEdit?
    var expense: CostEdit?
    var limits: ProjectLimits?
    var plan: PlanEdit?
    var routine: RoutineOptions?
    var link: LinkEdit?
    var restore: Int?
    var cooldown: String?
    var at: String?
    let chatId: String
    let mode: ChatPage.Mode
    var commandId = UUID().uuidString.lowercased()
    let action: String
    var target: String?
    var rev: Int?
    var title: String?
    var status: String?
    var answer: String?
}

struct LinkEdit: Encodable {
    var topicId: String
    var kind = "place"
    var title = ""
    var reference = ""
    var source = ""
}
