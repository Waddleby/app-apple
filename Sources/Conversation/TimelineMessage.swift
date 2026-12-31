import SwiftUI

struct TimelineMessage: View {
    let chat: ServerChat
    let row: ServerMessage
    let previous: ServerMessage?
    let transcript: ChatTranscript
    let receipt: ServerChat.Receipt?
    let tail: Bool
    @Binding var showingTimes: Bool
    @AppStorage("messageDebug") private var messageDebug = false
    @Environment(Model.self) private var model
    @Environment(\.timelineSheet) private var sheet

    private var links: ReplyLinks? { transcript.links[row.id] }
    private var startsGroup: Bool { row.startsGroup(after: previous) }
    private var asked: [Prompt] { chat.asked(by: row) }
    private var report: ScheduleLink? { row.scheduleLinks?.first { $0.delivery && ["research", "monitor"].contains($0.kind) } }

    var body: some View {
        VStack(spacing: 0) {
            if startsGroup {
                MessageDivider(date: row.createdAt)
                    .padding(.top, previous == nil ? 4 : 18).padding(.bottom, 6)
            }
            if let call = row.call {
                let spoken = transcript.spoken[row.id] ?? []
                SyncedCallCard(row: row, call: call, chat: chat, spoken: spoken)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.vertical, 6)
                callResults(spoken)
            } else {
                content.modifier(MessageTimestamp(date: row.createdAt))
            }
        }
    }

    private var content: some View {
        let brief = row.author == .assistant && row.brief?.isEmpty == false ? row.brief : nil
        return VStack(spacing: 0) {
            origin
            Group {
                if row.author == .owner { ownerBubble } else if !saidByCard { assistantBubble(brief) }
            }
            .padding(.top, spaceAbove)
            .help(row.createdAt.formatted(date: .abbreviated, time: .shortened))
            files
            if let work = row.session {
                BrowserLine(work: work).frame(maxWidth: .infinity, alignment: .leading)
            }
            if row.author == .assistant { results(brief) }
            if row.author != .assistant && row.hasSources == true {
                ReplyReferences(chat: chat, row: row, topics: []).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let code = row.loginCode { LoginCodeCard(item: code) }
            if let jobs = row.jobs, !jobs.isEmpty { BrowserJobs(chat: chat, jobs: jobs, source: row.id) }
            if let widget = row.widget, widget.valid { AnswerCard(chat: chat, shown: widget) }
            questions
            if receipt != nil || links?.replies.isEmpty == false { footer }
        }
    }

    // MARK: - Bubble

    /// A question or a reminder is its card, unless something else was said with it.
    private var saidByCard: Bool {
        asked.contains { $0.isQuestion && $0.title == row.body }
            || row.scheduleLinks?.contains { $0.delivery && $0.kind == "reminder" && $0.detail == row.body } == true
    }

    private var spaceAbove: CGFloat {
        if startsGroup || links?.source != nil || (row.author == .assistant && row.forwardedFrom != nil) { return 0 }
        return previous?.author == row.author ? 3 : 8
    }

    /// What the reply below belongs to, if that isn't the message right above.
    @ViewBuilder private var origin: some View {
        if let source = links?.source {
            Button { chat.messageTarget = source.anchor } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.turn.down.right").accessibilityHidden(true)
                    Text(verbatim: source.text).lineLimit(2).multilineTextAlignment(.leading)
                }
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 12).timelineActionLabel()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reply to \(source.text)")
            .accessibilityHint("Show the original message")
            .padding(.top, startsGroup ? 0 : 6)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if row.author == .assistant, let source = row.forwardedFrom {
            forwardSource(source)
                .padding(.horizontal, 12).padding(.top, startsGroup ? 0 : 8).padding(.bottom, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func forwardSource(_ source: MessageAnchor) -> some View {
        Button {
            model.select(.chat)
            chat.messageTarget = source
        } label: {
            MessageLine(symbol: "arrowshape.turn.up.right.fill", quiet: true, small: true) {
                let title = Text("Main Chat").fontWeight(.medium).foregroundStyle(Color.accentColor)
                Text("From \(title)").foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Show the original message in Main Chat")
    }

    private var ownerBubble: some View {
        Grid(alignment: .trailing, verticalSpacing: 2) {
            if let source = row.forwardedFrom { forwardSource(source).gridCellAnchor(.leading) }
            if let quote = row.quote {
                Button {
                    chat.messageTarget = MessageAnchor(id: quote.id, seq: quote.seq)
                } label: {
                    Label(quote.text ?? "Original message unavailable",
                          systemImage: quote.correctionFor == nil ? "arrowshape.turn.up.left.fill" : "pencil")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: 300, alignment: .trailing)
                        .multilineTextAlignment(.leading).timelineActionLabel()
                }.buttonStyle(.plain)
            }
            OwnerBubble(text: row.body, tail: tail, pictures: row.pictures.map(ChipText.Picture.sent), chat: chat)
                .overlay(alignment: .topLeading) {
                    if let reaction = transcript.reactions[row.id] {
                        Text(verbatim: reaction).font(.caption)
                            .padding(5).background(.regularMaterial, in: .circle)
                            .offset(x: -19, y: -5)
                            .accessibilityLabel("\(model.name) reacted with \(reaction)")
                    }
                }
                .modifier(menu(row.body) { ownerActions })
            if let forward = transcript.forwards[row.id], let id = forward.topicLinks?.first {
                TopicLink(chat: chat, id: id, origin: forward).gridCellAnchor(.leading)
            }
        }
        .frame(maxWidth: 810, alignment: .trailing)
        .padding(.leading, 32).frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder private func assistantBubble(_ brief: MessageBrief?) -> some View {
        if row.fromMainChat == true {
            said(Text(verbatim: row.body).fixedSize(horizontal: false, vertical: true).assistantBubble(tail: tail))
        } else if let work = row.browsed {
            said(BrowserEntry(chat: chat, work: work, summary: row.body, tail: tail))
        } else if let report {
            let text = ResearchContent(row.body).text
            said(reportBubble(report), aloud: text, drawn: [text])
        } else {
            said(words(brief).assistantBubble(tail: tail && !asked.contains(where: \.isQuestion)), drawn: (brief?.sections ?? []).flatMap(\.items).map(\.drawn))
        }
    }

    private func said(_ bubble: some View, aloud: String? = nil, drawn: [String] = []) -> some View {
        bubble.modifier(menu(row.body, drawn: drawn) { assistantActions(aloud ?? row.body) }).assistantBubblePosition()
    }

    @ViewBuilder private func words(_ brief: MessageBrief?) -> some View {
        if let brief {
            BriefMessage(chat: chat, messageID: row.id, brief: brief)
        } else {
            let reply = DocumentBody(source: row.body, inChat: true, links: row.session != nil ? .overApp : .open).fixedSize(horizontal: false, vertical: true)
            // A label on several lines would be read again for each of them, with the marks of the table. A link has to stay one.
            if row.body.contains("\n") || !row.body.linkedPages.isEmpty {
                reply.accessibilityElement(children: .contain).accessibilityLabel(model.name)
            } else {
                reply.accessibilityLabel("\(model.name), \(row.body)")
            }
        }
    }

    private func reportBubble(_ report: ScheduleLink) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let linked = row.documents?.first,
               let current = chat.workspace?.documents?.first(where: { $0.id == linked.id }),
               current.outdated == true || (current.sourceId != nil && current.sourceId != row.id && (current.rev ?? 0) > 1) {
                Label(current.outdated == true ? "Earlier findings · Needs review" : "Earlier findings · New version below",
                      systemImage: "clock.arrow.circlepath")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            ResearchReply(chat: chat, row: row, report: report, tail: tail)
        }
        .modifier(ReportBubble(on: report.kind != "research", tail: tail))
    }

    // MARK: - Below the bubble

    @ViewBuilder private var files: some View {
        if let file = row.file, let more = row.moreImages, !more.isEmpty {
            MessageImages(chat: chat, files: [file] + more)
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 6)
        } else if let file = row.file {
            AttachmentButton(chat: chat, file: file, inChat: true)
                .frame(maxWidth: 355).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 6)
        }
    }

    @ViewBuilder private func results(_ brief: MessageBrief?) -> some View {
        ApprovalGroups(chat: chat, prompts: chat.approvals(under: row))
        memoryReceipt(of: row)
        if brief == nil, chat.workspace?.highlights?.first(where: { $0.kind == "morning" })?.id == row.id {
            DayPlanButton(chat: chat, plan: nil).padding(.top, 6)
        }
        if let group = chat.workspace?.investigations?.first(where: { $0.messageId == row.id }) {
            InvestigationProgress(chat: chat, group: group)
                .padding(.leading, 12).padding(.top, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        ReplyOutcomes(chat: chat, row: row, report: report, brief: brief, delivered: transcript.delivered)
    }

    @ViewBuilder private func memoryReceipt(of reply: ServerMessage) -> some View {
        if let receipt = reply.memoryReceipt {
            MemoryReceiptButton(text: receipt) { sheet.wrappedValue = .memoryReceipt(reply) }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var questions: some View {
        ForEach(asked) { prompt in
            Group {
                if inForYou(prompt) {
                    ProjectRow(title: prompt.title, note: "Answer in For You", icon: "tray", showsDisclosure: false).padding(.horizontal, cardInset).padding(.vertical, 8).cardSurface()
                } else {
                    PromptCard(chat: chat, prompt: prompt)
                }
            }
            .modifier(TracksVisibleQuestion(prompt: prompt))
            .modifier(menu(prompt.title) { assistantActions(prompt.title) })
        }
    }

    /// While For You is open beside the chat, only its card has the buttons.
    private func inForYou(_ prompt: Prompt) -> Bool {
        #if os(macOS)
        model.inspector && model.hub == .forYou && prompt.isQuestion && prompt.waits() && chat.workspace?.snoozed("decision", prompt.id) != true
        #else
        false
        #endif
    }

    /// What a call led to and what still runs. Its questions and answers are in the call.
    @ViewBuilder private func callResults(_ spoken: [ServerMessage]) -> some View {
        let answers = spoken.filter { $0.author == .assistant }
        ForEach(answers.enumerated(), id: \.element.id) { index, answer in
            let earlier = answers[..<index].flatMap { $0.timelineLinks(in: chat.workspace, prompts: chat.prompts, main: chat.account.chatId).topics }
            memoryReceipt(of: answer)
            ReplyOutcomes(chat: chat, row: answer, brief: answer.brief, delivered: transcript.delivered, shown: Set(earlier))
        }
        ForEach(spoken.filter { $0.author == .owner && $0.waiting }) { ask in
            HStack(spacing: 10) {
                Text("Working on “\(ask.body)”").lineLimit(1)
                Button("Stop") { Task { await chat.perform("stop_reply", target: ask.id, rev: ask.rev) } }
            }
            .font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { footerItems }
            VStack(alignment: row.author == .owner ? .trailing : .leading, spacing: 2) { footerItems }
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 9).padding(.top, 3)
        .frame(maxWidth: .infinity, alignment: row.author == .owner ? .trailing : .leading)
    }

    @ViewBuilder private var footerItems: some View {
        if let replies = links?.replies, !replies.isEmpty {
            ReplyIndicator(replies: replies) { chat.messageTarget = $0 }
                .foregroundStyle(.tint)
        }
        switch receipt {
        case nil: EmptyView()
        case .sent: Text("Sent").fontWeight(.medium)
        case .read(let date):
            HStack(spacing: 3) {
                Text("Read").fontWeight(.medium)
                if let date, !Calendar.current.isDateInToday(date) {
                    if Calendar.current.isDateInYesterday(date) { Text("Yesterday") }
                    else { Text(date, format: .dateTime.day(.twoDigits).month(.twoDigits).year()) }
                }
            }.accessibilityElement(children: .combine)
        case .failed:
            Label("Reply failed", systemImage: "exclamationmark.circle").foregroundStyle(.red)
            if row.canRetry == true,
               chat.visibleMessages.last(where: { $0.author == .owner })?.id == row.id {
                Button {
                    Task { await chat.perform("retry_reply", target: row.id, rev: row.rev) }
                } label: {
                    Label("Try Again", systemImage: "arrow.clockwise").timelineActionLabel()
                }
                .buttonStyle(.borderless)
                .disabled(chat.changingWork || chat.readProblem != nil)
                .accessibilityLabel("Retry the reply to this message")
            }
        }
    }

    // MARK: - Menu

    private func menu<Actions: View>(_ text: String, drawn: [String] = [], @ViewBuilder actions: @escaping () -> Actions) -> MessageMenu<Actions> {
        let updates = chat.updates(in: row).count
        return MessageMenu(text: text, drawn: drawn, updates: updates, details: { sheet.wrappedValue = .updates(row) },
                           debugEnabled: messageDebug, debug: { sheet.wrappedValue = .trace(row) }, actions: actions)
    }

    @ViewBuilder private var ownerActions: some View {
        replyActions
        #if os(macOS)
        Button(showingTimes ? "Hide Times" : "Show Times") { showingTimes.toggle() }
        #endif
        if row.state != .historical, let memory = chat.memory(for: row.topicId),
           !(chat.workspace?.topics.contains { $0.id == row.topicId && $0.archived } ?? false) {
            Button("Save to Memory…", systemImage: "brain") {
                sheet.wrappedValue = .newMemory(MemoryDraft(version: memory.version, text: row.body, topicID: row.topicId))
            }
        }
    }

    @ViewBuilder private func assistantActions(_ text: String) -> some View {
        replyActions
        if model.call.started == nil && !model.call.dictation.active {
            Button("Read aloud", systemImage: "speaker.wave.2") { model.call.readAloud(text) }
            Button("Stop reading", systemImage: "stop.circle") { model.call.stopReading() }
        }
    }

    @ViewBuilder private var replyActions: some View {
        Button("Reply", systemImage: "arrowshape.turn.up.left") {
            compose(.init(message: row.id, text: row.body))
        }
        ForEach(asked.filter(\.isQuestion)) { prompt in
            if chat.canDecide(prompt) {
                Button("Answer in Message Field", systemImage: "text.cursor") {
                    compose(.init(message: row.id, text: prompt.title, answer: prompt.id))
                }.disabled(!chat.fileDrafts.isEmpty)
            } else if prompt.state == "done" {
                Button("Correct Answer…", systemImage: "pencil") {
                    compose(.init(message: row.id, text: prompt.result ?? row.body, correction: prompt.id))
                }
            }
        }
    }

    private func compose(_ reply: ServerChat.Reply) {
        chat.reply = reply
        model.composerRequest += 1
    }
}

/// Pending approvals of one owner message are one row.
struct ApprovalGroups: View {
    let chat: ServerChat
    let prompts: [Prompt]

    var body: some View {
        let groups = prompts.reduce(into: [String]()) { if !$0.contains($1.group) { $0.append($1.group) } }
        ForEach(groups, id: \.self) { group in PromptRows(chat: chat, prompts: prompts.filter { $0.group == group }) }
    }
}
