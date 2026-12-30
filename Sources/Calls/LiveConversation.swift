import Foundation

/// The audio clock belongs to one peer. A delegation has a timestamp and
/// identifier but no prompt. Never turn a caption fragment into a command.
struct LiveConversation {
    struct Event: Decodable {
        struct Delegation: Decodable { let id, target: String }
        let type: String
        let event_id: String?
        let start_ms, end_ms, offset_ms: Int?
        let delta: String?
        let delegation: Delegation?
        var error: Problem?
        /// Why the session closed.
        var reason: String?
        struct Problem: Decodable {
            var type: String?
            let code, client_event_id: String?
            /// The provider's own name for it, and never its message, which can repeat what was said.
            var name: String {
                [code, type].lazy.compactMap(\.self).first { $0.count <= 64 && $0.allSatisfy { $0 == "_" || $0.isASCII && $0.isLowercase } } ?? "unknown"
            }
            /// What the owner has to settle with OpenAI. Limits come with the same type as empty credits, so the code goes first.
            var unpaid: String? {
                if let code, code.hasSuffix("_spend_limit_exceeded") || code.hasSuffix("_usage_limit_exceeded") {
                    return "Your OpenAI spend limit is reached. Raise it to call again."
                }
                return code == "credit_balance_exhausted" || [code, type].contains("insufficient_quota")
                    ? "Your OpenAI credits are used up. Add some to call again." : nil
            }
        }
    }
    struct Segment {
        let owner: Bool
        var text: String
        let start: Int
        var end: Int
    }
    private(set) var segments: [Segment] = []
    private var seen = Set<String>()
    private var requested = Set<String>()
    private var cutoff = -1
    private var pending: [(id: String, offset: Int)] = []
    private(set) var inputRevision = 0
    private var unsubmitted: [Segment] = []
    var lines: [String] { segments.map { ($0.owner ? "You: " : "Pip: ") + $0.text.trimmingCharacters(in: .whitespaces) } }
    var wantsWork: Bool { !pending.isEmpty }

    mutating func receive(_ event: Event) -> Bool {
        if let id = event.event_id, !seen.insert(id).inserted { return false }
        switch event.type {
        case "session.input_transcript.delta", "session.output_transcript.delta":
            guard let text = event.delta, !text.isEmpty, let start = event.start_ms, let end = event.end_ms,
                  start >= 0, end >= start else { return false }
            let owner = event.type == "session.input_transcript.delta"
            // Final punctuation sometimes arrives after the other speaker starts.
            let mark = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !mark.isEmpty, mark.allSatisfy({ ".?!…。？！".contains($0) }) {
                if let index = segments.lastIndex(where: { $0.owner == owner }),
                   start - segments[index].end < 4000, !segments[index].text.hasSuffix(mark) {
                    segments[index].text += mark
                    if owner, let last = unsubmitted.last, last.start == segments[index].start {
                        unsubmitted[unsubmitted.count - 1].text += mark
                    }
                }
                return false
            }
            if owner {
                inputRevision += 1
                if let last = unsubmitted.last, segments.last?.owner == true && start - last.end < 1400 {
                    unsubmitted[unsubmitted.count - 1].text += text
                    unsubmitted[unsubmitted.count - 1].end = end
                } else {
                    unsubmitted.append(Segment(owner: true, text: text, start: start, end: end))
                }
            }
            if let last = segments.last, last.owner == owner, start - last.end < 1400 {
                segments[segments.count - 1].text += text
                segments[segments.count - 1].end = end
            } else { segments.append(Segment(owner: owner, text: text, start: start, end: end)) }
        case "session.delegation.created":
            guard let request = event.delegation, request.target == "client", !request.id.isEmpty,
                  let offset = event.offset_ms, offset > cutoff, requested.insert(request.id).inserted else { return false }
            pending.append((request.id, offset))
        default: return false
        }
        return true
    }

    // Coalesce adjacent requests for the same utterance. Wait for a short
    // quiet interval in the caller, including the last few delayed captions.
    mutating func takeRequest() -> (id: String, words: String)? {
        guard let last = pending.max(by: { $0.offset < $1.offset }) else { return nil }
        pending.removeAll()
        cutoff = last.offset
        // A full call may contain private small talk. Only pass recent
        // user speech up to the delegation, including a short overlap.
        let selected = unsubmitted.prefix { $0.end <= last.offset + 650 }
        let fresh = selected.filter { $0.end >= last.offset - 30_000 }
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
        unsubmitted.removeFirst(selected.count)
        guard !fresh.isEmpty else { return nil }
        return (last.id, fresh)
    }
}

struct CallDetails: Codable {
    var account: UUID
    var topic: UUID?
    var requests: [String] = []
    var liveSeconds: Int?
    var pendingSync: Data?
    var synced: Bool?
    var voice: String?
}

