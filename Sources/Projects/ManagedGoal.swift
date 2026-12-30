import SwiftUI

/// The goal Pip works towards by itself in a topic, with its workflow.
struct ManagedGoal: View {
    let chat: ServerChat
    let topic: WorkTopic
    @State private var editing = false
    @State private var researching = false
    @State private var question = ""

    private var paused: Bool { topic.managedPaused == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WorkflowSummary(chat: chat, topic: topic)
            if let goal = topic.managedGoal { progress(goal) }
            HStack {
                Button(topic.managedGoal == nil ? "Set a goal…" : "Edit goal…", systemImage: "target") { editing = true }
                if topic.managedGoal != nil {
                    Button(paused ? "Resume" : "Pause") { manage(paused ? "resume" : "pause") }
                    Button("Stop managing") { manage("stop") }
                }
            }
            .buttonStyle(.borderless).disabled(chat.changingWork)
            if topic.managedGoal != nil && !paused {
                Button("Delegate research…", systemImage: "magnifyingglass") { researching = true }
                    .buttonStyle(.borderless)
                if let review = chat.workspace?.reviews?.first(where: { $0.topicId == topic.id && !$0.stale }) {
                    Text("Next review · " + review.next.formatted()).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onCard()
        .alert("Delegate public research", isPresented: $researching) {
            TextField("Public question", text: $question)
            Button("Cancel", role: .cancel) {}
            Button("Research once") {
                Task {
                    if await chat.perform("manage_project", target: topic.id, rev: topic.rev, title: question, status: "research") != nil { question = "" }
                }
            }
            .disabled(question.isEmpty || question.count > 240)
        } message: {
            Text("This goes to search providers. Leave out private details.")
        }
        .sheet(isPresented: $editing) { GoalEditor(chat: chat, topic: topic) }
    }

    @ViewBuilder private func progress(_ goal: String) -> some View {
        Text(goal).font(.headline)
        if paused || chat.reviewsPaused {
            Text("Background work paused").foregroundStyle(.secondary)
        } else if let count = topic.taskCount, count > 0 {
            ProgressView(value: Double(topic.completedCount ?? 0), total: Double(count))
            Text("\(topic.completedCount ?? 0) of \(count) tasks complete").font(.caption)
        } else {
            Text("Waiting for the next project review").font(.caption)
        }
    }

    private func manage(_ status: String) {
        Task { await chat.perform("manage_project", target: topic.id, rev: topic.rev, status: status) }
    }
}

private struct GoalEditor: View {
    let chat: ServerChat
    /// As it was when the form opened. Only a goal changed elsewhere is a conflict, because Pip often changes the rest.
    @State private var topic: WorkTopic
    @State private var goal: String
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    init(chat: ServerChat, topic: WorkTopic) {
        self.chat = chat
        _topic = State(initialValue: topic)
        _goal = State(initialValue: topic.managedGoal ?? topic.goal ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Project goal").font(.title2.bold())
            TextField("What are we working toward?", text: $goal, axis: .vertical).softField()
            Text("Actions outside Waddleby need your approval.").foregroundStyle(.secondary)
            if let problem, !chat.changingWork { FormIssue(problem) }
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Start managing", action: save)
                    .buttonStyle(.borderedProminent)
                    .disabled(chat.changingWork || goal.trimmed.isEmpty || goal.count > 240)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 440)
        #endif
    }

    private func save() {
        guard let current = chat.workspace?.topics.first(where: { $0.id == topic.id }), current.managedGoal == topic.managedGoal else {
            problem = "The goal changed elsewhere. Copy your text and reopen this form."
            return
        }
        Task {
            if await chat.perform("manage_project", target: current.id, rev: current.rev, title: goal, status: "start") != nil {
                dismiss()
            } else { problem = "Couldn’t save the goal. Try again." }
        }
    }
}
