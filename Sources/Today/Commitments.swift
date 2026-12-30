import SwiftUI

private extension Commitment {
    var label: String {
        switch state {
        case "due": "Follow up"
        case "done": "Done"
        case "cancelled": "Stopped"
        case "waiting" where waitingOn == "other": "Waiting for a reply"
        case "waiting" where waitingOn == "owner": "Waiting on you"
        default: "Waiting"
        }
    }
    var icon: String {
        switch state {
        case "due": "bell.badge"
        case "done": "checkmark.circle"
        case "cancelled": "minus.circle"
        default: "hourglass"
        }
    }
}

struct CommitmentButton: View {
    let chat: ServerChat
    let item: Commitment
    var inOverview = false
    @State private var showing = false

    private var note: String {
        let status = "\(item.label) · \(item.checkOnly == true ? "Check in " : "")\(item.dueAt.dayAndTime)"
        return inOverview ? status : status + "\n" + chat.topicTitle(item.topicId)
    }

    var body: some View {
        Button { showing = true } label: {
            ProjectRow(title: item.title, note: note, icon: item.icon)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing) { CommitmentDetail(chat: chat, original: item) }
    }
}

struct CommitmentDetail: View {
    @Environment(\.dismissDayPlan) private var dismissDayPlan
    let chat: ServerChat
    let original: Commitment
    @Environment(\.dismiss) private var dismiss
    @State private var edit: Commitment?
    @State private var newDue = Date.now
    @State private var stopping: Commitment?
    @Environment(Model.self) private var model
    @State private var failed = false

    private func connect(_ item: Commitment, _ choice: String, _ key: String, _ revision: Int? = nil) {
        failed = false
        Task {
            if await chat.perform("connect_commitment", target: item.id, rev: item.rev, restore: revision, status: choice, answer: key) == nil {
                failed = true
            }
        }
    }

    @ViewBuilder private func provenance(_ item: Commitment) -> some View {
        let rows = (item.trail ?? []).filter { $0.kind != "separate" }
        let assignments = chat.workspace?.assignments ?? []
        if !rows.isEmpty || (item.active && !assignments.isEmpty) {
            Section {
                ForEach(rows.enumerated(), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: row.label + (row.kind == "suggestion" ? " · Possible match" : "")).font(.caption).foregroundStyle(.secondary)
                        if let title = row.title ?? row.ref { Text(verbatim: title).textSelection(.enabled) }
                        if let key = row.id {
                            if row.kind == "origin" {
                                Button("Open conversation") {
                                    dismiss()
                                    dismissDayPlan?()
                                    model.open(conversation: item.topicId)
                                }
                            } else if item.active {
                                switch row.kind {
                                case "assignment": Button("Unlink") { connect(item, "separate", key) }
                                case "suggestion":
                                    HStack {
                                        Button("Link") { connect(item, "link", key) }
                                        Button("Keep separate") { connect(item, "separate", key) }
                                    }
                                case "possible": Button("Combine and keep this deadline") { connect(item, "merge", key, row.rev) }
                                case "merged": Button("Undo combination") { connect(item, "split", key, row.rev) }
                                default: EmptyView()
                                }
                            }
                        }
                    }.buttonStyle(.borderless)
                }
                if item.active && !assignments.isEmpty {
                    Menu("Link a task from an app") {
                        ForEach(assignments) { task in
                            Button(task.title + " · " + task.note) { connect(item, "link", task.id) }
                        }
                    }
                }
            } header: {
                Text("Sources and progress")
            } footer: {
                Text("Keeps this check date and stops the other reminder.")
            }.disabled(chat.locked)
        }
    }

    private func sources(_ item: Commitment) -> [String] {
        [item.source, item.alsoWatch].compactMap { $0?.nonEmpty }.map { id in
            chat.workspace?.connections?.first { $0.id == id }?.name ?? id
        }
    }

    private func save(_ action: String, _ item: Commitment, at: Date? = nil) {
        failed = false
        Task {
            if await chat.perform(action, target: item.id, rev: item.rev, at: at) != nil { dismiss() }
            else { failed = true; edit = nil }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let item = chat.workspace?.commitments?.first(where: { $0.id == original.id }) {
                    Section {
                        Text(verbatim: item.title).font(.headline).accessibilityAddTraits(.isHeader)
                        if chat.readProblem != nil {
                            Label("Last known status. " + chat.waiting("Reconnect to change this."), systemImage: "wifi.exclamationmark")
                                .font(.callout)
                        }
                        ProjectField(item.checkOnly == true ? "Check in" : "Check by", item.dueAt.dayAndTime)
                        ProjectField("Conversation", chat.topicTitle(item.topicId))
                        let names = sources(item)
                        if !names.isEmpty {
                            ProjectField(names.count == 1 ? "Source" : "Sources", names.formatted(.list(type: .and)))
                        }
                        if let cue = item.cue?.nonEmpty {
                            ProjectField("Watch for", cue)
                        }
                    } header: {
                        Label(item.label, systemImage: item.icon)
                    } footer: {
                        if item.active {
                            Text("\(model.name) asks you in chat if this is still open. Nobody else gets a message.")
                        }
                    }
                    provenance(item)
                    if let goal = item.goal, !goal.isEmpty {
                        Section("What counts as done") { Text(verbatim: goal) }
                    }
                    if let proof = item.evidence?.nonEmpty {
                        Section("Completion evidence") { Text(verbatim: proof).textSelection(.enabled) }
                    }
                    if item.active {
                        if let owner = item.waitingOn?.nonEmpty {
                            ProjectField("Waiting on", owner == "owner" ? "You" : owner == "pip" ? model.name : "Someone else")
                        }
                        if let blocker = item.blocker?.nonEmpty { ProjectField("Blocked by", blocker) }
                        if let next = item.nextStep?.nonEmpty { ProjectField("Next step", next) }
                    }
                    let linked = (chat.workspace?.tasks ?? []).filter { task in
                        !task.closed && task.plan?.dependencies?.contains { $0.id == item.id } == true
                    }
                    if !linked.isEmpty {
                        Section("Tasks depending on this") {
                            ForEach(linked) { task in Text(verbatim: task.title) }
                        }
                    }
                    if item.active { controls(item) }
                    if !item.active && edit != nil {
                        Text("Tracking ended before you saved the new deadline.").font(.callout)
                    } else if failed {
                        FormIssue("This may have changed. Check its status first.")
                    }
                } else if chat.workspace == nil && chat.readProblem == nil {
                    ProgressView("Loading commitment…")
                } else {
                    ContentUnavailableView("Commitment unavailable", systemImage: "hourglass",
                        description: Text(chat.readProblem == nil ? "Check Tasks for current commitments." : chat.waiting("Reconnect to check the latest status.")))
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Commitment").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .withinDisplayRegion()
        .confirmationDialog("Stop tracking this commitment?", isPresented: $stopping.isPresent(), titleVisibility: .visible, presenting: stopping) { item in
            Button("Stop tracking", role: .destructive) { save("cancel_commitment", item) }
            Button("Keep tracking", role: .cancel) {}
        } message: { item in
            Text(verbatim: item.title)
        }
        #if os(macOS)
        .frame(minWidth: 360, idealWidth: 480, maxWidth: .infinity,
               minHeight: 300, idealHeight: 440, maxHeight: .infinity)
        .presentationSizing(.fitted)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }

    @ViewBuilder private func choices(_ item: Commitment) -> some View {
        Button("Mark done", systemImage: "checkmark.circle") { save("complete_commitment", item) }
        Button("Change deadline…", systemImage: "calendar") {
            newDue = max(item.dueAt, Date.now.addingTimeInterval(3600))
            edit = item
        }
        Button("Stop tracking…", role: .destructive) { stopping = item }
    }

    private func controls(_ item: Commitment) -> some View {
        let unavailable = chat.locked
        return Section {
            if let edit {
                #if os(iOS)
                VStack(alignment: .leading, spacing: 6) {
                    Text("New deadline").accessibilityHidden(true)
                    DatePicker("New deadline", selection: $newDue, in: Date.now...).labelsHidden()
                }
                .disabled(unavailable)
                #else
                DatePicker("New deadline", selection: $newDue, in: Date.now...).disabled(unavailable)
                #endif
                if edit.rev != item.rev {
                    FormIssue("This changed. Cancel and check the new deadline.")
                } else if newDue <= Date.now {
                    Text("Choose a future deadline.").font(.callout)
                }
                Button("Save deadline") { save("reschedule_commitment", edit, at: newDue) }
                    .disabled(unavailable || newDue <= Date.now || edit.rev != item.rev)
                Button("Cancel edit") { self.edit = nil }
            } else {
                #if os(macOS)
                AdaptiveRow(spacing: 8, stacked: 8) { choices(item) }
                    .labelStyle(.titleOnly)
                    .disabled(unavailable)
                #else
                Group { choices(item) }.disabled(unavailable)
                #endif
            }
        } footer: {
            if chat.changingWork { Text("Updating workspace…") }
        }
    }
}
