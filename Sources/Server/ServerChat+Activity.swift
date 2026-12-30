import Foundation

enum ReplyActivity {
    case queued, typing
}

extension ServerChat {
    var status: String {
        switch mode {
        case .codex: "Connected"
        case nil: "Connecting…"
        }
    }

    /// Never insert provisional text into the history, pagination cursor or outbox.
    /// Prompt follow-ups stream against the assistant's question. A prompt can
    /// be older than the loaded history, so consult the live workspace too.
    private var workTurns: [(id: String, state: ServerMessage.State)] {
        guard let workspace else { return [] }
        let topic = conversationID
        var turns: [(id: String, state: ServerMessage.State)] = []
        if selectedTopicID == nil, let id = workspace.setupTurn { turns.append((id, .running)) }
        for prompt in prompts where prompt.topicId == topic && prompt.taskId == nil {
            if let id = prompt.messageId, let state = prompt.continuation { turns.append((id, state)) }
        }
        for task in workspace.tasks where task.topicId == topic {
            if let id = task.turnId, let state = ServerMessage.State(rawValue: task.state) {
                turns.append((id, state))
            }
        }
        return turns
    }

    private var liveReply: ChatPreview? {
        guard mode == .codex, readProblem == nil, !partials.isEmpty else { return nil }
        for row in visibleMessages where row.author == .owner && row.state == .running && row.movedAt == nil {
            if let preview = partials[row.id] { return preview }
        }
        for turn in workTurns where turn.state == .running {
            if let preview = partials[turn.id] { return preview }
        }
        return nil
    }

    /// The turn that works on a reply for this conversation. A caller hears theirs, and a task shows its own card.
    var answering: String? {
        guard mode == .codex, readProblem == nil else { return nil }
        let tasks = Set((workspace?.tasks ?? []).compactMap(\.turnId))
        // A long reply left the conversation and has a card.
        return visibleMessages.first { $0.author == .owner && $0.state == .running && $0.movedAt == nil && ($0.callId == nil || $0.callId != openCall) && !tasks.contains($0.id) }?.id
            ?? workTurns.first { $0.state == .running && !tasks.contains($0.id) }?.id
    }

    /// The turn whose reply is being written. Only then the timeline shows dots.
    var writing: String? { answering.flatMap { partials[$0]?.writes == true ? $0 : nil } }

    /// What a long reply does right now, for its card.
    func replyStep(_ id: String) -> String {
        guard mode == .codex, readProblem == nil else { return "Working on it" }
        let preview = partials[id]
        return preview?.writes == true ? "Writing the answer" : (preview ?? ChatPreview(replyTo: id, text: "")).step.text
    }

    /// The one line below the name. An answer in the chat comes before a job in the browser.
    var step: WorkStep? {
        if let turn = answering, partials[turn]?.writes != true {
            return (partials[turn] ?? ChatPreview(replyTo: turn, text: "")).step
        }
        guard mode == .codex, readProblem == nil else { return nil }
        return browserStatus(in: selectedTopicID).map { WorkStep(symbol: "macwindow", text: $0) }
    }

    /// One incoming indicator for the whole conversation, even with several sends in flight.
    var replyActivity: ReplyActivity? {
        guard mode == .codex, readProblem == nil else { return nil }
        var activity: ReplyActivity?
        for row in visibleMessages where row.author == .owner && row.movedAt == nil {
            if row.state == .running { return .typing }
            if row.state == .queued { activity = .queued }
        }
        for turn in workTurns {
            if turn.state == .running { return .typing }
            if turn.state == .queued { activity = .queued }
        }
        return activity
    }

    enum Activity { case idle, thinking, working, needs }

    /// Reply indicators belong to one conversation. Pip reflects the whole workspace.
    var activity: Activity {
        if let phase = liveReply?.phase, ["reading","preparing","writing","finishing"].contains(phase) { return .working }
        guard mode == .codex, readProblem == nil else { return .idle }
        if sending || messages.contains(where: {
            $0.author == .owner && $0.movedAt == nil && $0.topicId == selectedTopicID && ($0.state == .queued || $0.state == .running)
        }) || prompts.contains(where: {
            $0.topicId == conversationID && ($0.continuation == .queued || $0.continuation == .running)
        }) { return .thinking }
        if let selectedTopicID, workspace?.schedules?.contains(where: { $0.kind == "research" && $0.topicId == selectedTopicID && $0.running }) == true { return .working }
        if workspace?.work?.contains(where: { $0.kind == "reply" }) == true { return .working }
        if !openPrompts.isEmpty || workspace?.tasks.contains(where: { $0.state == "waiting" }) == true { return .needs }
        if workspace?.schedules?.contains(where: \.running) == true ||
            workspace?.tasks.contains(where: { $0.state == "queued" || $0.state == "running" }) == true ||
            prompts.contains(where: { $0.continuation == .queued || $0.continuation == .running }) ||
            messages.contains(where: { $0.author == .owner && ($0.state == .queued || $0.state == .running) }) {
            return .working
        }
        return .idle
    }
}

struct ChatPreview: Equatable {
    let replyTo: String
    let text: String
    var phase: String?

    /// The kind of source the turn looks at, as one of the server's fixed words.
    var activity: String?

    static func description(for phase: String?) -> String? {
        switch phase {
        case "starting": "Connecting to the model"
        case "model": "Waiting for the model"
        case "reading": "Checking information"
        case "writing": "Writing a reply"
        case "retrying": "Trying again"
        case "finishing": "Finishing the reply"
        default: nil
        }
    }

    /// The reply itself is being written. Between its last word and the saved reply the server is finishing, and some turns
    /// finish without writing.
    var writes = false

    /// An unknown source comes from a newer server.
    var step: WorkStep {
        guard let activity else { return .init(symbol: "ellipsis", text: "Thinking") }
        return switch activity {
        case "mail": .init(symbol: "envelope", text: "Reading your mail")
        case "calendar": .init(symbol: "calendar", text: "Reading your calendar")
        case "contacts": .init(symbol: "person.crop.circle", text: "Looking through your contacts")
        case "files": .init(symbol: "doc", text: "Reading your files")
        case "home": .init(symbol: "house", text: "Checking your home")
        case "weather": .init(symbol: "cloud.sun", text: "Checking the weather")
        case "routes": .init(symbol: "map", text: "Checking the route")
        case "tasks": .init(symbol: "checklist", text: "Reading your tasks")
        case "messages": .init(symbol: "bubble.left.and.bubble.right", text: "Reading your messages")
        case "work": .init(symbol: "briefcase", text: "Checking your work apps")
        case "news": .init(symbol: "newspaper", text: "Reading your news")
        case "notes": .init(symbol: "note.text", text: "Looking through your notes")
        case "history": .init(symbol: "clock.arrow.circlepath", text: "Looking through earlier chats")
        case "web": .init(symbol: "globe", text: "Looking on the web")
        default: .init(symbol: "square.grid.2x2", text: "Checking a connected app")
        }
    }
}

/// What the assistant does right now, below its name.
struct WorkStep: Equatable {
    let symbol, text: String
}
