import Foundation

extension ServerChat {
    /// Progress belongs to the conversation even when the launching message
    /// was in Main Chat, or has scrolled out of loaded history.
    var topicResearch: ScheduleLink? {
        guard let topic = selectedTopicID else { return nil }
        return activeResearch(in: topic).first
    }

    /// The main header covers the workspace. Topic headers and inspectors stay scoped.
    func activeResearch(in topic: String?) -> [ScheduleLink] {
        let active = (workspace?.schedules ?? []).filter {
            $0.kind == "research" && (topic == nil || $0.topicId == topic)
        }.map(\.link)
        return active.filter { $0.outcome == "running" } + active.filter { $0.outcome != "running" }
    }

    func researchLinks(in topic: String?) -> [ScheduleLink] {
        let recent = (workspace?.scheduleActivity ?? []).filter {
            $0.kind == "research" && (topic == nil || $0.topicId == topic) &&
            $0.outcome != "running" && $0.outcome != "cancelled" &&
            ($0.outcome != "deferred" || $0.findings != nil)
        }.compactMap(\.link)
        return activeResearch(in: topic) + recent
    }

    /// A pending question can accompany a public check. Never attribute an
    /// unrelated request to a researcher just because it shares the topic.
    func researchQuestion(_ link: ScheduleLink) -> Prompt? {
        let pending = openPrompts.filter { $0.topicId == link.topicId && $0.isQuestion }
        guard !pending.isEmpty else { return nil }
        for message in messages.reversed() where message.scheduleLinks?.contains(where: {
            !$0.delivery && $0.id == link.id && $0.topicId == link.topicId
        }) == true {
            let destination = message.destinations?[link.topicId]?.id ?? message.id
            if let question = pending.first(where: { $0.messageId == destination }) { return question }
        }
        return nil
    }

    func researchRun(_ link: ScheduleLink) -> ScheduleActivity? {
        guard link.kind == "research" else { return nil }
        return workspace?.scheduleActivity?.first {
            $0.kind == "research" && $0.scheduleId == link.id && $0.topicId == link.topicId &&
            $0.scheduledFor == link.when
        }
    }

    /// The message with the report of this research.
    func researchMessage(_ link: ScheduleLink) -> ServerMessage? {
        visibleMessages.last { $0.scheduleLinks?.contains { $0.delivery && $0.kind == "research" && $0.id == link.id && $0.when == link.when } == true }
    }

    /// A live sheet can outlast its status button. Match the delivered
    /// occurrence, never a different report that happens to share a topic.
    func researchCitations(for link: ScheduleLink) -> [URL] {
        guard link.kind == "research", ["delivered", "deferred"].contains(link.outcome) else { return [] }
        if let links = link.sourceLinks, !links.isEmpty {
            return ResearchContent(links.joined(separator: "\n")).citations
        }
        for message in messages.reversed() where message.topicId == link.topicId {
            for item in message.scheduleLinks ?? [] where item.delivery && item.id == link.id && item.when == link.when {
                return ResearchContent(message.body).citations
            }
        }
        return []
    }
}

/// A citation belongs to this exact delivery. Search candidates and links in
/// prose are never citations or counted as visited sites.
struct ResearchContent {
    let text: String
    let citations: [URL]

    init(_ body: String) {
        var lines = [String]()
        var urls = [URL]()
        for line in body.components(separatedBy: .newlines) {
            guard let url = URL.externalHTTPS(line.trimmingCharacters(in: .whitespaces)) else {
                lines.append(line)
                continue
            }
            if !urls.contains(url) { urls.append(url) }
        }
        text = lines.joined(separator: "\n").trimmed
        citations = urls
    }
}
