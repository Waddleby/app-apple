import Foundation

extension ChatAPI {
    func reviewParts(_ id: String) async throws -> [PrivateReview] {
        guard UUID(uuidString: id) != nil else { throw ChatError.response }
        let page = try await read("investigation.get", ["id": id], at: "v1/chat/investigations/" + id)
        guard let parts = page.reviewParts else { throw ChatError.changed }
        return parts
    }

    func trace(_ message: ServerMessage) async throws -> MessageTrace {
        guard UUID(uuidString: message.id) != nil else { throw ChatError.response }
        let page = try await read("trace.get", ["id": message.id], at: "v1/chat/trace/" + message.id)
        guard let trace = page.trace, trace.messageId == message.id,
              trace.topicId == (message.topicId ?? chatId) else { throw ChatError.changed }
        return trace
    }

    func sources(for message: ServerMessage) async throws -> ReplyEvidence {
        guard message.hasSources == true, message.author == .assistant, UUID(uuidString: message.id) != nil else {
            throw ChatError.response
        }
        let page = try await read("sources.list", ["id": message.id], at: "v1/chat/sources/" + message.id)
        guard let evidence = page.evidence, evidence.messageId == message.id,
              evidence.topicId == (message.topicId ?? chatId), evidence.unavailable >= 0 else { throw ChatError.changed }
        return evidence
    }

    func document(_ item: SavedDocument, revision: Int?) async throws -> SavedDocument {
        struct Request: Encodable { let id: String; let rev: Int? }
        guard UUID(uuidString: item.id) != nil else { throw ChatError.response }
        let page = try await read("document.get", Request(id: item.id, rev: revision), at: "v1/chat/documents/" + item.id,
                                  query: revision.map { [.init(name: "rev", value: String($0))] } ?? [])
        guard let doc = page.document, doc.id == item.id,
              doc.topicId == item.topicId, doc.body != nil, revision == nil || doc.rev == revision else { throw ChatError.changed }
        return doc
    }

    func records(_ view: RecordView, topic: String? = nil, id: String? = nil, after: String? = nil) async throws -> RecordList {
        let params = ["view": view.rawValue, "topicId": topic, "id": id, "after": after].compactMapValues { $0 }
        let page = try await read("records.list", params, at: "v1/chat/records", query: params.map { .init(name: $0.key, value: $0.value) })
        guard var result = page.records, result.items.count <= 20, !page.more || result.items.count == 20,
              Set(result.items.map(\.id)).count == result.items.count,
              result.items.allSatisfy({ item in
                  UUID(uuidString: item.id) != nil && item.id != after && (id == nil || item.id == id) &&
                  (topic == nil || item.topicId == topic) && (item.reading.quotes?.count ?? 0) == item.pages.count &&
                  item.rev > 0 && (item.file == nil || item.file?.id == item.sourceId && item.file?.topicId == item.origin)
              }) else { throw ChatError.response }
        result.next = page.more ? result.items.last?.id : nil
        return result
    }

    /// One prompt. A pending approval comes with everything the owner approves.
    func prompt(_ id: String) async throws -> Prompt {
        guard UUID(uuidString: id) != nil else { throw ChatError.promptGone }
        let page = try await read("prompt.get", ["id": id], at: "v1/chat/prompts/" + id)
        guard let prompt = page.prompt, prompt.id == id else { throw ChatError.response }
        return prompt
    }

    func work(_ id: String) async throws -> WorkDetail {
        guard UUID(uuidString: id) != nil else { throw ChatError.response }
        let page = try await read("work.get", ["id": id], at: "v1/chat/work/" + id)
        guard let work = page.work, work.item.id == id, work.log.count <= 50 else { throw ChatError.response }
        return work
    }

    func today() async throws -> DayPlan {
        let page = try await read("plan.today", [String: String](), at: "v1/chat/today")
        guard let plan = page.today, plan.day.count == 10,
              Set(plan.items.map(\.key)).count == plan.items.count,
              plan.items.allSatisfy({ item in
                  ["needs", "first", "pip", "later"].contains(item.group) &&
                  (item.moves == nil || (item.kind == "task" && (item.rev ?? 0) > 0))
              }) else { throw ChatError.response }
        return plan
    }

    func reviewRouting(days: Int, before: String? = nil) async throws -> DecisionLabReport {
        guard [1, 7, 30].contains(days) else { throw ChatError.rejected }
        struct Options: Encodable { let days: Int; let before: String? }
        let page = try await read("lab.review", Options(days: days, before: before), at: "v1/chat/lab",
                                  query: [.init(name: "days", value: String(days))] + (before.map { [.init(name: "before", value: $0)] } ?? []))
        guard let report = page.lab, report.days == days,
              report.recent.count <= 30, Set(report.recent.map(\.id)).count == report.recent.count,
              report.next == nil || report.next == report.recent.last?.id else { throw ChatError.response }
        return report
    }

    func usage(days: Int) async throws -> UsageReport {
        guard [1, 7, 30].contains(days) else { throw ChatError.rejected }
        let page = try await read("usage.summary", ["days": days], at: "v1/chat/usage", query: [.init(name: "days", value: String(days))])
        guard let report = page.usage, report.validate(days: days) else { throw ChatError.response }
        return report
    }

    func apps() async throws -> AppCatalog { try await linked().apps }

    /// The accounts, and what Pip filed about them on a server that reports it.
    func linked() async throws -> (apps: AppCatalog, linked: LinkedFacts) {
        let page = try await read("apps.list", [String: String](), at: "v1/chat/apps")
        guard let apps = page.apps, let linked = page.linked, Set(apps.items.map(\.id)).count == apps.items.count,
              apps.items.allSatisfy({ $0.reads >= 0 && $0.review >= 0 && $0.tools <= 512 &&
                  $0.review <= $0.tools && $0.reads <= $0.tools - $0.review }) else {
            throw ChatError.response
        }
        return (apps, linked)
    }

    func activity() async throws -> ActivitySnapshot {
        let page = try await read("activity.list", [String: String](), at: "v1/chat/activity")
        guard let snapshot = page.activity, snapshot.items.count <= 100,
              snapshot.backgroundRuns >= 0, snapshot.waitingInputs >= 0,
              Set(snapshot.items.map(\.id)).count == snapshot.items.count,
              snapshot.items.allSatisfy({ UUID(uuidString: $0.topicId) != nil })
        else { throw ChatError.response }
        return snapshot
    }
}

extension ChatAPI {
    /// Only over HTTP, and never through a second transport. `promptLost` means that nobody knows whether it arrived.
    /// Then the same command may be sent again. Every other error means that the server refused it before anything ran.
    func decide(_ command: PromptCommand) async throws -> [PromptOutcome] {
        let request = try jsonPost("v1/chat/prompts", body: command, timeoutInterval: 60, cachePolicy: .reloadIgnoringLocalCacheData)
        guard let (data, status) = try? await data(for: request, over: Self.patient) else { throw ChatError.promptLost }
        switch status {
        case 200: break
        case 401: throw ChatError.unauthorized
        case 409:
            let reason = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw ChatError.operationIssue(reason) ?? .conflict
        case 410: throw ChatError.promptGone
        case 412: throw ChatError.changed
        case 400, 413, 415, 422: throw ChatError.rejected
        default: throw ChatError.promptLost
        }
        struct Reply: Decodable { let outcomes: [PromptOutcome] }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.outcomes.count == command.decisions.count,
              Set(reply.outcomes.map(\.id)) == Set(command.decisions.map(\.id)) else { throw ChatError.promptLost }
        return reply.outcomes
    }

    func registerPush(device: UUID, token: String, quiet: Bool, availability: String? = nil) async throws {
        struct Registration: Encodable {
            let chatId, deviceId, token, zone: String
            let quiet: Bool
            let availability: String?
        }
        let params = Registration(chatId: chatId, deviceId: device.uuidString.lowercased(), token: token,
                                  zone: TimeZone.current.identifier, quiet: quiet, availability: availability)
        let page = try await submit("push.register", params, at: "v1/chat/push")
        guard page.chatId == chatId, token.isEmpty || page.pushEnabled == true else { throw ChatError.response }
    }

    func changeWork(_ change: WorkChange) async throws -> ChatPage {
        let page = try await submit("work.change", change, at: "v1/chat/work")
        guard page.chatId == change.chatId, page.mode == change.mode, page.workspace != nil else {
            throw ChatError.response
        }
        if change.action == "retry_reply" {
            guard page.messages.count == 1, let message = page.messages.first, message.id == change.target,
                  message.author == .owner, message.rev > (change.rev ?? 0) else {
                throw ChatError.response
            }
        } else if !page.messages.isEmpty { throw ChatError.response }
        return page
    }

    func changeMemory(_ change: MemoryChange) async throws -> ChatPage {
        let page = try await submit("memory.change", change, at: "v1/chat/memory")
        guard page.chatId == change.chatId, page.mode == .codex,
              let memory = change.topicId == nil ? page.memory : page.topicMemory,
              change.topicId == nil || memory.book == change.topicId,
              memory.version >= change.version, page.messages.isEmpty,
              memory.notes.first(where: { $0.id == change.id })?.body == change.body
        else { throw ChatError.response }
        return page
    }
}
