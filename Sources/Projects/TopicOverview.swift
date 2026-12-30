import SwiftUI

/// What the workspace has about one topic. Nothing here needs another request.
struct TopicOverview {
    let topic: WorkTopic
    let questions, answers: [Prompt]
    let tasks, closed: [WorkTask]
    let research: [WorkSchedule]
    let decisions: [ProjectDecision]
    let commitments: [Commitment]
    let monitors: [WebMonitor]
    let documents: [SavedDocument]
    let files: [SharedFile]
    let total, completed: Int
    let next: String?
    /// The task `next` names.
    let nextTask: WorkTask?

    init(topic: WorkTopic, workspace: ChatWorkspace, prompts: [Prompt]) {
        self.topic = topic
        let id = topic.id
        questions = prompts.filter { $0.topicId == id && $0.waits() }
        answers = prompts.filter { $0.topicId == id && $0.state == "done" && $0.isQuestion }
        let items = workspace.tasks.filter { $0.topicId == id }
        tasks = items.filter { !$0.closed }.sorted {
            ($0.plan?.deadline ?? .distantFuture) < ($1.plan?.deadline ?? .distantFuture)
        }
        closed = items.filter(\.closed)
        completed = topic.completedCount ?? items.count { $0.state == "done" }
        total = topic.taskCount ?? items.count { $0.state != "cancelled" }
        research = (workspace.schedules ?? []).filter { $0.topicId == id && $0.kind == "research" }
        monitors = (workspace.monitors ?? []).filter { $0.topicId == id }
        decisions = (workspace.projectDecisions ?? []).filter { $0.topicId == id }
        documents = (workspace.documents ?? []).filter { $0.topicId == id }
        commitments = (workspace.commitments ?? []).filter { $0.topicId == id && $0.active }.sorted { $0.dueAt < $1.dueAt }
        files = (workspace.files ?? []).filter { $0.topicId == id }
        let next: String? = if topic.archived {
            nil
        } else if let step = tasks.first(where: { $0.plan?.status == "review" }) {
            "Review the plan for “" + step.title + "” after the latest change."
        } else {
            topic.nextStep?.nonEmpty ?? tasks.first(where: \.ready)?.title
        }
        self.next = next
        nextTask = tasks.first { $0.title == next && $0.ready }
    }
}

/// The inspector and the sheet on iPhone show the same page. An item can change while its detail is open, so an action
/// looks the item up again.
struct TopicDetails: View {
    @Environment(Model.self) private var model

    var body: some View {
        if let chat = model.server, let workspace = chat.workspace,
           let topic = workspace.topics.first(where: { $0.id == chat.selectedTopicID }) {
            ProjectBoard(chat: chat, overview: TopicOverview(topic: topic, workspace: workspace, prompts: chat.prompts))
                .id(topic.id)
        } else {
            ContentUnavailableView("No topic selected", systemImage: "bubble.left.and.bubble.right")
                .withinDisplayRegion()
        }
    }
}

private struct ProjectBoard: View {
    private enum Tab: String, CaseIterable {
        case tasks = "Tasks", media = "Media", documents = "Documents", memory = "Memory"
    }

    let chat: ServerChat
    let overview: TopicOverview
    @Environment(Model.self) private var model
    @State private var selection = Tab.tasks
    @State private var adding = false
    @State private var blockedDecision: String?
    @State private var addingMonitor = false
    @State private var reviewing: Prompt?
    @State private var researchDetail: ScheduleLink?
    @State private var showClosed = false
    @State private var allFacts = false
    @State private var allDocuments = false
    @State private var allMonitors = false
    @State private var allAnswers = false
    @State private var allFiles = false

    private var topic: WorkTopic { overview.topic }
    private var readOnly: Bool { model.readOnly || chat.changingWork }

    var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            ConversationHeader(title: topic.title, selection: $selection,
                               badge: !topic.archived && (!overview.questions.isEmpty || topic.blocker?.nonEmpty != nil) ? .tasks : nil)
            #else
            tabs.padding(.bottom, 12)
            #endif
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let error = chat.readProblem {
                        Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    switch selection {
                    case .tasks: tasks
                    case .media: media
                    case .documents: documents
                    case .memory: ConversationMemoryPanel(chat: chat, topic: topic, readOnly: readOnly)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 15).padding(.bottom, 20)
            }
            .id(selection)
        }
        #if os(macOS)
        .ignoresSafeArea(.container, edges: .top)
        #else
        .background(Color(uiColor: .systemGroupedBackground))
        .withinDisplayRegion()
        .toolbar {
            ToolbarItem(placement: .primaryAction) { TopicOptions(chat: chat, topic: topic) }
        }
        #endif
        .disclosureGroupStyle(RowDisclosure())
        .sheet(item: $researchDetail) { ResearchDetail(chat: chat, link: $0) }
        .sheet(isPresented: $adding) { WorkEditor(chat: chat, topic: topic.id) }
        .sheet(isPresented: $addingMonitor) { MonitorDraft(chat: chat, topicID: topic.id) }
        .sheet(item: $reviewing) { PromptPage(chat: chat, id: $0.id, place: .sheet) }
    }

    #if os(iOS)
    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(Tab.allCases, id: \.self) { tab in
                        Button { selection = tab } label: {
                            Text(tab.rawValue).font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12).frame(minHeight: 44)
                                .background {
                                    if selection == tab { Capsule().fill(.clear).glassEffect() }
                                }
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain).id(tab)
                        .accessibilityAddTraits(selection == tab ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selection) { _, tab in proxy.scrollTo(tab, anchor: .center) }
        }
    }
    #endif

    // MARK: Tasks

    @ViewBuilder private var tasks: some View {
        if let workspace = chat.workspace {
            if !topic.archived { ManagedGoal(chat: chat, topic: topic) }
            RunningAndScheduled(chat: chat, workspace: workspace, topicID: topic.id)
        }
        if !topic.archived { attention }
        if let choice = chat.workspace?.choices?.first(where: { $0.topicId == topic.id }) {
            ChoiceNotice(chat: chat, choice: choice)
        }
        if !overview.tasks.isEmpty || !overview.closed.isEmpty { taskList }
        if !topic.archived {
            Button("New Task…", systemImage: "plus") { adding = true }
                .buttonStyle(.borderless).disabled(readOnly)
        }
        let offers = (chat.workspace?.opportunities ?? []).filter { $0.topicId == topic.id }
        if !offers.isEmpty {
            ProjectSection("Opportunities") {
                ForEach(offers) { OpportunityRow(chat: chat, item: $0) }
            }
        }
        if !overview.commitments.isEmpty {
            ProjectSection("Commitments") {
                ForEach(overview.commitments) { CommitmentButton(chat: chat, item: $0, inOverview: true) }
            }
        }
        checks
        DisclosureGroup("Topic details") {
            heading.padding(10)
            decisions
        }
    }

    @ViewBuilder private var attention: some View {
        let blocker = topic.blocker?.nonEmpty.flatMap { text in overview.questions.contains { $0.title == text } ? nil : text }
        if blocker != nil || !overview.questions.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                Label {
                    Text("Needs You")
                } icon: {
                    Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                }
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                if let blocker { Text(verbatim: blocker).fixedSize(horizontal: false, vertical: true) }
                ForEach(overview.questions) { asked in
                    question(asked)
                    if asked.id != overview.questions.last?.id { Divider() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(.orange.opacity(0.09), in: .rect(cornerRadius: 14))
        }
    }

    private func question(_ asked: Prompt) -> some View {
        let title = asked.isApproval ? [asked.title, asked.line].compactMap(\.self).joined(separator: ". ").plainly : asked.short
        let action = asked.isQuestion ? "Answer" : "Review"
        return Button { reviewing = asked } label: {
            HStack(spacing: 8) {
                AdaptivePair(alignment: .firstTextBaseline, spacing: 12, stacked: 4) {
                    Text(verbatim: title)
                } trailing: {
                    Text(action).font(.callout.weight(.semibold)).foregroundStyle(.tint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .rowTapTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(action), \(title)")
        .accessibilityHint("Opens it in this topic")
    }

    private var taskList: some View {
        ProjectSection("Tasks", note: overview.total > 0 ? "\(overview.completed) of \(overview.total) complete" : nil) {
            ForEach(overview.tasks) { taskLink($0, next: $0.id == overview.nextTask?.id) }
            if !overview.closed.isEmpty {
                DisclosureGroup("Recently closed", isExpanded: $showClosed) {
                    ForEach(overview.closed) { taskLink($0) }
                }
                .frame(minHeight: ProjectRow.minimumHeight)
            }
        }
    }

    private func taskLink(_ item: WorkTask, next: Bool = false) -> some View {
        let row = ProjectRow(title: item.title, note: item.ready && item.plan?.deadline == nil ? "" : item.overviewNote,
                             icon: next ? "arrow.right.circle.fill" : item.icon,
                             warning: item.plan?.status == "review" || item.plan?.status == "overdue",
                             highlight: next ? "Up next" : nil)
        #if os(macOS)
        return NavigationLink(value: TaskRoute(id: item.id)) { row }.buttonStyle(.plain)
        #else
        return NavigationLink { ServerTaskDetail(chat: chat, id: item.id) } label: { row }.buttonStyle(.plain)
        #endif
    }

    @ViewBuilder private var checks: some View {
        let research = chat.researchLinks(in: topic.id).filter { link in !overview.research.contains { $0.id == link.id } }
        let finished = overview.monitors.filter { !$0.live }
        if !research.isEmpty || !overview.monitors.isEmpty {
            ProjectSection("Research & Monitors") {
                ForEach(research, id: \.researchKey) { link in
                    ResearchRow(chat: chat, link: link) { researchDetail = link }
                }
                ForEach(overview.monitors.filter(\.live)) { MonitorButton(chat: chat, item: $0) }
                if !finished.isEmpty {
                    DisclosureGroup("Finished monitors", isExpanded: $allMonitors) {
                        ForEach(finished) { MonitorButton(chat: chat, item: $0) }
                    }
                }
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            if topic.archived {
                Label("Archived", systemImage: "archivebox").font(.subheadline).foregroundStyle(.secondary)
            } else {
                HStack {
                    TopicContextButton(chat: chat, topic: topic).disabled(readOnly)
                    Spacer(minLength: 4)
                    Menu("Add", systemImage: "plus") {
                        Button("New Task…", systemImage: "checklist") { adding = true }.disabled(readOnly)
                        Button("New Web Monitor…", systemImage: "binoculars") { addingMonitor = true }.disabled(chat.readProblem != nil)
                    }
                    .fixedSize()
                    .help("Add to this topic")
                }
            }
            if let goal = topic.goal?.nonEmpty { Text(verbatim: goal) }
            if !topic.status.isEmpty && topic.status != topic.goal {
                Text(verbatim: topic.status).foregroundStyle(.secondary)
            }
            if overview.nextTask == nil, let next = overview.next, ![topic.goal, topic.status, topic.blocker].contains(next) {
                Label {
                    Text("\(Text("Next step").fontWeight(.semibold))  \(next)")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "arrow.turn.down.right").foregroundStyle(.tint)
                }
                .font(.callout)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Next step, \(next)")
            }
        }
    }

    @ViewBuilder private var decisions: some View {
        if !overview.decisions.isEmpty || !overview.answers.isEmpty {
            ProjectSection("Decisions") {
                ForEach(overview.decisions.prefix(allFacts ? .max : 4)) { DecisionFact(chat: chat, topic: topic, fact: $0, blocked: $blockedDecision) }
                more(overview.decisions.count, "Decisions", all: $allFacts)
                if !overview.answers.isEmpty {
                    DisclosureGroup("Your recent answers", isExpanded: $allAnswers) {
                        ForEach(overview.answers) { SettledQuestion(chat: chat, prompt: $0) }
                    }
                }
            }
        }
    }

    // MARK: Media and documents

    @ViewBuilder private var media: some View {
        let media = overview.files.filter(\.isMedia)
        if media.isEmpty { emptyTab("No shared photos or videos", icon: "photo.on.rectangle") }
        ForEach(media) { AttachmentButton(chat: chat, file: $0, inOverview: true) }
    }

    @ViewBuilder private var documents: some View {
        let files = overview.files.filter { !$0.isMedia }
        let research = overview.documents.filter(\.isResearch), notes = overview.documents.filter { !$0.isResearch }
        ProjectTimelineButton(chat: chat, topicID: topic.id)
        if overview.documents.isEmpty && files.isEmpty && chat.workspace?.records?.contains(where: { $0.topicId == topic.id }) != true {
            emptyTab("No documents yet", icon: "doc")
        }
        if !research.isEmpty {
            ProjectSection("Research") {
                ForEach(research) { report in
                    VStack(alignment: .leading, spacing: 2) {
                        DocumentButton(chat: chat, item: report, inOverview: true)
                        if report.outdated == true {
                            Label("Plan changed since this search", systemImage: "clock.badge.exclamationmark")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else if let saved = report.saved?.dayAndTime {
                            Text(report.rev == nil ? "Saved \(saved) · Version 1" : "Saved \(saved)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        if !notes.isEmpty || !files.isEmpty {
            ProjectSection("Documents & Files") {
                ForEach(notes.prefix(allDocuments ? .max : 4)) { DocumentButton(chat: chat, item: $0, inOverview: true) }
                more(notes.count, "Documents", all: $allDocuments)
                ForEach(files.prefix(allFiles ? .max : 4)) { AttachmentButton(chat: chat, file: $0, inOverview: true) }
                more(files.count, "Files", all: $allFiles)
            }
        }
    }

    private func emptyTab(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity).padding(.vertical, 32)
    }

    /// Below a list that starts with four.
    @ViewBuilder private func more(_ count: Int, _ name: String, all: Binding<Bool>) -> some View {
        if count > 4 {
            Button { all.wrappedValue.toggle() } label: {
                Text(all.wrappedValue ? "Show Fewer \(name)" : "Show All \(name)")
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: ProjectRow.minimumHeight, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct DecisionFact: View {
    let chat: ServerChat
    let topic: WorkTopic
    let fact: ProjectDecision
    @Environment(Model.self) private var model
    /// The last decision whose review found another draft in the way.
    @Binding var blocked: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProjectField(fact.label, fact.date.formatted(.dateTime.month().day()), emphasizeValue: false)
                .fontWeight(.medium)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: fact.detail).textSelection(.enabled)
            if let reason = fact.reason {
                Text("“\(reason)”").foregroundStyle(.secondary).textSelection(.enabled)
            }
            if let effects = fact.effects, !effects.isEmpty {
                DisclosureGroup("Affected work") {
                    ForEach(effects.enumerated(), id: \.offset) { Text(verbatim: $0.element) }
                }
            } else if fact.affected > 0 {
                Text(fact.affected == 1 ? "1 item affected" : "\(fact.affected) items affected")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let earlier = fact.earlier, !earlier.isEmpty {
                DisclosureGroup("Previous decisions") {
                    ForEach(earlier.enumerated(), id: \.offset) { _, old in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(old.date, style: .date).font(.caption).foregroundStyle(.secondary)
                            Text(verbatim: old.detail)
                            if let reason = old.reason { Text("“\(reason)”").foregroundStyle(.secondary) }
                            if let changes = old.effects, !changes.isEmpty {
                                Text(verbatim: changes.joined(separator: "\n")).font(.callout)
                            }
                        }
                        .textSelection(.enabled).padding(.vertical, 4)
                    }
                }
            }
            if !topic.archived {
                Button("Review impact…", systemImage: "arrow.triangle.branch", action: reviewImpact)
                    .buttonStyle(.textRow)
                    .accessibilityLabel("Review impact of \(fact.label)")
                if blocked == fact.id { Text("Finish your existing draft first.").foregroundStyle(.secondary) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
    }

    private func reviewImpact() {
        let text = "Review the effects of our decision “\(fact.label)” on dates, tasks, documents, budgets, research and monitors. Explain dependencies and propose changes. Don’t change anything."
        guard chat.reply == nil, chat.prepareDraft(text, for: topic.id) else {
            blocked = fact.id
            return
        }
        blocked = nil
        model.open(conversation: topic.id)
        model.composerRequest += 1
    }
}

extension SharedFile {
    var isMedia: Bool {
        kind == "image" || kind == "video" || ["mp4", "mov", "webm", "m4v"].contains((name as NSString).pathExtension.lowercased())
    }
}

private extension SavedDocument {
    var isResearch: Bool { research == true || source == "research" }
}

private extension WorkTask {
    var ready: Bool { state == "open" && (plan == nil || plan?.status == "ready") }
}
