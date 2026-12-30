import Foundation

struct ActivitySnapshot: Decodable {
    struct Stage: Decodable {
        let attempts, reported, tokens, reads: Int
        let medianMs: Int?
    }

    struct Comparison: Decodable {
        let both, onlyRule, onlyModel, unassessed: Int
    }

    var routing, investigations: Stage?
    var findings: Int?
    var comparison: Comparison?

    struct Calls: Decodable {
        let attempts, busy, unknownUsage, recovered, screenings, notices, pushAttempts, accepted: Int
        let returned, failed, uncertain, retries: Int?
    }

    struct Source: Decodable {
        let source, status: String
        let connected: Bool
        let pending, filtered, gaps: Int
        let readAt, gapAt: Date?
        let lastGap: String?
    }

    var calls: Calls?
    var sources: [Source]?
    let updatesUsed, scheduleRuns, connectorRuns: Int
    let scheduledAI, connectorChecks: Bool
    let pendingWakes: Int?
    var receivedEvents, screenedOut, directEvents, triageTokens: Int?
    let items: [ActivityEvent]
    let timeZone, day: String
    let backgroundRuns, tokens, reported, waitingInputs: Int
    let quiet: Bool
}

struct ActivityEvent: Decodable, Identifiable {
    struct Details: Decodable {
        let model, taskId, reason, resource: String?
        var stage, finding, role, tier, effort: String?
        var memoryReads, memorySearches, contextReads: Int?
        var evidenceCount, revision: Int?
        var evidenceSources: [String]?
        let groupSize: Int?
        let priority, critical: Bool?
        var triage, triageVote: String?
        var triageTokens: Int?
        var stoppedAt: String?
        var setupMs, firstEventMs, providerRetries, modelRounds: Int?
        var contextBytes, instructionBytes, toolBytes: Int?
        let tokens, input, output, cached, searches, reads, updates, firstPreviewMs: Int?
        let actions: [String]?
        let interactive: Bool?
    }
    let id, topicId, kind, state: String
    let startedAt: Date
    let durationMs: Int?
    let details: Details?
}

struct MessageTrace: Decodable {
    struct Step: Decodable {
        let kind, name: String
        let input, output: [String: String]?
        let startMs: Int
        let durationMs: Int?
        let failed: Bool?
    }
    struct Attempt: Decodable {
        let kind, outcome, disposition: String
        let recovered: Bool
        let startedAt: Date
        let offsetMs: Int
        let durationMs: Int?
        let metrics: ActivityEvent.Details
        let steps: [Step]
        let profiles: [String]?
        let actions: [String]?
    }
    let messageId, topicId: String
    let input, output: String?
    let attempts: [Attempt]
}

struct UsageReport: Decodable {
    struct Agent: Decodable {
        let model, tier, effort: String
        let promotional: Bool
        let totals: Row
    }
    let agents: [Agent]
    struct Row: Decodable, Identifiable {
        let name: String
        let calls, busy, reported, detailed, errors, pending, tokens, uncached, cached, output, grouped: Int
        var firstMs, medianMs, p95Ms: Int?
        var id: String { name }
        var valid: Bool {
            !name.isEmpty && name.utf8.count <= 160 &&
            [calls, busy, reported, detailed, errors, pending, tokens, uncached, cached, output, grouped].allSatisfy { $0 >= 0 } &&
            detailed <= reported && reported <= calls && pending <= calls
        }
    }

    struct Source: Decodable, Identifiable {
        let name: String
        let received, calls, tokens, critical, silent, deferred, delivered, findings, useful, dismissed, pending, failed: Int
        var id: String { name }
    }
    let days: Int
    let zone, start, end: String
    let total, direct: Row
    let daily, roles, models, background: [Row]
    let sources: [Source]

    func validate(days: Int) -> Bool {
        guard agents.allSatisfy(\.totals.valid), self.days == days, daily.count == days, daily.first?.name == start, daily.last?.name == end,
              [total, direct].allSatisfy(\.valid), Set(sources.map(\.id)).count == sources.count else { return false }
        return [daily, roles, models, background].allSatisfy { group in
            Set(group.map(\.id)).count == group.count && group.allSatisfy(\.valid)
        }
    }
}

struct DecisionLabReport: Decodable {
    struct Feedback: Decodable {
        struct Trend: Decodable {
            let kind: String
            let current, previous: Int
        }
        let trends: [Trend]?
        let helpful, dismissed, usefulSkills, pausedSkills, replies, reported, tokens: Int
        var medianMs: Int?
    }
    var feedback: Feedback?
    var silent: [String: Int]?
    struct Evaluation: Decodable, Hashable {
        struct Scenario: Decodable, Identifiable, Hashable {
            let id, area, input, expected, actual: String
            var passed: Bool { expected == actual }
        }
        let version, passed: Int
        let cases: [Scenario]
    }
    var evaluation: Evaluation?
    struct Trial: Decodable {
        let kept, groups, risks, unverified: Int
    }
    struct Event: Decodable, Identifiable {
        let id, source, resource, state, reason, pattern, vote: String
        let at: Date
        let examples, group, instructionBytes, contextBytes, toolBytes: Int
        let elapsedMs: Int?
        let critical, priority, marked, canMark: Bool
    }
    let days, observations, replaced, direct, flagged, compared, scored, calls, reported, tokens, screening: Int
    let medianMs: Int?
    let baseline, adaptive, scorer: Trial
    let recent: [Event]
    let next: String?
}
