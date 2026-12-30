import Foundation

struct ChatWorkspace: Decodable {
    var work: [WorkItem]?
    struct Assignment: Identifiable, Decodable {
        let id, title, source: String
        let due: String?
        var note: String { [source, due.map { "Due " + $0 }].compactMap { $0 }.joined(separator: " · ") }
    }
    var assignments: [Assignment]?
    var knowledge: [KnowledgeEdge]?
    var workflows: [ProjectWorkflow]?
    var people: [ContactProfile]?
    var matterNodes: [MatterNode]?
    var reports: [MatterReport]?
    var routineIdeas: [RoutineIdea]?
    var learning: [LearningEvent]?
    struct ActiveBrief: Decodable, Identifiable {
        let id, topicId, kind: String
    }
    var setupTurn: String?
    var activeBriefs: [ActiveBrief]?
    var identity: AssistantIdentity?
    var attention: AttentionProfile?
    var notificationAreas: [NotificationArea]?
    var briefPlans: [BriefPlan]?
    var snoozes: [AttentionSnooze]?

    func snoozed(_ kind: String, _ target: String) -> Bool {
        snoozes?.contains { $0.kind == kind && $0.target == target && $0.until > .now } == true
    }

    var investigations: [Investigation]?
    var hiddenTips: [String]?
    var personalSkills: [PersonalSkill]?
    var researchRatings: [ResearchRating]?
    var records: [RecordCount]?
    var reviews: [ProjectReview]?
    var choices: [ProjectChoice]?
    var scenarios: [ProjectScenario]?
    var opportunities: [Opportunity]?
    var shortlists: [Shortlist]?
    var planSources: [PlanSource]?
    var monitors: [WebMonitor]?
    var projectDecisions: [ProjectDecision]?
    var links: [ContextLink]?
    var connections: [ConnectorHealth]?
    var files: [SharedFile]?
    var commitments: [Commitment]?
    var highlights: [Highlight]?
    var deliveryRules: [DeliveryRule]?
    var notifications: [NotificationRule]?
    var documents: [SavedDocument]?
    var watches: [HomeWatch]?
    /// The newest state of cards that can change after their reply.
    var widgets: [Widget]?
    var browserWork: [BrowserWork]?
    var initiative: String?
    var paused: Bool?
    var schedules: [WorkSchedule]?
    var scheduleActivity: [ScheduleActivity]?
    var version: Int
    let topics: [WorkTopic]
    let tasks: [WorkTask]
}

struct AssistantIdentity: Decodable, Equatable {
    let name, color: String
    let rev: Int
}
