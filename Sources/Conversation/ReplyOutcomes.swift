import SwiftUI

struct ReplyOutcomes: View {
    let chat: ServerChat
    let row: ServerMessage
    var report: ScheduleLink?
    let brief: MessageBrief?
    let delivered: Set<String>
    /// Topics that an earlier answer of the same call links already.
    var shown: Set<String> = []

    var body: some View {
        let workspace = chat.workspace
        let links = row.timelineLinks(in: workspace, prompts: chat.prompts, main: chat.account.chatId)
        let work = chat.cards(for: row)
        ForEach(work) { WorkCard(chat: chat, item: $0) }
        ForEach(workspace?.scenarios?.filter { $0.messageId == row.id } ?? []) { item in
            ScenarioButton(chat: chat, item: item, inChat: true).belowReply(maxWidth: 380)
        }
        ForEach(workspace?.shortlists?.filter { $0.messageId == row.id } ?? []) { list in
            ShortlistButton(chat: chat, list: list, inChat: true).belowReply(maxWidth: 380)
        }
        ForEach(row.records ?? []) { item in
            RecordButton(chat: chat, link: item).belowReply(maxWidth: 360)
        }
        ForEach(report == nil ? (row.documents ?? []) : []) { item in
            DocumentButton(chat: chat, item: item, inChat: true).belowReply(maxWidth: 380)
        }
        let linked = brief?.inlineLinks(in: workspace, prompts: chat.prompts)
        let extra = links.brief.filter { linked?.sources.contains($0.id) != true }
        if !extra.isEmpty { BriefActions(chat: chat, links: extra) }
        let topics = links.topics.filter { linked?.topics.contains($0) != true && !shown.contains($0) }
        if !topics.isEmpty || row.hasSources == true {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { ReplyReferences(chat: chat, row: row, topics: topics) }
                VStack(alignment: .leading, spacing: 0) { ReplyReferences(chat: chat, row: row, topics: topics) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        ForEach(workspace?.researchRatings?.filter { report == nil && $0.messageId == row.id } ?? []) { result in
            ResearchFeedback(chat: chat, result: result, showTitle: (row.scheduleLinks?.count ?? 0) > 1)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        }
        ForEach(workspace?.notifications?.filter { $0.messageId == row.id } ?? []) { rule in
            NotificationFeedback(chat: chat, rule: rule)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
        }
        ForEach(workspace?.watches?.filter { $0.messageId == row.id } ?? []) { WatchButton(chat: chat, item: $0) }
        ForEach(links.schedules) { link in
            if link.id != report?.id, !delivered.contains(link.id), !work.contains(where: { $0.id == link.id }),
               linked?.sources.contains(link.id) != true {
                scheduleCard(link)
            }
        }
    }

    private func scheduleCard(_ link: ScheduleLink) -> some View {
        ScheduleButton(chat: chat, link: link, showTopic: link.topicId != chat.conversationID, inChat: true)
            .frame(maxWidth: 360, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, link.kind == "research" ? 0 : 6)
    }
}

struct ReplyReferences: View {
    let chat: ServerChat
    let row: ServerMessage
    let topics: [String]
    @Environment(\.timelineSheet) private var sheet

    var body: some View {
        ForEach(topics, id: \.self) { id in
            TopicLink(chat: chat, id: id, origin: row)
        }
        if row.hasSources == true {
            Button { sheet.wrappedValue = .sources(row) } label: {
                Label("Sources checked", systemImage: "doc.text.magnifyingglass")
                    .padding(.horizontal, 9).timelineActionLabel()
            }
            .font(.callout).buttonStyle(.plain).foregroundStyle(.secondary)
        }
    }
}

struct TopicLink: View {
    let chat: ServerChat
    let id: String
    let origin: ServerMessage
    @Environment(Model.self) private var model

    var body: some View {
        if let topic = chat.workspace?.topics.first(where: { $0.id == id }),
           let destination = UUID(uuidString: id) {
            let task = chat.workspace?.tasks.first { $0.topicId == id && $0.originMessage == origin.id }
            let status = task.map { $0.state == "done" ? "Result ready" : ($0.state == "waiting" ? "Needs your input" : $0.state.capitalized) }
            let anchor = origin.destinations?[id]
            let forwarded = anchor?.request == true
            // Two lines below one message have the same size.
            let small = forwarded || origin.session != nil
            Button {
                model.select(.chat, topic: destination)
                chat.messageTarget = anchor
            } label: {
                let title = Text(verbatim: topic.title).fontWeight(.medium).foregroundStyle(Color.accentColor)
                let symbol = forwarded ? "arrowshape.turn.up.right.fill" : topic.archived ? "archivebox"
                    : anchor == nil ? "bubble.left.and.bubble.right" : "arrowshape.turn.up.right"
                MessageLine(symbol: symbol, quiet: forwarded, small: small) {
                    VStack(alignment: .leading, spacing: 2) {
                        if forwarded {
                            Text("Forwarded to \(title)").foregroundStyle(.secondary)
                        } else {
                            title
                        }
                        if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .padding(.horizontal, forwarded ? 0 : 9)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(forwarded ? "Forwarded to \(topic.title)" :
                (anchor == nil ? "Open topic, \(topic.title)" : "Show message in \(topic.title)"))
            .accessibilityHint(forwarded ? "Show the forwarded message" : "")
            .accessibilityValue(status ?? "")
            .help(anchor?.request == true ? origin.body : (anchor == nil ? "Open topic" : "Show message"))
        }
    }
}

private extension View {
    func belowReply(maxWidth: CGFloat) -> some View {
        frame(maxWidth: maxWidth).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 7)
    }
}
