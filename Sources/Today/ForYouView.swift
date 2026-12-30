import SwiftUI

struct ForYouView: View {
    @Environment(Model.self) private var model

    var body: some View {
        Group {
            if let chat = model.server, let work = chat.workspace {
                InboxFeed(chat: chat, work: work).id(chat.account.id)
            } else if let chat = model.server, chat.readProblem == nil {
                ProgressView("Checking for updates…")
            } else {
                ContentUnavailableView("Connect to see updates", systemImage: "tray")
            }
        }.navigationTitle("For You")
    }
}

private struct InboxFeed: View {
    @Environment(Model.self) private var model
    let chat: ServerChat
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    let work: ChatWorkspace
    @State private var recordReview = false
    @State private var today: DayPlan?
    @State private var planUnavailable = false
    private var pendingRecords: Int {
        if work.snoozed("records", chat.account.chatId) { return 0 }
        return (work.records ?? []).reduce(0) { $0 + $1.waiting }
    }
    @State private var retry = 0

    private var session: InboxSession { chat.inbox }
    /// A snoozed prompt keeps its place if it was here before.
    private var prompts: [Prompt] { chat.prompts.filter { session.order.contains($0.group) || !work.snoozed("decision", $0.id) } }
    private var remaining: Int { chat.openPrompts.count { !$0.isApproval && !work.snoozed("decision", $0.id) } + chat.approvalGroups.count + others.count }

    /// Results, stuck work and overdue follow-ups. Prompts have their own cards above.
    private var others: [WorkItem] { chat.needs.filter { $0.promptId == nil && $0.kind != "prompt" } }

    var body: some View {
        WorkList {
            if let problem = chat.readProblem {
                Section {
                    Label(problem.localizedDescription, systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            needsYou
            missed
            snoozedItems
            if let ideas = work.routineIdeas, !ideas.isEmpty {
                Section("Suggested Routines") { ForEach(ideas) { RoutineReview(chat: chat, idea: $0) } }
            }
            if let context = model.deviceContext, context.showing { DeviceContextSection(context: context, chat: chat) }
            AssistantTip(chat: chat, work: work)
            if remaining == 0 && session.order.isEmpty && !needsMore && chat.readProblem == nil {
                Section {
                    ContentUnavailableView("You’re caught up", systemImage: "checkmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .decisionRow()
            }
            if let today, !today.items.isEmpty || today.focus != nil || DayPlanFocus.hasContent(today) {
                Section {
                    DayPlanButton(chat: chat, plan: today).decisionRow()
                }
            } else if planUnavailable && chat.readProblem == nil {
                Button("Retry loading today’s plan") { retry += 1 }
            }
        }
        .onChange(of: prompts, initial: true) { old, new in
            session.update(new)
            let arrived = Set(new.filter { $0.waits() }.map(\.id)).subtracting(old.map(\.id)).count
            if arrived > 0 && !old.isEmpty {
                AccessibilityNotification.Announcement(arrived == 1 ? "One more waits for you below" : "\(arrived) more wait for you below").post()
            }
        }
        .navigationSubtitle(remaining > 0 ? "\(remaining) waiting" : session.order.isEmpty ? "" : "All answered")
        .task(id: "\(work.version)-\(retry)-\(chat.readProblem == nil)") {
            guard chat.readProblem == nil else { return }
            do {
                while !Task.isCancelled {
                    let plan = try await chat.api.today()
                    try Task.checkCancellation()
                    today = plan
                    planUnavailable = false
                    let refresh = plan.brief?.refresh ?? plan.ends
                    guard refresh > .now else { return }
                    try await Task.sleep(for: .seconds(min(60, max(1, refresh.timeIntervalSinceNow))))
                }
            } catch {
                if !Task.isCancelled {
                    today = nil
                    planUnavailable = true
                }
            }
        }
        .refreshable {
            await chat.refresh()
            retry += 1
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if os(macOS)
        .toolbar {
            Button { openWindow(id: "meeting-notes") } label: {
                Label("Meeting notes", systemImage: "waveform")
            }.help("Take meeting notes on this Mac")
        }
        #endif
        .activityPages(chat)
        .sheet(isPresented: $recordReview) {
            ProjectTimeline(chat: chat, topicID: nil, view: .review)
        }
    }

    private var blockers: [WorkTopic] { work.topics.filter { !$0.archived && $0.blocker?.isEmpty == false } }

    private var proposed: [PersonalSkill] {
        (work.personalSkills ?? []).filter { $0.state == "proposed" && !work.snoozed("skill", $0.id) }
    }
    /// Something besides a prompt needs the owner.
    private var needsMore: Bool {
        !blockers.isEmpty || !others.isEmpty || pendingRecords > 0 || !proposed.isEmpty
    }

    @ViewBuilder private var needsYou: some View {
        let rows = session.rows
        if !rows.isEmpty || needsMore {
            Section("Needs You") {
                ForEach(rows) { InboxRow(chat: chat, row: $0).decisionRow() }
                ForEach(blockers) { topic in
                    Button { model.open(conversation: topic.id) } label: {
                        ProjectRow(title: topic.title, note: topic.blocker ?? "", icon: "exclamationmark.circle", warning: true)
                    }.buttonStyle(.plain)
                }
                if pendingRecords > 0 {
                    HStack {
                        Button { recordReview = true } label: {
                            ProjectRow(title: pendingRecords == 1 ? "Review one update" : "Review \(pendingRecords) updates",
                                       note: "Check the source or choose a project", icon: "doc.text.magnifyingglass", warning: true)
                        }.buttonStyle(.plain)
                        SnoozeMenu(chat: chat, kind: "records", target: chat.account.chatId)
                    }
                }
                ForEach(others) { item in
                    HStack {
                        WorkLink(chat: chat, item: item)
                        if let promise = chat.commitment(of: item) { SnoozeMenu(chat: chat, kind: "commitment", target: promise.id) }
                    }
                }
                ForEach(proposed) { item in
                    HStack {
                        PersonalSkillRow(chat: chat, guide: item)
                        SnoozeMenu(chat: chat, kind: "skill", target: item.id)
                    }
                }
            }
        }
    }

    @State private var showsMissed = false
    /// Requests that ran out while the owner was away. What ended in front of them keeps its place above.
    @ViewBuilder private var missed: some View {
        let ended = chat.prompts.filter { $0.state == "expired" && chat.canAskAgain($0) && !session.order.contains($0.group) }
        if !ended.isEmpty {
            // One line for all of them, so that they never push away what still waits.
            Section {
                DisclosureGroup(isExpanded: $showsMissed) {
                    ForEach(ended) { PromptRows(chat: chat, prompts: [$0]).environment(\.cardPlace, .page).decisionRow() }
                } label: {
                    Text(ended.count == 1 ? "1 request expired. Nothing was done." : "\(ended.count) requests expired. Nothing was done.").fontWeight(.medium)
                }
            }
        }
    }

    @State private var restoreFailed = false

    @ViewBuilder private var snoozedItems: some View {
        // What was snoozed just now still has its place above.
        if let items = work.snoozes?.filter({ $0.kind != "decision" || !session.order.contains($0.target) }), !items.isEmpty {
            Section("Snoozed") {
                ForEach(items) { item in
                    let title = snoozedTitle(item)
                    let details = VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: title).fontWeight(.medium).lineLimit(nil)
                        Label {
                            Text(item.until, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
                        } icon: {
                            Image(systemName: "clock")
                        }.font(.subheadline).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    let restore = Button("Bring back") {
                        Task {
                            restoreFailed = await chat.perform("unsnooze", target: item.target, rev: work.version, status: item.kind) == nil
                        }
                    }
                    .buttonStyle(.textRow)
                    .accessibilityLabel("Bring back \(title)")
                    .disabled(chat.locked)
                    AdaptivePair(spacing: 12, stacked: 4) { details } trailing: { restore }.padding(.vertical, 6)
                }
            }
            .alert("Couldn’t bring this item back. Refresh and try again.", isPresented: $restoreFailed) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func snoozedTitle(_ item: AttentionSnooze) -> String {
        switch item.kind {
        case "task": return work.tasks.first { $0.id == item.target }?.title ?? "Task"
        case "skill": return work.personalSkills?.first { $0.id == item.target }?.title ?? "Suggested skill"
        case "records": return "Project updates"
        case "commitment": return work.commitments?.first { $0.id == item.target }?.title ?? "Follow-up"
        default:
            guard let prompt = chat.prompt(item.target) else { return "Something that waits for you" }
            return chat.topicTitle(prompt.topicId) + " · " + prompt.short
        }
    }
}

private struct InboxRow: View {
    let chat: ServerChat
    let row: InboxSession.Row

    var body: some View {
        let session = chat.inbox, waiting = row.prompts.contains { chat.canDecide($0) }
        if let first = row.prompts.first {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    PromptSource(chat: chat, prompt: first)
                    if waiting && !first.isApproval && snooze(first) == nil { SnoozeMenu(chat: chat, kind: "decision", target: first.id) }
                }
                Group {
                    if waiting, let snooze = snooze(first) { SnoozedPrompt(chat: chat, snooze: snooze) } else { PromptRows(chat: chat, prompts: row.prompts) }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in if waiting && snooze(first) == nil { session.heights[row.id] = height } }
                // An answer is shorter than its question. The next one must not move under a tap that was meant for this one.
                .frame(minHeight: waiting && snooze(first) == nil ? nil : session.heights[row.id], alignment: .top)
            }
            .environment(\.cardPlace, .page)
        }
    }

    private func snooze(_ prompt: Prompt) -> AttentionSnooze? { chat.workspace?.snoozes?.first { $0.kind == "decision" && $0.target == prompt.id && $0.until > .now } }
}

/// Fills the place of a prompt that was snoozed a moment ago.
private struct SnoozedPrompt: View {
    let chat: ServerChat
    let snooze: AttentionSnooze

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("Snoozed until \(snooze.until, format: .dateTime.weekday(.abbreviated).day().month().hour().minute())")
            } icon: { Image(systemName: "clock") }
                .foregroundStyle(.secondary)
            Button("Bring back") {
                Task { await chat.perform("unsnooze", target: snooze.target, rev: chat.workspace?.version, status: snooze.kind) }
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule)
            .disabled(chat.locked)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.card.opacity(0.5), in: .rect(cornerRadius: 18))
    }
}

/// The conversation a prompt came from. Opens it at the message.
private struct PromptSource: View {
    @Environment(Model.self) private var model
    let chat: ServerChat
    let prompt: Prompt

    var body: some View {
        let topic = model.visibleTopics.first { $0.id.uuidString.lowercased() == prompt.topicId.lowercased() }
        let message = chat.message(of: prompt)
        let name = prompt.topicId == chat.account.chatId ? model.name : chat.topicTitle(prompt.topicId)
        Button {
            model.select(.chat, topic: topic?.id)
            if let message { chat.messageTarget = MessageAnchor(id: message.id, seq: message.seq) }
        } label: {
            let time = message.map { message in
                Text(message.createdAt, format: Calendar.current.isDateInToday(message.createdAt) ? .dateTime.hour().minute() : .dateTime.day().month())
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            let title = HStack(spacing: 8) {
                ConversationAvatar(topic: topic, size: 26)
                Text(verbatim: name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            AdaptivePair(spacing: 8, stacked: 2, gap: 8) { title } trailing: { time }
                .padding(.horizontal, 6).rowTapTarget()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(message == nil ? "Opens the conversation." : "Opens the conversation at this message.")
    }
}
