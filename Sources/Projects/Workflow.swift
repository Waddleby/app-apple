import SwiftUI

/// The steps Pip prepares one after the other. The owner approves each.
struct WorkflowSummary: View {
    let chat: ServerChat
    let topic: WorkTopic
    @State private var building = false
    @State private var revising: ProjectWorkflow?

    private var workflow: ProjectWorkflow? { chat.workspace?.workflows?.first { $0.topicId == topic.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let workflow {
                let draft = workflow.state == "draft"
                DisclosureGroup("Workflow · \(workflow.state.capitalized)") {
                    ForEach(workflow.steps.enumerated(), id: \.offset) { index, step in
                        let done = index < workflow.current || workflow.state == "completed"
                        ProjectRow(title: step.detail, note: step.label + " · " + step.tool.replacing("_", with: " ") + (step.taskId == nil ? "" : " · Completes a task"),
                                   icon: done ? "checkmark.circle.fill" : (index == workflow.current ? "circle.inset.filled" : "circle"))
                    }
                    Group {
                        if ["needs input", "interrupted"].contains(workflow.state), workflow.steps.indices.contains(workflow.current) {
                            Button("Revise step…") { revising = workflow }
                        }
                        if ["review", "paused"].contains(workflow.state) {
                            let paused = workflow.state == "paused"
                            Text("Pausing withdraws this review.").font(.caption).foregroundStyle(.secondary)
                            Button(paused ? "Resume" : "Pause") { change(workflow, paused ? "resume" : "pause") }
                        }
                        if workflow.canStop || draft {
                            Button(draft ? "Discard draft" : "Stop workflow", role: .destructive) { change(workflow, "stop") }
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }
            if workflow?.canStop != true {
                Button(workflow?.state == "draft" ? "Review plan…" : "New workflow…", systemImage: "point.3.connected.trianglepath.dotted") { building = true }
                    .buttonStyle(.borderless)
            }
        }
        // On the part that stays, so a form survives when the workflow changes elsewhere.
        .sheet(item: $revising) { WorkflowRevision(chat: chat, workflow: $0) }
        .sheet(isPresented: $building) {
            WorkflowBuilder(chat: chat, topic: topic, draft: workflow.flatMap { $0.state == "draft" ? $0 : nil })
        }
    }

    private func change(_ workflow: ProjectWorkflow, _ status: String) {
        Task { await chat.perform("workflow", target: workflow.id, rev: workflow.rev, status: status) }
    }
}

private struct WorkflowRevision: View {
    let chat: ServerChat
    let workflow: ProjectWorkflow
    @State private var detail: String
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    init(chat: ServerChat, workflow: ProjectWorkflow) {
        self.chat = chat
        self.workflow = workflow
        _detail = State(initialValue: workflow.steps[workflow.current].detail)
    }

    var body: some View {
        let answer = detail.trimmed
        VStack(alignment: .leading, spacing: 12) {
            Text("Revise step \(workflow.current + 1)").font(.headline)
            Text(workflow.steps[workflow.current].label).foregroundStyle(.secondary)
            TextField("Step instructions", text: $detail).softField()
            Text("\(answer.unicodeScalars.count)/320 · You review it again.").font(.caption)
            if failed { Text("Couldn’t change this step. Copy your edits and check the workflow.") }
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Prepare again") {
                    Task {
                        if await chat.perform("workflow", target: workflow.id, rev: workflow.rev, status: "revise", answer: answer) != nil {
                            dismiss()
                        } else { failed = true }
                    }
                }
                .buttonStyle(.borderedProminent).disabled(answer.isEmpty || answer.unicodeScalars.count > 320)
            }
            .disabled(chat.changingWork)
        }
        .padding(20)
        #if os(macOS)
        .frame(width: 430)
        #endif
    }
}

private struct WorkflowBuilder: View {
    struct Action: Identifiable {
        let account, tool, revision, name: String
        let write: Bool
        var id: String { account + "/" + tool }
    }
    struct Step: Identifiable {
        let id = UUID()
        var selection = ""
        var detail = ""
        var task: WorkTask?
        var complete = false
    }
    struct Submission: Encodable {
        let account, tool, revision, detail: String
        let taskId: String?
        let taskRev: Int?
    }

    let chat: ServerChat
    let topic: WorkTopic
    /// As it was when the sheet opened, so a change made elsewhere is a conflict.
    @State private var draft: ProjectWorkflow?
    @State private var steps = [Step(), Step()]
    @State private var choices: [Action] = []
    @State private var tasks: [WorkTask] = []
    @State private var issue: String?
    @State private var loaded = false
    @Environment(\.dismiss) private var dismiss

    init(chat: ServerChat, topic: WorkTopic, draft: ProjectWorkflow?) {
        self.chat = chat
        self.topic = topic
        _draft = State(initialValue: draft)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft == nil ? "New workflow" : "Review workflow").font(.title2.bold())
            Text("You approve each step.").foregroundStyle(.secondary)
            if let issue { Text(issue).foregroundStyle(.secondary) }
            if !loaded {
                ProgressView()
            } else if choices.isEmpty {
                Text("Allow an app action in Settings → Connectors.")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach($steps) { $step in
                            editor($step)
                            Divider()
                        }
                        Button("Add step", systemImage: "plus") { steps.append(Step()) }.disabled(steps.count >= 6)
                    }
                }
            }
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Start workflow") { Task { await start() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(chat.changingWork || steps.contains { $0.selection.isEmpty || $0.detail.trimmed.isEmpty || $0.detail.unicodeScalars.count > 320 })
            }
        }
        .padding(20)
        #if os(macOS)
        .frame(width: 500, height: 520)
        #endif
        .task { if !loaded { await load() } }
    }

    @ViewBuilder private func editor(_ step: Binding<Step>) -> some View {
        let value = step.wrappedValue
        Picker("Action", selection: step.selection) {
            Text("Choose an account and action").tag("")
            ForEach(choices) { Text($0.name).tag($0.id) }
        }
        .onChange(of: value.selection) { step.wrappedValue.complete = false }
        TextField("What should happen?", text: step.detail, axis: .vertical).softField()
        if !tasks.isEmpty && choices.contains(where: { $0.id == value.selection && $0.write }) {
            Picker("Task", selection: Binding { step.wrappedValue.task?.id ?? "" } set: { id in
                step.wrappedValue.task = tasks.first { $0.id == id }
                step.wrappedValue.complete = false
            }) {
                Text("No linked task").tag("")
                ForEach(tasks) { Text(verbatim: $0.title).tag($0.id) }
            }
            if value.task != nil {
                Toggle("Mark task complete after the app confirms this change", isOn: step.complete).font(.callout)
            }
        }
        if let index = steps.firstIndex(where: { $0.id == value.id }), index > 0 {
            Button("Move up") { steps.swapAt(index, index - 1) }
        }
        if steps.count > 2 {
            Button("Remove step") { steps.removeAll { $0.id == value.id } }
        }
    }

    private func load() async {
        tasks = (chat.workspace?.tasks ?? []).filter { $0.topicId == topic.id && $0.state == "open" }
        if tasks.count >= 2 { steps = tasks.prefix(6).map { Step(detail: $0.title, task: $0) } }
        do {
            let apps = try await chat.api.apps()
            try Task.checkCancellation()
            choices = apps.items.flatMap { app in
                guard let revision = app.revision else { return [Action]() }
                return (app.actions ?? []).map { tool in
                    Action(account: app.id, tool: tool, revision: revision, name: "\(app.title) · \(app.label) · \(tool.replacing("_", with: " "))",
                           write: app.writes?.contains(tool) == true)
                }
            }
            if let draft {
                steps = draft.steps.map { step in
                    let match = choices.first { $0.account == step.account && $0.tool == step.tool && $0.revision == step.revision }
                    if match == nil { issue = "An account or action changed. Choose it again." }
                    return Step(selection: match?.id ?? "", detail: step.detail)
                }
            }
        } catch {
            if Task.isCancelled { return }
            issue = "Couldn’t load actions."
        }
        loaded = true
    }

    private func start() async {
        let plan = steps.compactMap { step in
            choices.first { $0.id == step.selection }.map { action in
                let task = action.write && step.complete ? step.task : nil
                return Submission(account: action.account, tool: action.tool, revision: action.revision, detail: step.detail.trimmed,
                                  taskId: task?.id, taskRev: task?.rev)
            }
        }
        guard plan.count == steps.count else { return }
        guard let data = try? JSONEncoder().encode(plan), data.count <= 4096,
              await chat.perform("workflow", target: draft?.id ?? topic.id, rev: draft?.rev ?? topic.rev, status: draft == nil ? "start" : "accept",
                                 answer: String(decoding: data, as: UTF8.self)) != nil else {
            issue = "Couldn’t start. Check the steps, project and app permissions."
            return
        }
        dismiss()
    }
}
