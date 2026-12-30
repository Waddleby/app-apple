import Foundation

struct WorkSchedule: Decodable, Identifiable {
    var visitedSites: [String]?
    var searchQueries, sourceLinks: [String]?
    var recordId: String?
    var managed: Bool?
    var parts: [String]?
    var finishedParts: Int?
    let stopWhen: String?
    let expiresAt: Date?
    let checksLeft: Int?
    let id, topicId, kind, detail, cadence, zone: String
    let dueAt: Date?
    let rev: Int
    let running: Bool
}

struct ScheduleActivity: Decodable, Identifiable {
    var failure: String?
    var retryRev, retries, completedParts, totalParts: Int?
    var findings, documentId: String?
    var visitedSites: [String]?
    var searchQueries, sourceLinks: [String]?
    let id, topicId, detail, outcome: String
    let startedAt, scheduledFor: Date
    var scheduleId, kind, cadence: String?
}

struct ScheduleLink: Decodable, Identifiable, Equatable {
    var visitedSites: [String]?
    var searchQueries, sourceLinks: [String]?
    let id, topicId, kind, cadence, detail, outcome: String
    let when: Date?
    let delivery: Bool
}

struct WebMonitor: Decodable, Identifiable {
    struct Reading: Decodable, Identifiable {
        let id, reason: String
        let at: Date
        let value, source, summary: String?
        let matched: Bool
    }
    let id, topicId, title, detail, compare, status: String
    let unit, threshold, reason, value, taskId: String?
    let endsAt: Date
    let dueAt, checked: Date?
    let running: Bool
    let rev: Int
    let `repeat`: Bool
    let history: [Reading]?
}

struct BriefPlan: Decodable, Identifiable {
    var area: String?
    var trigger, condition, delivery, focus, outcome: String?
    var lastCheck, lastDelivery: Date?
    let id, topicId, title, at, window: String
    let days, sections: [String]
    let rev: Int
    var nextAt: Date?
}

struct RoutineEdit: Encodable {
    var area: String?
    let action: String
    var id: String?
    var rev: Int?
    let title, trigger: String
    var at: String?
    var days: [String]?
    let window: String
    let sections: [String]
    let condition, delivery, focus: String
}

struct RoutineOptions: Codable, Equatable {
    var match: String?
    var guards, unless: [String]?
    var transition, window, days, assess: String?
}

struct RoutineIdea: Decodable, Identifiable {
    let id, topicId, detail, cadence: String
    let rev: Int
    struct Example: Decodable {
        let at: Date
        let request: String
    }
    let examples: [Example]
}

struct HomeWatch: Decodable, Identifiable {
    var routine: RoutineOptions?
    var since: Date?
    let id, topicId, messageId, title: String
    let conditions: [String]
    let hold, cooldown, rev: Int
    let expires, last: Date?
    let paused: Bool
}

extension WorkSchedule {
    var link: ScheduleLink {
        ScheduleLink(visitedSites: visitedSites, searchQueries: searchQueries, sourceLinks: sourceLinks, id: id, topicId: topicId, kind: kind, cadence: cadence, detail: detail,
                     outcome: running ? "running" : "scheduled", when: dueAt, delivery: false)
    }
}

extension ScheduleActivity {
    var link: ScheduleLink? {
        guard let scheduleId, let kind, let cadence else { return nil }
        return ScheduleLink(visitedSites: visitedSites, searchQueries: searchQueries, sourceLinks: sourceLinks, id: scheduleId, topicId: topicId, kind: kind, cadence: cadence,
                            detail: detail, outcome: outcome, when: scheduledFor, delivery: outcome == "delivered")
    }
}

extension ScheduleLink {
    // Deliveries are receipts. Confirmations track edits and state changes on
    // the workspace stream even if their original message isn't fetched again.
    func resolved(in workspace: ChatWorkspace?) -> ScheduleLink {
        if kind == "monitor", !delivery, let monitor = workspace?.monitors?.first(where: { $0.id == id }) {
            return ScheduleLink(id: id, topicId: topicId, kind: kind, cadence: cadence, detail: monitor.title,
                                outcome: monitor.running ? "running" : monitor.status, when: monitor.dueAt, delivery: false)
        }
        guard !delivery, let workspace else { return self }
        let schedules = workspace.schedules ?? []
        if let active = schedules.first(where: { $0.id == id }) { return active.link }
        if outcome == "scheduled" || outcome == "running" || outcome == "deferred" || outcome == "failed" {
            if cadence == "once", let run = workspace.scheduleActivity?.first(where: { $0.scheduleId == id && $0.topicId == topicId }) {
                return ScheduleLink(visitedSites: run.visitedSites, searchQueries: run.searchQueries, sourceLinks: run.sourceLinks, id: id, topicId: topicId, kind: kind, cadence: cadence, detail: run.detail,
                                    outcome: run.outcome, when: run.scheduledFor, delivery: false)
            }
            if outcome == "deferred" { return self }
            return ScheduleLink(id: id, topicId: topicId, kind: kind, cadence: cadence,
                                detail: detail, outcome: "cancelled", when: when, delivery: false)
        }
        return self
    }
}
