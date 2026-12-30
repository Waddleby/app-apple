import SwiftUI

// Everything the assistant does for the owner: rows in Tasks and For You, one card in the conversation
// and one page. The server decides state, order and actions. Nothing here guesses them.

extension WorkItem {
    /// The words for a state. An unknown one stays readable, without a symbol of its own.
    var state: String {
        switch phase {
        case "decide": "Needs your decision"
        case "failed": "Needs your help"
        case "ready": "Ready to read"
        case "working": "Working"
        case "waiting": `repeat` == nil ? "Waiting" : "Repeats"
        case "todo": "To do"
        case "done": "Done"
        case "stopped": "Stopped"
        default: phase.replacing("_", with: " ").capitalized
        }
    }
    var sentence: String { line?.nonEmpty ?? state }
    private var checks: Bool { ["task", "commitment", "monitor"].contains(kind) }

    /// What happens next, short enough to line up with the other rows.
    func next(snoozed: Date?) -> String? {
        if let snoozed { return "Back " + Self.moment(snoozed) }
        guard let nextAt, group == "progress" || group == "todo" else { return nil }
        let clock = nextAt.formatted(date: .omitted, time: .shortened)
        switch `repeat` {
        case "daily": return "Every day " + clock
        case "weekly": return "Every " + nextAt.formatted(.dateTime.weekday(.abbreviated)) + " " + clock
        default: break
        }
        if group == "todo" { return "Due " + Self.moment(nextAt) }
        guard nextAt > .now else { return nil }
        return (checks ? "Checks " : "") + Self.moment(nextAt)
    }
    /// The same in full, for the page.
    var nextSentence: String? {
        guard let nextAt, !closed else { return nil }
        let time = nextAt.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute())
        return (group == "todo" ? "Due " : checks ? "Next check " : "Next ") + time + "."
    }
    private static func moment(_ date: Date) -> String {
        let clock = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return clock }
        if date > .now && date.timeIntervalSinceNow < 6 * 86400 { return date.formatted(.dateTime.weekday(.abbreviated)) + " " + clock }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// Secondary words people need to read. The system’s secondary label is about 3.4:1 on white, this is about 6:1.
struct ReadableStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        Color.primary.opacity(environment.colorSchemeContrast == .increased ? 0.85 : 0.65).resolve(in: environment)
    }
}
extension ShapeStyle where Self == ReadableStyle { static var readable: ReadableStyle { .init() } }

/// The state, as a shape first and a color second.
struct WorkMark: View {
    let item: WorkItem
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 24

    var body: some View {
        Group {
            switch item.phase {
            case "decide", "failed": Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.white, .orange)
            case "ready": Image(systemName: "doc.circle.fill").foregroundStyle(.white, .blue)
            case "working": ProgressView().controlSize(.small)
            case "waiting": Image(systemName: item.repeat == nil ? "clock" : "repeat").foregroundStyle(.secondary)
            case "todo": Image(systemName: "circle").foregroundStyle(.secondary)
            case "done": Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
            case "stopped": Image(systemName: "stop.circle").foregroundStyle(.secondary)
            default: Color.clear.frame(height: 1)
            }
        }
        .font(.title3).symbolRenderingMode(.palette).frame(width: width)
        .accessibilityElement(children: .ignore).accessibilityLabel(item.state)
    }
}

struct WorkRow<Trailing: View>: View {
    let chat: ServerChat
    let item: WorkItem
    @ViewBuilder let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let large = type.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            WorkMark(item: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.title).fontWeight(item.group == "needs" ? .semibold : .regular).foregroundStyle(.primary)
                let line = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                line {
                    Text(verbatim: chat.sentence(of: item))
                    if let next = item.next(snoozed: chat.snooze(of: item)?.until) {
                        if !large { Spacer(minLength: 4) }
                        Text(verbatim: next).monospacedDigit()
                    }
                }
                .font(.subheadline).foregroundStyle(.readable)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: ProjectRow.minimumHeight)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A row in a list that opens the page.
struct WorkLink: View {
    @Environment(Model.self) private var model
    let chat: ServerChat
    let item: WorkItem

    var body: some View {
        // A browser job is answered on its card in the conversation.
        if item.kind == "browser", item.group == "needs", let anchor = chat.jobAnchor(item.id) {
            Button {
                model.open(conversation: item.topicId)
                chat.messageTarget = anchor
            } label: { row }.buttonStyle(.plain)
        } else {
            NavigationLink(value: TaskRoute(id: item.id)) { row }.rowLink()
        }
    }

    private var row: some View {
        WorkRow(chat: chat, item: item) {
            if ProjectRow.linksNeedChevron { Image(systemName: "chevron.forward").font(.caption.weight(.medium)).foregroundStyle(.tertiary).accessibilityHidden(true) }
        }
    }
}

/// One compact card per item in the conversation. It changes in place.
struct WorkCard: View {
    @Environment(Model.self) private var model
    let chat: ServerChat
    let item: WorkItem

    var body: some View {
        let review = item.phase == "decide" && chat.snooze(of: item) == nil
        Button { model.openBeside(.work(item.id)) } label: {
            WorkRow(chat: chat, item: item) {
                if review {
                    Text("Review").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 7).background(.tint, in: .capsule)
                } else {
                    Image(systemName: "chevron.forward").font(.caption.weight(.medium)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
            }
            .padding(.leading, 12).padding(.trailing, review ? 10 : 14).padding(.vertical, 8)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .modifier(BesideOutline(id: item.id, enabled: true, radius: 18))
        .frame(maxWidth: 380).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 7)
    }
}

/// A reply that takes long, in what the owner wrote and what it does right now. It looks like the card of a browser job,
/// without a page. The answer takes its place.
struct ReplyCard: View {
    @Environment(Model.self) private var model: Model?
    @Environment(\.dynamicTypeSize) private var textSize
    let chat: ServerChat
    let item: WorkItem
    /// Right below its question, where the words would only repeat it.
    var below = false

    var body: some View {
        let asks = chat.asking(item), line = chat.sentence(of: item)
        VStack(alignment: .leading, spacing: 0) {
            Button { model?.openBeside(.work(item.id)) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: item.title).font(.subheadline.weight(.semibold))
                    Text(verbatim: line).font(.footnote.weight(asks.isEmpty ? .regular : .semibold))
                        .foregroundStyle(asks.isEmpty ? AnyShapeStyle(.readable) : AnyShapeStyle(WordColor(.yellow)))
                }
                .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                // The step has the whole width, also below a short question.
                .frame(maxWidth: .infinity, alignment: .leading)
                // The words keep their room, so nothing moves when they appear.
                .opacity(below ? 0 : 1)
                .overlay(alignment: .leading) {
                    if below {
                        Text(verbatim: line).font(.subheadline.weight(asks.isEmpty ? .regular : .semibold))
                            .foregroundStyle(asks.isEmpty ? AnyShapeStyle(.readable) : AnyShapeStyle(WordColor(.yellow)))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 8).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title).accessibilityValue(line).accessibilityHint("Opens the task").accessibilityAddTraits(.isButton)
            if let first = asks.first {
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    Text(verbatim: asks.count > 1 ? "\(asks.count) actions to review" : first.title).fixedSize(horizontal: false, vertical: true)
                    Button { model?.review(first.id) } label: { Text("Review").foregroundStyle(.white).frame(maxWidth: .infinity) }
                        .buttonStyle(CardButtonStyle(prominent: true))
                }
                .font(.subheadline).padding(14)
            }
        }
        .frame(maxWidth: 344, alignment: .leading)
        .background(Color.bubble).clipShape(.rect(cornerRadius: 18, style: .continuous))
        // Only the card is selected while its page is open, not its Review button.
        .accessibilityElement(children: .contain)
        .modifier(BesideOutline(id: item.id, enabled: true, radius: 18))
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 7)
    }
}

extension ServerChat {
    /// How an item that left the list ended, as far as this device knows.
    func ended(_ item: WorkItem) -> WorkItem {
        var over = item.finished
        guard item.kind == "reply" else { return over }
        let asked = messages.first { $0.id == item.id }
        if asked?.state == .failed {
            (over.phase, over.line) = ("failed", "Couldn’t finish. Try again in the chat.")
        } else if messages.contains(where: { $0.replyTo == item.id && $0.body == "Stopped this reply." }) {
            (over.phase, over.line) = ("stopped", "Stopped")
        } else if let asked, asked.state != .completed {
            (over.phase, over.line) = ("working", "Started again in the chat")
        } else if asked == nil { over.line = "Not running anymore" }
        return over
    }
    func sentence(of item: WorkItem) -> String {
        guard item.kind == "reply", !item.closed else { return item.sentence }
        return asking(item).isEmpty ? replyStep(item.id) : "Needs your approval"
    }

    /// The items a message shows as cards. Each has one place: the reply it started from. When that one
    /// isn’t loaded, the message that asked about it shows it instead.
    func cards(for message: ServerMessage) -> [WorkItem] {
        (workspace?.work ?? []).filter { item in
            // A prompt has its own card where it is asked.
            if item.kind == "prompt" || asked(by: message).contains(where: { $0.id == item.promptId }) { return false }
            // A browser job has a card of its own that shows more.
            if item.kind == "browser" || item.kind == "reply" { return false }
            if item.messageId == message.id { return true }
            // The cheap check first. The other one goes through the whole conversation.
            return commitment(of: item)?.notice == message.id && !visibleMessages.contains { $0.id == item.messageId }
        }
    }
}

// MARK: - Page

/// The open page, for the Task menu in the menu bar.
struct OpenTask {
    let chat: ServerChat
    let item: WorkItem
    let choose: (WorkChoice) -> Void
}
/// What needs a sheet or a question first.
enum WorkChoice: String, Identifiable {
    case time, plan, rename, values, stop
    var id: String { rawValue }
}

/// The actions of an item, in the page’s options and in the menu bar.
struct WorkActions: View {
    let chat: ServerChat?
    let item: WorkItem?
    /// The menu bar always shows the same commands and dims what doesn’t apply.
    var inMenuBar = false
    let choose: (WorkChoice) -> Void

    var body: some View {
        let actions = item?.actions
        let schedule = chat?.workspace?.schedules?.first { $0.id == item?.id }
        let task = chat?.workspace?.tasks.first { $0.id == item?.id }
        let monitor = chat?.workspace?.monitors?.contains { $0.id == item?.id } == true
        let open = item?.closed == false
        let timed = open && (item.flatMap { chat?.commitment(of: $0) } != nil || schedule != nil && schedule?.recordId == nil)
        Group {
            if inMenuBar {
                command("Start", "play", actions?.start)
                command("Check Now", "arrow.clockwise", actions?.check)
            }
            if inMenuBar || actions?.done != nil && item?.group == "progress" { command("Mark as Done", "checkmark", actions?.done) }
            if inMenuBar || timed { choice(schedule?.kind == "research" ? "Show Research…" : "Change Time…", "clock", .time, timed) }
            if inMenuBar || monitor { choice("Show Values…", "chart.xyaxis.line", .values, monitor) }
            if inMenuBar || task != nil {
                choice("Rename…", "pencil", .rename, task?.state == "open")
                choice("Plan and Files…", "list.bullet.indent", .plan, task != nil)
            }
            if let chat, let item, let later = chat.snooze(of: item) {
                Button("Ask Me Now", systemImage: "bell") {
                    Task { await chat.perform("unsnooze", target: later.target, rev: chat.workspace?.version, status: later.kind) }
                }
            } else if let chat, let item, let prompt = chat.prompt(of: item), !prompt.isApproval {
                Button("Ask Me in an Hour", systemImage: "clock.badge") {
                    Task { await chat.perform("snooze", target: prompt.id, rev: chat.workspace?.version, status: "decision", at: .now.addingTimeInterval(3600)) }
                }
            }
            if inMenuBar || actions?.stop != nil {
                Divider()
                Button("Stop Task", systemImage: "stop.circle", role: .destructive) {
                    guard let stop = actions?.stop else { return }
                    // A stop that Reopen can undo needs no question first.
                    if actions?.final == true { choose(.stop) } else { Task { await chat?.run(stop) } }
                }
                .disabled(actions?.stop == nil)
            }
            if inMenuBar { command("Reopen Task", "arrow.uturn.backward", open ? nil : actions?.reopen) }
        }
        .disabled(item == nil || chat?.changingWork == true || chat?.readProblem != nil)
    }

    private func command(_ title: LocalizedStringKey, _ symbol: String, _ action: WorkItem.Command?) -> some View {
        Button(title, systemImage: symbol) { if let action { Task { await chat?.run(action) } } }.disabled(action == nil)
    }
    private func choice(_ title: LocalizedStringKey, _ symbol: String, _ value: WorkChoice, _ allowed: Bool) -> some View {
        Button(title, systemImage: symbol) { choose(value) }.disabled(!allowed)
    }
}

/// Everything about one item, in the same order everywhere. Over the conversation on iPhone, beside it
/// on iPad and Mac, or pushed from a list.
struct WorkPage: View {
    let chat: ServerChat
    let id: String
    /// Nil when a list pushed the page.
    var place: DetailPlace?
    @State private var last: WorkItem?
    @State private var detail: WorkDetail?
    @State private var failed = false
    @State private var retry = 0
    @State private var choice: WorkChoice?
    @State private var stopping = false

    /// An answered question or a finished one-time check leaves the list. The page says so instead of closing.
    private var item: WorkItem? { chat.workItem(id) ?? last.map(chat.ended) }
    private var archived: Bool { chat.workspace?.topics.contains { $0.id == item?.topicId && $0.archived } == true }
    private var talks: Bool { item?.closed == false && !archived }

    var body: some View {
        Group {
            if let job = chat.browserJob(id) {
                BrowserJobPage(chat: chat, shown: job, place: place)
            } else if let item {
                page(item)
                    .task(id: [chat.workspace?.version ?? 0, retry]) { await load() }
                    .sheet(item: $choice) { sheet($0, item) }
                    .confirmationDialog("Stop this task?", isPresented: $stopping, titleVisibility: .visible) {
                        Button("Stop Task", role: .destructive) { if let stop = item.actions?.stop { Task { await chat.run(stop) } } }
                        Button("Keep Task", role: .cancel) {}
                    } message: { Text("You can’t reopen this one.") }
                    #if os(macOS)
                    .focusedSceneValue(\.waddlebyTask, OpenTask(chat: chat, item: item, choose: choose))
                    #endif
            } else {
                // The list ends after the newest closed items. An older task still opens.
                ServerTaskDetail(chat: chat, id: id, sheetRoot: true, usesTaskPath: place == nil)
            }
        }
        .onChange(of: chat.workItem(id), initial: true) { if let now = chat.workItem(id) { last = now } }
    }

    private func load() async {
        guard let known = chat.workItem(id) else { return }
        do {
            let loaded = try await chat.api.work(known.id)
            try Task.checkCancellation()
            detail = loaded
            failed = false
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private func choose(_ value: WorkChoice) {
        if value == .stop { stopping = true } else { choice = value }
    }

    @ViewBuilder private func page(_ item: WorkItem) -> some View {
        if let place {
            ProjectSheet(title: "Task", place: place, composes: false) { _ in
                content(item) {
                    // The Mac pane has its own toolbar for this. On iPad the toolbar belongs to the conversation.
                    #if os(iOS)
                    if place == .beside { options(item).labelStyle(.iconOnly).menuStyle(.button).buttonStyle(.bordered).buttonBorderShape(.circle).tint(.primary).controlSize(.large) }
                    #endif
                }
            } actions: {
                #if os(iOS)
                if place != .beside { options(item) }
                #endif
            }
            .safeAreaBar(edge: .bottom) { field(item) }
            #if os(macOS)
            .toolbar { ToolbarItem(placement: .primaryAction) { options(item) } }
            #endif
        } else {
            ScrollView {
                content(item) {}
                    .frame(maxWidth: 620, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity)
            }
            .background(Color.panel.ignoresSafeArea())
            .safeAreaBar(edge: .bottom) { field(item) }
            .toolbar { ToolbarItem(placement: .primaryAction) { options(item) } }
            .navigationTitle("Task").inlineTitle()
        }
    }

    private func content(_ item: WorkItem, @ViewBuilder options: () -> some View) -> some View {
        WorkContent(chat: chat, item: item, detail: detail, failed: failed, retry: { retry += 1 },
                    stop: item.kind == "reply" ? { stopping = true } : nil, options: options)
    }

    @ViewBuilder private func field(_ item: WorkItem) -> some View {
        if talks { TellField(chat: chat, item: item).id(item.id).chatColumn().padding(.vertical, 10) }
    }

    /// Nothing to choose, no button.
    @ViewBuilder private func options(_ item: WorkItem) -> some View {
        if !item.closed && (item.actions?.stop != nil || chat.prompt(of: item) != nil || item.kind == "task") {
            Menu("Task Options", systemImage: "ellipsis") { WorkActions(chat: chat, item: item, choose: choose) }
                .menuIndicator(.hidden).help("Task Options")
        }
    }

    @ViewBuilder private func sheet(_ choice: WorkChoice, _ item: WorkItem) -> some View {
        if choice == .time, let promise = chat.commitment(of: item) {
            CommitmentDetail(chat: chat, original: promise)
        } else if choice == .time, let link = chat.workspace?.schedules?.first(where: { $0.id == item.id })?.link {
            if link.kind == "research" { ResearchDetail(chat: chat, link: link) } else { ScheduleDetail(chat: chat, link: link) }
        } else if choice == .values {
            MonitorDetail(chat: chat, id: item.id)
        } else if choice == .rename, let task = chat.workspace?.tasks.first(where: { $0.id == item.id }) {
            WorkEditor(chat: chat, topic: task.topicId, task: task)
        } else {
            TaskSheet(chat: chat, id: item.id)
        }
    }
}

/// The page on its own, for example from a brief.
struct WorkSheet: View {
    let chat: ServerChat
    let id: String
    var body: some View {
        if chat.workItem(id) != nil { WorkPage(chat: chat, id: id, place: .sheet) } else { TaskSheet(chat: chat, id: id) }
    }
}

private struct WorkContent<Options: View>: View {
    let chat: ServerChat
    let item: WorkItem
    let detail: WorkDetail?
    let failed: Bool
    let retry: () -> Void
    /// A long reply has nothing else to offer, so its Stop needs no menu.
    var stop: (() -> Void)?
    @ViewBuilder let options: Options
    @Environment(Model.self) private var model
    @Environment(\.dismissDayPlan) private var dismissDayPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: item.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    options
                }
                if let prompt = chat.prompt(of: item) {
                    PromptCard(chat: chat, prompt: prompt).environment(\.cardPlace, .page)
                } else {
                    state
                    let asks = chat.asking(item)
                    if !asks.isEmpty { PromptRows(chat: chat, prompts: asks).environment(\.cardPlace, .page) }
                }
                if !item.closed, let goal = detail?.doneWhen?.nonEmpty {
                    Text(verbatim: "Done when: " + goal).font(.footnote).foregroundStyle(.readable)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
                }
            }
            if let detail, !detail.log.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Progress").font(.headline).accessibilityAddTraits(.isHeader).padding(.horizontal, 16)
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(detail.log.indices, id: \.self) { step(detail.log[$0], latest: $0 == 0) }
                    }
                    .modifier(TaskSurface())
                }
            } else if failed && detail == nil {
                HStack {
                    Text("Couldn’t load the progress.").foregroundStyle(.readable)
                    Button("Try Again", action: retry).buttonStyle(.borderless)
                }
                .padding(.horizontal, 16)
            }
            Button("Open " + chat.topicTitle(item.topicId), systemImage: "bubble.left") {
                dismissDayPlan?()
                model.open(conversation: item.topicId)
            }
            .buttonStyle(.borderless).padding(.horizontal, 16)
        }
    }

    /// One block says where things stand, and holds what the owner can do about it.
    private var state: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            WorkMark(item: item)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: chat.sentence(of: item)).font(.headline)
                let notes = [item.nextSentence, detail?.item.phase == item.phase ? detail?.detail?.nonEmpty : nil].compactMap { $0 }
                if !notes.isEmpty {
                    Text(verbatim: notes.joined(separator: " ")).font(.subheadline).foregroundStyle(.readable)
                }
                if !item.closed, let first = chat.workspace?.tasks.first(where: { $0.id == item.id })?.plan?.dependencies, !first.isEmpty {
                    ForEach(first, id: \.id) { part in
                        HStack(spacing: 8) {
                            Image(systemName: part.state == "done" ? "checkmark" : "ellipsis").font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
                            Text(verbatim: part.title)
                            Spacer(minLength: 8)
                            Text(part.state == "done" ? "Done" : "Comes first").foregroundStyle(.readable)
                        }
                        .font(.subheadline).padding(.top, 6).accessibilityElement(children: .combine)
                    }
                }
                if let result = detail?.result?.nonEmpty {
                    Text(verbatim: result).textSelection(.enabled).padding(.top, 8)
                }
                ForEach(chat.workspace?.documents?.filter { detail?.documentIds?.contains($0.id) == true } ?? []) {
                    DocumentButton(chat: chat, item: $0).padding(.top, 4)
                }
                if hasButtons {
                    AdaptiveRow(spacing: 8, stacked: 8) { buttons }
                        .modifier(QuietButtons()).padding(.top, 8)
                        .disabled(chat.locked)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .modifier(TaskSurface())
    }

    private var hasButtons: Bool {
        let actions = item.actions
        return actions?.start != nil || actions?.check != nil
            || actions?.done != nil && item.group != "progress" || actions?.reopen != nil && item.closed || stop != nil && actions?.stop != nil
    }
    @ViewBuilder private var buttons: some View {
        let actions = item.actions
        if let start = actions?.start { command(item.phase == "failed" ? "Try Again" : "Start", start) }
        if let check = actions?.check {
            command(["reopen_commitment": "Keep Waiting", "resume_monitor": "Resume"][check.action] ?? "Check Now", check)
        }
        if let done = actions?.done, item.group != "progress" { command("Mark as Done", done) }
        if let reopen = actions?.reopen, item.closed { command("Reopen", reopen) }
        if let stop, actions?.stop != nil { Button("Stop", action: stop) }
    }
    private func command(_ title: String, _ action: WorkItem.Command) -> some View {
        Button(title) { Task { await chat.run(action) } }
    }

    private static var symbols: [String: String] {
        ["started": "bubble.left", "progress": "checkmark", "waiting": "clock", "woke": "arrow.clockwise", "asked": "exclamationmark.bubble",
         "answered": "text.bubble", "sent": "paperplane", "result": "doc.text", "blocked": "exclamationmark.bubble", "failed": "xmark",
         "done": "checkmark", "stopped": "stop", "reopened": "arrow.uturn.backward"]
    }
    private func step(_ step: WorkDetail.Step, latest: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Group {
                if let symbol = Self.symbols[step.kind] { Image(systemName: symbol) } else { Color.clear.frame(height: 1) }
            }
            .font(.subheadline.weight(.medium)).foregroundStyle(latest ? .primary : .secondary).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: step.line).fontWeight(latest ? .medium : .regular)
                let today = Calendar.current.isDateInToday(step.at)
                Text(verbatim: (today ? "Today" : step.at.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) + ", "
                     + step.at.formatted(date: .omitted, time: .shortened))
                    .font(.footnote).foregroundStyle(.readable)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Opaque, so nothing from the conversation shows through the words.
private struct TaskSurface: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(Color.card, in: .rect(cornerRadius: 20, style: .continuous))
    }
}

/// Tinted on iPhone and iPad, so the shape survives on a glass sheet. The Mac keeps its neutral buttons.
private struct QuietButtons: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content.buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.accentColor)
        #else
        content.buttonStyle(.bordered).buttonBorderShape(.capsule)
        #endif
    }
}

/// A message about this item. It goes to the item’s own conversation, whichever one is open.
private struct TellField: View {
    let chat: ServerChat
    let item: WorkItem
    @Environment(Model.self) private var model
    @State private var note = ""
    @State private var sending = false
    @State private var status: String?
    @FocusState private var typing: Bool
    #if os(iOS)
    private let height: CGFloat = 48, inset: CGFloat = 2
    #else
    private let height: CGFloat = 34, inset: CGFloat = 4
    #endif

    var body: some View {
        let ready = !sending && !note.trimmed.isEmpty
        VStack(alignment: .leading, spacing: 6) {
            if let status {
                Text(verbatim: status).font(.callout).padding(.horizontal, 12).padding(.vertical, 7)
                    .glassEffect(.regular, in: .rect(cornerRadius: 14))
            }
            HStack(alignment: .bottom, spacing: 6) {
                TextField("Tell \(model.name) about this task", text: $note, axis: .vertical)
                    .lineLimit(1...5).textFieldStyle(.plain).padding(.vertical, 6).frame(minHeight: height)
                    .disabled(sending).focused($typing)
                    #if os(macOS)
                    .onKeyPress(keys: [.return], phases: .down) { press in
                        guard press.modifiers.isEmpty else { return .ignored }
                        send()
                        return .handled
                    }
                    #endif
                Button("Send to This Task", systemImage: "arrow.up", action: send)
                    .labelStyle(.iconOnly).fontWeight(.semibold).foregroundStyle(ready ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                    .frame(width: height - 2 * inset, height: height - 2 * inset)
                    .background(ready ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary), in: .circle.inset(by: 5 - inset > 0 ? 5 - inset : 0))
                    .contentShape(.circle)
                    .buttonStyle(.plain).disabled(!ready).padding(.vertical, inset)
            }
            .padding(.leading, 16).padding(.trailing, inset)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: height / 2, style: .continuous))
        }
        .onAppear { note = chat.workDraft(item.id) }
        .onChange(of: note) { chat.saveWorkDraft(note, id: item.id); if !note.isEmpty { status = nil } }
    }

    private func send() {
        let text = note.trimmed
        guard !text.isEmpty, !sending else { return }
        sending = true
        Task {
            defer { sending = false }
            do {
                try await chat.tell(item, text)
                note = ""
                #if os(iOS)
                typing = false // The keyboard covers the page the message was about.
                #endif
                status = "Sent. \(model.name) answers in \(chat.topicTitle(item.topicId))."
            } catch {
                status = "Not sent. " + (error as? ChatError ?? .unavailable).localizedDescription
            }
            if let status { AccessibilityNotification.Announcement(status).post() }
        }
    }
}
