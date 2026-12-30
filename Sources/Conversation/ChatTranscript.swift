import Foundation

/// A forwarding confirmation has its own server sequence, but belongs under
/// the owner's bubble. Preserve that sequence for links back from the topic.
struct ChatTranscript {
    let rows: [ServerMessage]
    let links: [String: ReplyLinks]
    /// Research whose report is in the conversation, so nothing else has to show it.
    let delivered: Set<String>
    private(set) var forwards: [String: ServerMessage] = [:]
    private(set) var reactions: [String: String] = [:]
    /// What was said in a call, by call. It is shown with the call instead of in the conversation.
    private(set) var spoken: [String: [ServerMessage]] = [:]
    private var anchors: [Int: Int] = [:]

    init(messages: [ServerMessage], workspace: ChatWorkspace?, openCall: String? = nil,
         approvals: Set<String> = [], askedInCall: Set<String> = []) {
        var ended = [String: Int]()
        for row in messages where row.call != nil { ended[row.id] = row.seq }
        var asked = [String: String]()
        // An answer after hanging up was never heard. An approval, a code or an open question waits for the owner.
        func call(of row: ServerMessage) -> String? {
            if row.author == .owner {
                guard let id = row.callId, row.state != .failed, ended[id] != nil || id == openCall else { return nil }
                return id
            }
            guard let origin = row.replyTo, let id = asked[origin], row.seq < ended[id] ?? .max,
                  row.prompts?.items.contains(where: { $0.waits() && !askedInCall.contains($0.id) }) != true, row.loginCode == nil, !approvals.contains(origin) else { return nil }
            return id
        }
        var owners = [String: Int]()
        var visible = [ServerMessage]()
        for row in messages {
            if let id = call(of: row) {
                if row.author == .owner { asked[row.id] = id }
                spoken[id, default: []].append(row)
                anchors[row.seq] = ended[id]
                continue
            }
            if row.author == .owner { owners[row.id] = row.seq }
            guard row.author == .assistant, let id = row.replyTo, let seq = owners[id], !approvals.contains(id),
                  row.prompts?.items.isEmpty != false, row.memoryReceipt == nil else {
                visible.append(row)
                continue
            }
            if row.isReaction(in: workspace) {
                reactions[id] = row.body
                anchors[row.seq] = seq
            } else if forwards[id] == nil, row.confirmsForwarding(in: workspace) {
                forwards[id] = row
                anchors[row.seq] = seq
            } else {
                visible.append(row)
            }
        }
        // A question that is still open follows its call, whose recap says what it is about.
        var open = [String: [ServerMessage]]()
        let settled = visible.filter { row in
            guard row.author == .assistant, let origin = row.replyTo, let id = asked[origin], let end = ended[id], row.seq < end else { return true }
            open[id, default: []].append(row)
            return false
        }
        let arranged = open.isEmpty ? visible : settled.flatMap { [$0] + (open[$0.id] ?? []) }
        rows = arranged
        links = ReplyLinks.index(arranged)
        delivered = Set(arranged.flatMap { $0.scheduleLinks ?? [] }.filter { $0.delivery && $0.kind == "research" }.map(\.id))
    }

    func rowSequence(for seq: Int) -> Int { anchors[seq] ?? seq }
}

private extension ServerMessage {
    /// Only an emoji, with nothing attached that the bubble would show.
    func isReaction(in workspace: ChatWorkspace?) -> Bool {
        ["👍", "❤️", "🎉"].contains(body) && documents?.isEmpty != false && topicLinks?.isEmpty != false
            && scheduleLinks?.isEmpty != false && hasSources != true && file == nil
            && records?.isEmpty != false && briefLinks?.isEmpty != false
            && forwardedFrom == nil && fromMainChat != true
            && workspace?.investigations?.contains { $0.messageId == id } != true
            && workspace?.shortlists?.contains { $0.messageId == id } != true
            && workspace?.scenarios?.contains { $0.messageId == id } != true
    }

    func confirmsForwarding(in workspace: ChatWorkspace?) -> Bool {
        guard topicLinks?.count == 1, let topic = topicLinks?.first, destinations?[topic]?.request == true else { return false }
        return workspace?.topics.contains { $0.id == topic } == true
    }
}

extension ServerMessage {
    /// Preserves the original confirmation for sync and schedule history. In
    /// another conversation, shows only a way to open the owning topic.
    func timelineLinks(in workspace: ChatWorkspace?, prompts: [Prompt], main: String) -> (topics: [String], schedules: [ScheduleLink], brief: [BriefLink]) {
        var topics = topicLinks ?? []
        func keepHere(_ destination: String) -> Bool {
            if destination == (topicId ?? main) { return true }
            if !topics.contains(destination) { topics.append(destination) }
            return false
        }
        let schedules = (scheduleLinks ?? []).filter { link in
            guard ["research", "monitor"].contains(link.kind) else { return true }
            guard keepHere(link.topicId) else { return false }
            if link.kind == "research", link.topicId != main, !link.delivery,
               workspace?.schedules?.contains(where: { $0.id == link.id }) == true { return false }
            return true
        }
        // A daily brief can link the same search or pending question again.
        // Cross-topic questions already have a topic link. Local decisions
        // get a jump to the original message and approvals stay reviewable.
        let brief = (briefLinks ?? []).filter { link in
            // The menu of the message has everything about its updates.
            if link.kind == "event" { return false }
            if link.kind == "upcoming", let job = workspace?.schedules?.first(where: { $0.id == link.id }),
               job.kind == "research" {
                return keepHere(job.topicId)
            }
            if link.kind == "decision" {
                guard let prompt = prompts.first(where: { $0.id == link.id && $0.waits() }), prompt.messageId != id else { return false }
                if prompt.isQuestion { return keepHere(prompt.topicId) }
            }
            return true
        }
        return (topics, schedules, brief)
    }
}

extension ServerChat {
    /// The updates from connected apps in a message. Those of a brief have no message of their own, so the brief lists them.
    func updates(in message: ServerMessage) -> [NotificationRule] {
        (workspace?.notifications ?? []).filter { rule in
            rule.messageId.isEmpty ? message.briefLinks?.contains { $0.id == rule.id } == true : rule.messageId == message.id
        }
    }

    enum Receipt: Equatable {
        case sent, read(Date?), failed
    }

    /// Show the latest message in each status, per conversation. Failures keep their retry controls.
    var receipts: [Int: Receipt] {
        var result: [Int: Receipt] = [:]
        var read = false
        var sent = false
        var replies: [String: Date] = [:]
        for row in visibleMessages.reversed() {
            if row.author == .assistant {
                if let id = row.replyTo { replies[id] = row.createdAt }
                continue
            }
            // A call shows its own progress.
            if row.callId != nil && row.state != .failed { continue }
            switch row.state {
            case .failed: result[row.seq] = .failed
            case .historical: continue
            case .completed, .running:
                if !read { result[row.seq] = .read(replies[row.id]) }
                read = true
            case .queued:
                if !sent { result[row.seq] = .sent }
                sent = true
            case nil: break
            }
        }
        return result
    }
}
