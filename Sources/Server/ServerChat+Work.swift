import Foundation

extension ServerChat {
    func topicTitle(_ id: String) -> String {
        if id == account.chatId { return "Main Chat" }
        return workspace?.topics.first { $0.id == id }?.title ?? "Topic"
    }

    var inboxCount: Int { needs.count + approvalGroups.count }

    /// What only the owner can move. The badge counts exactly these.
    var needs: [WorkItem] { (workspace?.work ?? []).filter { $0.group == "needs" && snooze(of: $0) == nil } }

    func commitment(of item: WorkItem) -> Commitment? {
        workspace?.commitments?.first { $0.id == item.id }
    }

    func workItem(_ id: String) -> WorkItem? {
        workspace?.work?.first { $0.id == id }
    }

    /// The open prompt that belongs to this item, never another one.
    func prompt(of item: WorkItem) -> Prompt? { openPrompts.first { $0.id == item.promptId } }

    func snooze(of item: WorkItem) -> AttentionSnooze? {
        guard let target = item.promptId ?? commitment(of: item)?.id else { return nil }
        return workspace?.snoozes?.first { $0.target == target && $0.until > .now }
    }

    /// What a long reply wants to do and may not without the owner. Its card asks while it runs.
    func asking(_ item: WorkItem) -> [Prompt] {
        item.kind == "reply" ? openPrompts.filter { $0.isApproval && $0.known && $0.groupId == item.id } : []
    }

    @discardableResult func run(_ command: WorkItem.Command) async -> Bool {
        await perform(command.action, target: command.target, rev: command.rev) != nil
    }

    /// A job of the shared browser, for as long as the server knows it.
    /// The server lists the newest jobs. An older one is still known from its result.
    func browserJob(_ id: String?) -> BrowserWork? {
        guard let id else { return nil }
        return workspace?.browserWork?.first { $0.id == id } ?? visibleMessages.lazy.compactMap { $0.session ?? $0.browsed }.first { $0.id == id }
    }

    func showsResult(of job: String) -> Bool { visibleMessages.contains { $0.session?.id == job } }

    /// The jobs of one conversation that still go on.
    func browserJobs(in topic: String?) -> [BrowserWork] {
        let place = topic ?? account.chatId
        return (workspace?.work ?? []).filter { $0.kind == "browser" && $0.topicId == place }.compactMap { browserJob($0.id) }.filter { $0.going && $0.expired == nil }
    }

    /// What the browser does for a conversation, below its name.
    func browserStatus(in topic: String?) -> String? {
        let jobs = browserJobs(in: topic)
        if jobs.contains(where: { $0.need != nil }) { return "Waiting for you" }
        return jobs.first { $0.yours != true }.map(\.now)
    }

    /// Where the card of a job stands.
    func jobAnchor(_ id: String) -> MessageAnchor? {
        let message = jobMessage(id) ?? workspace?.work?.first { $0.id == id }?.messageId
        return messages.first { $0.id == message }.map { MessageAnchor(id: $0.id, seq: $0.seq) }
    }

    /// The newest message that shows this job.
    func jobMessage(_ id: String) -> String? {
        visibleMessages.last { $0.jobs?.contains { $0.id == id } == true }?.id
    }
}
