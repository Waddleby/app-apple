import SwiftUI

extension WorkTask {
    var canRunDirectly: Bool {
        guard let plan else { return true }
        return plan.mode == "manual" && plan.ready
    }
}

extension TaskPlan {
    var label: String {
        switch status {
        case "overdue": "Deadline passed"
        case "blocked" where signal?.unavailable == true: "Check event source"
        case "blocked" where signal?.matched == false: "Waiting for event"
        case "blocked":
            (dependencies?.count { $0.state != "done" } ?? 0) == 1 ? "Waiting on one prerequisite" : "Waiting on prerequisites"
        case "scheduled": "Scheduled"
        case "running": mode == "research" ? "Researching" : "Preparing"
        case "stopped", "cancelled": "Plan stopped"
        case "deferred": "In your next brief"
        case "silent", "failed", "review": "Needs review"
        default: "Ready"
        }
    }

    var icon: String {
        switch status {
        case "scheduled", "deferred": "clock"
        case "blocked": "link"
        case "running": "sparkles"
        case "stopped", "cancelled", "silent", "failed", "review", "overdue": "exclamationmark.circle"
        default: "circle"
        }
    }

    var action: String {
        switch mode {
        case "research": "Search the public web"
        case "prepare": "Prepare a reply in this topic"
        default: "Wait for you"
        }
    }
}

// The inspector and Tasks tab own a path. Standalone sheets use their local stack.
struct RelatedTaskLink<Label: View>: View {
    let chat: ServerChat
    let id: String
    let usesTaskPath: Bool
    @ViewBuilder let label: () -> Label

    var body: some View {
        if usesTaskPath {
            NavigationLink(value: TaskRoute(id: id), label: label).rowLink()
        } else {
            NavigationLink { ServerTaskDetail(chat: chat, id: id) } label: { label() }.rowLink()
        }
    }
}

struct TaskPlanSection: View {
    let chat: ServerChat
    let task: WorkTask
    let usesTaskPath: Bool
    @State private var editing: WorkTask?
    @State private var removing: WorkTask?

    var body: some View {
        Section {
            if let plan = task.plan {
                if let date = plan.deadline {
                    LabeledContent("Deadline", value: date.dayAndTime)
                }
                if let source = plan.signal {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: source.title)
                            Text((source.unavailable == true ? "Unavailable" :
                                source.matched == true ? "Condition met" : "Waiting for a new match") + " · " + source.name)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    } icon: {
                        Image(systemName: source.unavailable == true ? "exclamationmark.circle" :
                                source.matched == true ? "checkmark.circle.fill" : "waveform.path.ecg")
                    }
                }
                ForEach(plan.dependencies ?? []) { dependency in
                    if dependency.kind == "task", chat.workspace?.tasks.contains(where: { $0.id == dependency.id }) == true {
                        RelatedTaskLink(chat: chat, id: dependency.id, usesTaskPath: usesTaskPath) { row(dependency) }
                    } else if dependency.kind == "commitment",
                              let promise = chat.workspace?.commitments?.first(where: { $0.id == dependency.id }) {
                        CommitmentButton(chat: chat, item: promise, inOverview: true)
                    } else { row(dependency) }
                }
                LabeledContent("When ready", value: plan.action)
                if let detail = plan.detail, !detail.isEmpty {
                    Text(verbatim: detail).textSelection(.enabled)
                }
            }
            if task.state == "open" {
                AdaptivePair(gap: 16) { editButton } trailing: { if task.plan != nil { removeButton } }
                    .buttonStyle(.borderless)
                    .multilineTextAlignment(.leading)
                #if os(macOS)
                .controlSize(.regular)
                .padding(.vertical, 4)
                #endif
                .disabled(chat.locked)
                .confirmationDialog("Remove this plan and stop any pending work?",
                                    isPresented: $removing.isPresent(),
                                    titleVisibility: .visible, presenting: removing) { item in
                    Button("Remove Plan", role: .destructive) {
                        Task { await chat.perform("remove_plan", target: item.id, rev: item.rev) }
                    }
                } message: { _ in Text("The task stays on your list.") }
            }
        } header: {
            Text("Plan")
        } footer: {
            if task.state == "open" {
                if let plan = task.plan {
                    if plan.status == "review" {
                        Text("The project changed. Check the instructions and deadline.")
                    } else if ["stopped","silent","failed","cancelled","overdue"].contains(plan.status) {
                        Text("Check the deadline and what must happen first, then save again.")
                    } else if plan.mode != "manual" {
                        Text("Pip does this once, when everything before it is done. It can’t change anything in your apps.")
                    }
                } else {
                    Text("Set a deadline or wait for an event, task or commitment.")
                }
            }
        }
        .sheet(item: $editing) { TaskPlanEditor(chat: chat, task: $0) }
    }

    private var editButton: some View {
        Button { editing = task } label: {
            Text(task.plan == nil ? "Add a Plan…" : (task.plan?.status == "review" ? "Review Plan…" : "Edit Plan…"))
                #if os(iOS)
                .frame(minHeight: 44)
                #endif
        }
    }

    private var removeButton: some View {
        Button(role: .destructive) { removing = task } label: {
            Text("Remove Plan…")
                #if os(iOS)
                .frame(minHeight: 44)
                #endif
        }
    }

    private func row(_ item: PlanRequirement) -> some View {
        Label {
            RequirementLabel(item: item, topic: chat.topicTitle(item.topicId))
        } icon: {
            Image(systemName: item.state == "done" ? "checkmark.circle.fill" : item.state == "cancelled" ? "minus.circle" : "circle")
                .foregroundStyle(item.state == "done" ? Color.accentColor : .secondary)
        }.padding(.vertical, 4)
    }
}

private struct RequirementLabel: View {
    let item: PlanRequirement
    let topic: String

    var body: some View {
        let state = item.state == "done" ? "Complete" : item.state.capitalized
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: item.title)
            Text(verbatim: "\(item.kind.capitalized) · \(state) · \(topic)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

struct TaskPlanEditor: View {
    let chat: ServerChat
    let task: WorkTask
    let choices: [PlanRequirement]
    let sources: [PlanSource]
    @State private var signalKey: String
    @Environment(\.dismiss) private var dismiss
    @State private var mode: String
    @State private var detail: String
    @State private var selected: Set<String>
    @State private var includeDate: Bool
    @State private var deadline: Date
    @State private var filter = ""
    @State private var failed = false

    init(chat: ServerChat, task: WorkTask) {
        self.chat = chat
        self.task = task
        _signalKey = State(initialValue: task.plan?.signal?.key ?? "")
        sources = (chat.workspace?.planSources ?? []).filter {
            $0.topicId == nil || $0.topicId == task.topicId ||
                $0.kind == "homeassistant" && $0.topicId == chat.account.chatId
        }
        let current = task.plan?.dependencies ?? []
        _selected = State(initialValue: Set(current.map(\.id)))
        _mode = State(initialValue: task.plan?.mode ?? "manual")
        _detail = State(initialValue: task.plan?.detail ?? "")
        _deadline = State(initialValue: task.plan?.deadline ?? Date.now.addingTimeInterval(86400))
        _includeDate = State(initialValue: task.plan?.deadline != nil)
        var items = current
        var known = Set(current.map(\.id))
        for other in chat.workspace?.tasks ?? [] where other.id != task.id && other.state != "cancelled" && known.insert(other.id).inserted {
            items.append(PlanRequirement(id: other.id, topicId: other.topicId, title: other.title, state: other.state, kind: "task", rev: other.rev))
        }
        for other in chat.workspace?.commitments ?? [] where other.state != "cancelled" && known.insert(other.id).inserted {
            items.append(PlanRequirement(id: other.id, topicId: other.topicId, title: other.title, state: other.state, kind: "commitment", rev: other.rev))
        }
        choices = items
    }

    private var source: PlanSource? { sources.first { $0.key == signalKey } }

    private var matches: [PlanRequirement] {
        choices.filter {
            filter.isEmpty || $0.title.localizedStandardContains(filter) ||
                chat.topicTitle($0.topicId).localizedStandardContains(filter)
        }
    }

    private var brief: String { detail.trimmed }
    private var selectedItems: [PlanRequirement] { choices.filter { selected.contains($0.id) } }
    private var caution: String? {
        if !signalKey.isEmpty && source?.version == nil {
            return "That event is gone. Choose another one."
        }
        if selected.count > 12 { return "Choose up to 12 prerequisites." }
        if selectedItems.contains(where: { $0.state == "cancelled" }) { return "Remove cancelled prerequisites." }
        if includeDate && deadline <= .now { return "Choose a future deadline." }
        if mode != "manual" {
            if selected.isEmpty && signalKey.isEmpty { return "Choose an event or a prerequisite." }
            if brief.isEmpty || brief.unicodeScalars.count > 240 || brief.contains(where: \.isNewline) {
                return "Add a one-line brief of up to 240 characters."
            }
            if mode == "research" && (brief.contains(where: { "@{}".contains($0) }) || brief.contains("://")) {
                return "Remove addresses, links and placeholders."
            }
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(verbatim: task.title).font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Toggle("Deadline", isOn: $includeDate)
                    if includeDate {
                        DatePicker("Due", selection: $deadline)
                            #if os(iOS)
                            .labelsHidden()
                            #endif
                    }
                } footer: {
                    if mode == "manual" && !includeDate && selected.isEmpty && signalKey.isEmpty {
                        Text(choices.isEmpty && sources.isEmpty ? "Set a deadline to save this plan." :
                            "Set a deadline or choose something to wait for.")
                    }
                }
                if !sources.isEmpty || !signalKey.isEmpty {
                    Section {
                        Picker("Start after", selection: $signalKey) {
                            Text("No event").tag("")
                            if source == nil && !signalKey.isEmpty {
                                Text("Unavailable event").tag(signalKey)
                            }
                            ForEach(sources, id: \.key) { option in
                                Text(verbatim: option.name + " · " + option.title).tag(option.key)
                            }
                        }
                    } header: {
                        Text("Event")
                    } footer: {
                        if let source {
                            Text(source.kind == "monitor" || source.kind == "homeassistant" ?
                                "Waits for the next match." :
                                "Waits for the next change. Its content stays out of web searches.")
                        } else {
                            Text("Wait for a monitor, a routine or an item in an app.")
                        }
                    }
                }
                if task.topicId != chat.account.chatId {
                    Section {
                        Picker("When ready", selection: $mode) {
                            Text("Wait for me").tag("manual")
                            Text("Prepare a reply").tag("prepare")
                            Text("Research the web").tag("research")
                        }
                        if mode != "manual" {
                            TextField(mode == "research" ? "Public research question" : "What should Pip prepare?", text: $detail, axis: .vertical)
                                .lineLimit(2...5)
                        }
                    } footer: {
                        if mode == "research" { Text("This is searched on the web. Leave out private details.") }
                        if mode == "prepare" { Text("Pip uses only this topic.") }
                    }
                }
                if let problem = chat.readProblem {
                    Label(problem.localizedDescription, systemImage: "exclamationmark.circle")
                } else if failed {
                    Label("Couldn’t save the plan. Do two tasks wait for each other?",
                          systemImage: "exclamationmark.circle")
                }
                if let caution {
                    Label(caution, systemImage: "info.circle").font(.callout)
                }
                prerequisites
            }
            .formStyle(.grouped)
            .navigationTitle("Task Plan")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .toolbar {
                EditorToolbar(canSave: !chat.locked && caution == nil && (includeDate || !selected.isEmpty || !signalKey.isEmpty),
                              dismiss: dismiss, save: save)
            }
        }
        #if os(macOS)
        .frame(minWidth: 340, idealWidth: 500, minHeight: 320, idealHeight: 510)
        #endif
    }

    private var prerequisites: some View {
        let visible = matches
        return Section {
            if choices.count > 6 || !filter.isEmpty {
                TextField("Find a task, commitment or topic", text: $filter)
            }
            if choices.isEmpty {
                Text("Other tasks and commitments will appear here.").foregroundStyle(.secondary)
            } else if visible.isEmpty {
                Text("No matches. Try another title or topic.").foregroundStyle(.secondary)
            }
            ForEach(visible) { choice in
                Toggle(isOn: Binding(get: { selected.contains(choice.id) }, set: { value in
                    if value { selected.insert(choice.id) } else { selected.remove(choice.id) }
                })) {
                    RequirementLabel(item: choice, topic: chat.topicTitle(choice.topicId))
                        .padding(.vertical, 3)
                }
                #if os(macOS)
                .toggleStyle(.checkbox)
                #endif
            }
        } header: {
            Text(selected.isEmpty ? "Wait for" : "Wait for · \(selected.count) selected")
                .monospacedDigit()
        } footer: {
            Text("All of these must be done first.")
        }
    }

    private func save() {
        let refs = selectedItems.map { PlanEdit.Reference(id: $0.id, rev: $0.rev) }
        var value = PlanEdit(mode: mode, detail: mode == "manual" ? nil : brief,
                             deadline: includeDate ? deadline.ISO8601Format() : nil,
                             after: refs.isEmpty ? nil : refs)
        if let source, let version = source.version {
            value.signal = .init(kind: source.kind, id: source.id, version: version)
        }
        Task {
            if await chat.perform("set_plan", target: task.id, rev: task.rev, plan: value) != nil {
                dismiss()
            } else { failed = true }
        }
    }
}
