import Foundation

// What the owner reads about an event. The server sends short fixed words.
extension ActivityEvent {
    var scheduled: Bool { ["reminder", "followup", "research", "monitor", "recurring"].contains(kind) }
    var asksOwner: Bool {
        ["question", "approval", "elsewhere", "ask_feedback", "coding_question", "ask_permission", "booking_draft", "connector_write"].contains(kind)
    }
    var runsInBackground: Bool {
        scheduled || kind == "task" && details?.interactive == false
            || ["voice_request", "worker", "callback", "reflection", "morning", "meeting", "preparation", "connector_event"].contains(kind)
    }

    var label: String { presentation.label }
    var icon: String { presentation.icon }

    private typealias Presentation = (label: String, icon: String)

    private var presentation: Presentation {
        if kind == "connector_event" { return connectorPresentation }
        return Self.presentations[kind] ?? ("Recurring check", "repeat")
    }

    private var connectorPresentation: Presentation {
        if let finding = details?.finding.flatMap({ Self.findings[$0] }) { return finding }
        if details?.critical == true { return ("Critical update", "bolt.fill") }
        return details?.stage == "investigate" ? ("Investigation", "magnifyingglass") : ("Connector update", "bolt.horizontal.circle")
    }

    private static let findings: [String: Presentation] = [
        "conflict": ("Conflicting information", "arrow.triangle.branch"),
        "opportunity": ("Possible next step", "lightbulb"),
        "uncertain": ("Possible connection", "questionmark.circle"),
        "resolved": ("Issue resolved", "checkmark.circle"),
        "update": ("Related update", "link")
    ]

    private static let presentations: [String: Presentation] = [
        "worker": ("Private investigation", "magnifyingglass"),
        "callback": ("Investigation follow-up", "bubble.left"),
        "reflection": ("Memory review", "brain"),
        "morning": ("Morning brief", "sunrise"),
        "meeting": ("Meeting brief", "person.2"),
        "preparation": ("Meeting research", "calendar.badge.clock"),
        "task": ("Task", "checklist"),
        "continuation": ("Follow-up to your decision", "arrowshape.turn.up.left"),
        "forward": ("Update from Main Chat", "arrowshape.turn.up.right"),
        "approval": ("Approval", "hand.raised"),
        "connector_write": ("Approval", "hand.raised"),
        "ask_permission": ("Permission request", "hand.raised"),
        "question": ("Question", "questionmark.bubble"),
        "ask_feedback": ("Question", "questionmark.bubble"),
        "elsewhere": ("Coding agent", "terminal"),
        "coding_question": ("Coding agent", "terminal"),
        "booking_draft": ("Booking date mismatch", "calendar.badge.exclamationmark"),
        "reminder": ("Reminder", "bell"),
        "followup": ("Scheduled follow-up", "calendar.badge.clock"),
        "research": ("Web research", "globe"),
        "monitor": ("Web monitor", "binoculars"),
        "voice_request": ("Voice request", "waveform"),
        "reply": ("Chat reply", "bubble.left")
    ]

    var outcome: String {
        switch state {
        case "deferred": "Saved for morning brief"
        case "silent" where details?.reason == "worker_updated": "Routed privately"
        case "done": "Completed"
        case "ready": "Prepared"
        case "silent" where details?.reason == "triage_context": "Kept as context"
        case "silent": ["duplicate", "duplicate_finding"].contains(details?.reason ?? "") ? "Already reported" : "No update"
        case "delivered" where details?.reason == "forwarded": "Added to topic"
        case "pending": "Needs your input"
        case "declined" where kind == "booking_draft": "Dismissed"
        default: state.capitalized
        }
    }

    func triageNote(_ route: String) -> String? {
        switch route {
        case "pending" where state == "queued": "Waiting for the next batch"
        case "checking" where state == "queued": "Checking relevance"
        case "budget": "No quick checks were left. Pip looked at this directly."
        case "fallback": "The quick check wasn’t sure, so Pip looked at this."
        case "local": "Grouped locally"
        default: nil
        }
    }

    var explanation: String? {
        details?.reason.flatMap { Self.explanations[$0] } ?? (state == "failed" ? "The run ended without a usable result." : nil)
    }

    private static let explanations = [
        "investigate": "A quick check found a reason to look at related records.",
        "scheduled_return": "The investigation reports back at the agreed time.",
        "waiting_for_change": "Pip is waiting for news or a correction from you.",
        "worker_updated": "Sent the update to the investigation that requested it.",
        "forwarded": "Added context to this topic without sending an alert.",
        "triage_context": "Kept for up to 24 hours to help assess the next change.",
        "duplicate_finding": "Pip already compared the current versions of these records.",
        "sunday": "Your delivery rule saves routine news for Sunday.",
        "brief": "Your delivery rule saves routine news for the morning brief.",
        "important_only": "Your delivery rule keeps only timely or urgent alerts.",
        "triage_noise": "A quick check filtered out a routine change.",
        "familiar": "Normal for this time of day.",
        "replaced": "A newer reading arrived before this one needed an AI check.",
        "muted": "Muted by your notification preference.",
        "await_repeat": "Waiting for another occurrence within 24 hours.",
        "less_often": "You asked to include these in your brief.",
        "learned_brief": "You found similar updates less useful. Reset this in Notifications.",
        "research_brief": "Moved to the brief because of your research feedback.",
        "frequency": "You asked for fewer alerts, so this one went to the brief.",
        "dismissed": "You dismissed this update.",
        "recovery_stale": "Discarded, because something changed during a restart.",
        "invalid_decision": "The quick check wasn’t sure, so no alert was sent.",
        "superseded": "The source changed before this was sent.",
        "unverified": "The source could no longer confirm this condition.",
        "inactive": "The account or conversation is no longer active.",
        "quiet_hours": "Held for the morning brief during quiet hours.",
        "background": "This could wait, so it’s saved for the brief.",
        "paused": "Background work was paused before this was sent.",
        "timely": "This update needed timely attention.",
        "immediate_safety": "Urgent, because someone’s safety could be at risk.",
        "irreversible_loss": "Urgent, because something could be lost for good.",
        "check_again": "Nothing yet. Pip checks again tomorrow.",
        "check_limit": "This follow-up reached its check or time limit.",
        "expired": "The time to act passed before the check could finish.",
        "no_update": "The check found nothing new to share.",
        "duplicate": "Nothing new since an earlier update.",
        "commit_failed": "Couldn’t save the result. Nothing was changed.",
        "lease_expired": "This check stopped responding and wasn’t repeated.",
        "busy": "Pip was still busy after another try.",
        "overloaded": "The AI service was busy. Try again in chat.",
        "timeout": "Pip didn’t finish in time.",
        "unavailable": "Pip didn’t respond."
    ]

    typealias Fact = (label: String, value: String)

    /// What the check looked at.
    var evidence: [Fact] {
        guard let details else { return [] }
        return facts([
            ("Assessment", details.stage.flatMap { ["investigate": "Investigation", "route": "Quick check"][$0] }),
            ("Sources", details.evidenceSources.flatMap { $0.isEmpty ? nil : $0.map(sourceName).formatted(.list(type: .and)) }),
            ("Records compared", details.evidenceCount?.formatted()),
            ("Revision", details.revision.flatMap { $0 > 1 ? $0.formatted() : nil })
        ])
    }

    /// How long the work took, who did it and what it used.
    var measurements: [Fact] {
        facts([
            ("Context lookups", counted(details?.contextReads)),
            ("Stopped while", ChatPreview.description(for: details?.stoppedAt)),
            ("Model retries", counted(details?.providerRetries)),
            ("Model setup", details?.setupMs.map(duration)),
            ("First model activity", details?.firstEventMs.map(duration)),
            ("First preview", details?.firstPreviewMs.map(duration)),
            ("Duration", durationMs.map(duration))
        ]) + (details.map(work) ?? [])
    }

    private func work(_ details: Details) -> [Fact] {
        let searches = details.stage == "investigate" ? "Evidence searches" : "Tool reads"
        return facts([
            ("Priority", kind == "task" && state != "cancelled" ? details.interactive.map { $0 ? "Interactive" : "Background" } : nil),
            ("Work", details.role.map(workName)),
            ("Model", details.model),
            ("Reasoning", details.effort?.capitalized),
            ("Speed", details.tier.map { $0 == "default" ? "Standard" : $0.capitalized }),
            ("Memory searches", details.role.map { _ in (details.memorySearches ?? 0).formatted() }),
            ("Notes read", details.role.map { _ in (details.memoryReads ?? 0).formatted() }),
            ("Updates included", details.updates?.formatted()),
            ("Web searches", details.searches?.formatted()),
            (searches, details.reads?.formatted()),
            ("Tools", details.actions?.map { $0.replacing("_", with: " ").capitalized }.joined(separator: ", ").nonEmpty)
        ]) + (details.tokens == nil ? [] : facts([
            ("Total tokens", details.tokens?.formatted()),
            ("Input", details.input?.formatted()),
            ("Cached input", details.cached?.formatted()),
            ("Output", details.output?.formatted())
        ]))
    }

    private func facts(_ all: [(String, String?)]) -> [Fact] {
        all.compactMap { label, value in value.map { (label, $0) } }
    }

    private func counted(_ count: Int?) -> String? { count.flatMap { $0 > 0 ? $0.formatted() : nil } }

    private func duration(_ ms: Int) -> String {
        if ms < 1000 { return Duration.milliseconds(ms).formatted(.units(allowed: [.milliseconds])) }
        return Duration.milliseconds(ms).formatted(.units(allowed: [.minutes, .seconds], fractionalPart: .show(length: 1)))
    }
}
