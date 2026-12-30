import SwiftUI

enum TimelineSheet: Identifiable {
    case trace(ServerMessage), sources(ServerMessage), memoryReceipt(ServerMessage), updates(ServerMessage), newMemory(MemoryDraft)

    var id: String {
        switch self {
        case .trace(let row): "trace/" + row.id
        case .sources(let row): "sources/" + row.id
        case .memoryReceipt(let row): "receipt/" + row.id
        case .updates(let row): "updates/" + row.id
        case .newMemory(let draft): "memory/" + draft.id
        }
    }
}

extension EnvironmentValues {
    /// The sheet of the conversation, for its messages. A closure would redraw all of them with every update.
    @Entry var timelineSheet: Binding<TimelineSheet?> = .constant(nil)
}

struct ServerTimeline: View {
    let chat: ServerChat
    @Environment(Model.self) private var model
    @State private var position = ScrollPosition(idType: Int.self)
    @State private var atBottom = true
    /// Only the Mac has this. On iPhone and iPad a swipe shows the times.
    @State private var showingTimes = false
    @State private var highlighted: Int?
    @State private var missing: MessageAnchor?
    @State private var sheet: TimelineSheet?
    @AppStorage("messageDebug") private var messageDebug = false
    @State private var pastEnd: CGFloat?
    @State private var scrolling = false

    private var outgoing: ChatCommand? {
        guard chat.sending, let pending = chat.pending, pending.callId == nil || pending.callId != chat.openCall, pending.topicId == chat.selectedTopicID,
              !chat.messages.contains(where: { $0.id == pending.commandId }) else { return nil }
        return pending
    }

    private func arranged(_ messages: [ServerMessage]) -> ChatTranscript {
        // A minimized call on iPhone has no room for a question, so the conversation shows it.
        #if os(iOS)
        let asked = model.call.expanded ? chat.callQuestions : []
        #else
        let asked = chat.callQuestions
        #endif
        return ChatTranscript(messages: messages, workspace: chat.workspace, openCall: chat.openCall,
                              approvals: chat.approvalOrigins,
                              askedInCall: Set(asked.map(\.id)))
    }

    var body: some View {
        let messages = chat.visibleMessages
        let transcript = arranged(messages)
        let calls = model.callHistory.localCalls(in: chat, among: transcript.rows)
        let target = chat.messageTarget
        let sending = outgoing
        let waitsForFirst = target == nil && chat.hasEarlier && transcript.rows.isEmpty && chat.workspace != nil
        ScrollView {
            LazyVStack(spacing: 0) {
                beginning(isEmpty: transcript.rows.isEmpty && sending == nil)
                if !chat.hasEarlier { LocalCalls(chat: chat, calls: calls[0]) }
                rows(transcript, calls: calls, sending: sending != nil)
                // Their reply isn't here yet, or they came without one.
                ApprovalGroups(chat: chat, prompts: chat.approvals(under: nil)).chatColumn()
                end(sending)
            }
            // Following a message keeps its place, but at the end it counts the message field or the keyboard twice after a
            // change. That leaves a gap or an empty chat, so only follow one further up or while going to it.
            .scrollTargetLayout(isEnabled: !atBottom || target != nil)
            .padding(.vertical, 12)
        }
        #if os(macOS)
        .focusedSceneValue(\.waddlebyTimes, $showingTimes)
        .environment(\.timeReveal, showingTimes ? 1 : 0)
        #else
        .modifier(SwipeForTimes())
        #endif
        .onDisappear { model.call.stopReading() }
        .task(id: chat.readProblem == nil) {
            if chat.readProblem == nil { await model.callHistory.syncCalls(to: chat) }
        }
        .task(id: target) { await show(target) }
        .alert("Couldn’t find this message", isPresented: $missing.isPresent(), presenting: missing) { target in
            Button("Try Again") { chat.messageTarget = target }
            Button("Cancel", role: .cancel) {}
        }
        .task(id: waitsForFirst) {
            if waitsForFirst { await chat.earlier() }
        }
        .task { await settleAtEnd() }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollPosition($position)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.visibleRect.maxY >= geometry.contentSize.height - 44
        } action: { _, bottom in atBottom = bottom }
        .onScrollPhaseChange { _, phase in scrolling = phase != .idle }
        .onScrollGeometryChange(for: CGFloat?.self) { geometry in
            let end = max(-geometry.contentInsets.top, geometry.contentSize.height - geometry.containerSize.height - geometry.contentInsets.top)
            return geometry.contentOffset.y > end + 24 ? end : nil
        } action: { _, end in pastEnd = end }
        .task(id: pastEnd != nil && !scrolling) { await returnToEnd() }
        .onChange(of: atBottom ? messages.last?.seq : nil, initial: true) {
            if target == nil && atBottom { chat.markVisibleReplyRead() }
        }
        .onChange(of: messages.last?.seq) { old, _ in
            if target == nil && (atBottom || old == nil) { position.scrollTo(edge: .bottom) }
        }
        .onChange(of: chat.openCall) { _, open in
            // The card of a call that just ended is added while the call still covers the conversation.
            if target == nil && open == nil { position.scrollTo(edge: .bottom) }
        }
        .onChange(of: chat.writing) { _, turn in
            if target == nil && atBottom && turn != nil { position.scrollTo(edge: .bottom) }
        }
        .onChange(of: sending?.commandId) { _, id in
            if id != nil { position.scrollTo(edge: .bottom) }
        }
        .overlay {
            if transcript.rows.isEmpty, calls.isEmpty, sending == nil, !chat.hasEarlier, chat.selectedTopicID == nil, chat.replyActivity == nil {
                emptyChat
            }
        }
        .overlay(alignment: .bottom) {
            if !atBottom {
                Button("Jump to latest", systemImage: "arrow.down") { position.scrollTo(edge: .bottom) }
                    .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
                    .controlSize(.large).help("Jump to latest").padding(.bottom, 8)
            }
        }
        .environment(\.timelineSheet, $sheet)
        .onChange(of: messageDebug) {
            if !messageDebug, case .trace = sheet { sheet = nil }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .trace(let row): MessageTraceSheet(chat: chat, message: row)
            case .sources(let row): ReplySources(chat: chat, message: row)
            case .memoryReceipt(let row): MemoryReceiptSheet(chat: chat, reply: row)
            case .updates(let row): UpdateDetails(chat: chat, message: row)
            case .newMemory(let draft): MemoryEditor(chat: chat, draft: draft)
            }
        }
    }

    // MARK: - Rows

    @ViewBuilder private func beginning(isEmpty: Bool) -> some View {
        if chat.hasEarlier {
            if let problem = chat.earlierProblem {
                Text(problem.localizedDescription)
                    .font(.callout).multilineTextAlignment(.center)
                    .chatColumn(alignment: .center).padding(.bottom, 4)
            }
            Button {
                Task { await chat.earlier() }
            } label: {
                Text(chat.loadingEarlier ? "Loading…" : "Load earlier messages").timelineActionLabel()
            }
            .disabled(chat.loadingEarlier || chat.messageTarget != nil).padding(.bottom, 8)
        } else if isEmpty, let topic = chat.workspace?.topics.first(where: { $0.id == chat.selectedTopicID }) {
            TopicStart(chat: chat, topic: topic)
        }
    }

    private func rows(_ transcript: ChatTranscript, calls: [Int: [(ChatEntry, CallDetails)]], sending: Bool) -> some View {
        let rows = transcript.rows, receipts = chat.receipts
        return ForEach(rows.enumerated(), id: \.element.seq) { index, row in
            let next = index + 1 < rows.count ? rows[index + 1] : nil
            let tail = next?.author != row.author || next?.startsGroup(after: row) != false
                || transcript.forwards[row.id] != nil || next?.forwardedFrom != nil || receipts[row.seq] != nil || transcript.links[row.id]?.replies.isEmpty == false
            // One view for each row. With a varying number the lazy stack builds every row on each update.
            VStack(spacing: 0) {
                TimelineMessage(chat: chat, row: row, previous: index > 0 ? rows[index - 1] : nil, transcript: transcript,
                                receipt: receipts[row.seq], tail: tail, showingTimes: $showingTimes)
                    .chatColumn()
                    .background(Color.accentColor.opacity(highlighted == row.seq ? 0.13 : 0),
                                in: .rect(cornerRadius: 12))
                // The reply to it takes long and has no message yet.
                if row.movedAt != nil, let item = chat.workItem(row.id), item.kind == "reply" {
                    ReplyCard(chat: chat, item: item, below: next == nil && !sending).chatColumn().padding(.bottom, 6)
                }
                LocalCalls(chat: chat, calls: calls[row.seq])
            }
            .id(row.seq)
        }
    }

    @ViewBuilder private func end(_ sending: ChatCommand?) -> some View {
        if let sending {
            VStack(alignment: .trailing, spacing: 3) {
                OwnerBubble(text: sending.body, pictures: sending.pictures)
                Text("Sending…").font(.caption).foregroundStyle(.secondary).padding(.trailing, 9)
            }
            .frame(maxWidth: 810, alignment: .trailing).padding(.leading, 32)
            .chatColumn(alignment: .trailing).padding(.top, 8)
        }
        if chat.writing != nil {
            TypingBubble().fixedSize().chatColumn().padding(.top, 10)
        }
    }

    @ViewBuilder private var emptyChat: some View {
        if chat.mode != nil {
            ContentUnavailableView("No messages yet", systemImage: "bubble.left")
        } else if chat.readProblem == nil {
            ProgressView().accessibilityLabel("Loading messages")
        }
    }

    // MARK: - Position

    private func show(_ target: MessageAnchor?) async {
        highlighted = nil
        guard let target else { return }
        let found = await chat.locate(target)
        await Task.yield()
        guard !Task.isCancelled, chat.messageTarget == target else { return }
        if found {
            let seq = arranged(chat.visibleMessages).rowSequence(for: target.seq)
            highlighted = seq
            position.scrollTo(id: seq, anchor: .center)
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, chat.messageTarget == target else { return }
            withAnimation { highlighted = nil }
        } else {
            missing = target
        }
        if chat.messageTarget == target { chat.messageTarget = nil }
    }

    /// A conversation is first laid out while it slides in, before its bars have a size. Go to the newest message once
    /// they do, unless someone has already scrolled. Cards and the hint above the message field come later still.
    private func settleAtEnd() async {
        for wait in [80, 350, 700] {
            try? await Task.sleep(for: .milliseconds(wait))
            guard !Task.isCancelled, chat.messageTarget == nil, !position.isPositionedByUser else { return }
            position.scrollTo(edge: .bottom)
        }
    }

    /// With the keyboard up, a resize or a focused field can leave the position past the last message by the keyboard's
    /// height, which shows an empty chat.
    private func returnToEnd() async {
        for attempt in 0..<4 {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, !scrolling, let end = pastEnd else { return }
            // The edge can miss by the same height, so name the exact position after that.
            if attempt == 0 { position.scrollTo(edge: .bottom) } else { position.scrollTo(y: end) }
        }
    }
}

struct LocalCalls: View {
    let chat: ServerChat
    let calls: [(ChatEntry, CallDetails)]?

    var body: some View {
        ForEach(calls ?? [], id: \.0.sequence) { entry, details in
            LocalCallCard(entry: entry, details: details, chat: chat).chatColumn(alignment: .trailing)
        }
    }
}

private struct TopicStart: View {
    let chat: ServerChat
    let topic: WorkTopic
    @Environment(Model.self) private var model

    var body: some View {
        let workspace = chat.workspace
        let tasks = workspace?.tasks.filter { $0.topicId == topic.id && !$0.closed } ?? []
        let monitors = workspace?.monitors?.filter { $0.topicId == topic.id && $0.live } ?? []
        let summary = topic.goal?.nonEmpty ?? topic.status.nonEmpty
        let hasWork = !tasks.isEmpty || !monitors.isEmpty || chat.topicResearch != nil || topic.nextStep?.nonEmpty != nil ||
            workspace?.documents?.contains(where: { $0.topicId == topic.id }) == true
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: topic.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let summary { Text(verbatim: summary).foregroundStyle(.secondary) }
            if let blocker = topic.blocker?.nonEmpty {
                Label(blocker, systemImage: "questionmark.bubble")
                    .fixedSize(horizontal: false, vertical: true)
            } else if let next = topic.nextStep?.nonEmpty, next != summary {
                Label(next, systemImage: "arrow.turn.down.right")
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Next step, \(next)")
            }
            if topic.archived {
                Label("Archived", systemImage: "archivebox").foregroundStyle(.secondary)
            }
            if hasWork {
                Button { model.openOverview() } label: {
                    #if os(macOS)
                    let action = Label("Topic Details", systemImage: "sidebar.right")
                    #else
                    let action = Label("Topic Details", systemImage: "info.circle")
                    #endif
                    let count = Text(tasks.count == 1 ? "1 open task" : "\(tasks.count) open tasks")
                        .foregroundStyle(Color.secondary)
                    HStack(spacing: 7) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                action.fixedSize()
                                if !tasks.isEmpty { count.fixedSize() }
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                action
                                if !tasks.isEmpty { count.font(.subheadline) }
                            }
                        }
                        Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
                    }
                    .multilineTextAlignment(.leading)
                    .rowTapTarget()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .accessibilityIdentifier("View Overview")
                ForEach(monitors) { item in MonitorButton(chat: chat, item: item, inChat: true) }
            }
        }
        .chatColumn().padding(.vertical, 18)
    }
}
