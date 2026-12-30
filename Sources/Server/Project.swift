import Foundation

struct WorkTopic: Identifiable, Decodable {
    var managedPaused: Bool?
    var managedGoal: String?
    var milestonesPlanned: Bool?
    var context: TopicContext?
    var budget: ProjectBudget?
    var limits: ProjectLimits?
    var taskCount, completedCount: Int?
    var memoryVersion: Int?
    var goal, nextStep, blocker: String?
    let lastReply: Int?
    let id: String
    let title: String
    let status: String
    let pinned: Bool
    let archived: Bool
    let rev: Int
}

struct TopicContext: Decodable {
    let state: String
    var area, responsibility: String?
}

struct ProjectLimits: Codable, Equatable {
    var budget, currency, basis, start, end, airlines, lodging, required, preferences: String?
    var search: Bool?
}

struct ProjectBudget: Decodable {
    var start, end: String?
    struct Summary: Decodable, Identifiable {
        var id: String { currency }
        let currency, forecast, perPerson, estimated, selected, committed, actual: String
        let ceiling, remaining: String?
    }
    let rev, people: Int
    let items: [Expense]
    let totals: [Summary]?
}

struct Expense: Codable, Equatable, Identifiable {
    var payment: RecordPayment?
    var chargedFor: Int?
    var id: String?
    var title, amount, currency: String
    var quantity: Int
    var scope, stage: String
    var boardId, optionId, total: String?

    var input: Expense {
        Expense(title: title, amount: amount, currency: currency, quantity: quantity, scope: scope, stage: stage)
    }
}

struct CostEdit: Encodable {
    var id: String?
    var people: Int?
    var cost: Expense?
}

struct ProjectReview: Identifiable, Decodable {
    var preparation, preparedTask: String?
    var revisit: Date?
    struct Finding: Identifiable, Decodable {
        let id, kind, text: String
        let relatedTopic: String?
        let due: Date?
        var key: String { kind + "/" + id }
    }

    var id: String { topicId }
    let topicId: String
    let rev: Int
    let checked, next: Date
    let findings: [Finding]
    let dismissed, stale: Bool
}

struct ProjectWorkflow: Decodable, Identifiable {
    struct Step: Decodable {
        let label, detail, tool, account, revision: String
        let taskId: String?
        let taskRev: Int?
    }
    let id, topicId, state: String
    let rev, current: Int
    let steps: [Step]
    var canStop: Bool { ["paused", "preparing", "review", "needs input", "interrupted"].contains(state) }
}

struct ProjectDecision: Decodable, Identifiable {
    struct Version: Decodable {
        let detail: String
        let date: Date
        var reason: String?
        var effects: [String]?
    }
    var earlier: [Version]?
    var reason: String?
    var effects: [String]?
    let id, topicId, messageId, label, detail: String
    let date: Date
    let affected: Int
}

struct ProjectChoice: Decodable, Identifiable {
    let id, topicId, subject, label: String
    let rev, tasks, documents, monitors: Int
    let canUndo: Bool
}

struct Investigation: Decodable {
    var rev, running: Int?
    var summary: MessageAnchor?
    var topicId: String?
    let messageId, state: String
    let total, finished, missing: Int
    let returnAt: Date
}

struct PrivateReview: Decodable, Identifiable {
    var retryable: Bool?
    var prioritized: Bool?
    let id, name, state: String
    let rev: Int
    let editable: Bool
    var finding: String?
    var sources: [String]?
}

struct Opportunity: Decodable, Identifiable {
    var impact: ProjectImpact?
    var alternatives: [String]?
    var reason: String?
    var observed: Date?
    let id, topicId, kind, title, detail, source, evidence: String
    let relatedTopic: String?
    let rev: Int
}

struct ProjectRecord: Decodable, Identifiable {
    let original: String?
    let alerts: [RecordAlert]?
    let id, topicId, sourceId, origin, status: String
    let rev: Int
    let created: Date
    let reading, current: RecordedFacts
    let earlier: RecordedFacts?
    let priorId, question: String?
    let needsCorrection, canUndo, stale: Bool?
    let payment: RecordPayment?
    let changes: [String]?
    let file: SharedFile?
    let pages: [Int]
}

struct RecordedFacts: Decodable {
    struct Fact: Decodable { let label, value: String }
    struct Deadline: Decodable {
        let kind, when: String
        let lead: String?
    }
    let title, kind, state: String
    let reference, milestone, start, end, currency, total, paid, refunded: String?
    let facts: [Fact]?
    let deadlines: [Deadline]?
    let quotes: [String]?
}

struct RecordLink: Decodable, Identifiable, Equatable {
    let id, title: String
}

struct RecordCount: Decodable {
    let topicId: String
    let total, waiting: Int
}

struct RecordPayment: Codable, Equatable {
    let recordId: String
    let total: String?
    let paid, refunded, outstanding: String
}

struct RecordAlert: Decodable, Identifiable {
    var id: String { scheduleId }
    let scheduleId, kind, status: String
    let cutoff: Date
    let due: Date?
}

struct RecordList: Decodable {
    let version: Int
    let items: [ProjectRecord]
    var next: String?
}

enum RecordView: String, Sendable, Encodable {
    case timeline, history, review, detail
}

struct ProjectScenario: Identifiable, Decodable {
    let id, topicId: String
    let messageId: String?
    let quote: PriceQuote?
    let rev: Int
    let changed: Bool
    let plan: ScenarioPlan
    let impact: ProjectImpact
}

struct ScenarioPlan: Codable {
    var missing: PriceQuestion?
    var title: String
    var note, start, end: String?
    var costs: [Expense]?
    var drops: [String]?
}

struct ScenarioEdit: Encodable {
    var id: String?
    var rev: Int?
    let plan: ScenarioPlan
}

struct ProjectImpact: Decodable {
    struct Breakdown: Decodable, Identifiable {
        let title, currency, delta: String
        var id: String { currency + "/" + title }
    }
    var lines: [Breakdown]?
    struct Change: Decodable, Identifiable {
        var id: String { currency }
        let currency, before, after, delta: String
        let remaining: String?
    }
    var breakEven: String?
    var worthChecking: Bool?
    let direction: String
    let currencies: [Change]?
    let startDays, endDays: Int?
    let warnings: [String]?
    let blocked: Bool?
}

struct PriceQuestion: Codable {
    var title, brief, currency, scope: String
    var quantity: Int
}

struct PriceQuote: Decodable {
    let scheduleId, status: String
    let rate, source, summary: String?
    let checked: Date?
}

struct Shortlist: Decodable, Identifiable {
    struct Report: Decodable {
        let name, tradeoff, availability: String
        let price, currency, source, start, end: String?
    }

    struct Point: Decodable {
        let observed: Date
        let price, currency, availability: String
    }

    struct Choice: Decodable, Identifiable {
        let id, state: String
        var feedbackRev: Int?
        var outcome, reason: String?
        var impact: ProjectImpact?
        let fit: String?
        let current: Bool
        let observed: Date
        let report: Report
        let history: [Point]?
    }

    let changed: Bool?
    let id, topicId, messageId, title, category, basis: String
    let rev: Int
    let options: [Choice]
}
