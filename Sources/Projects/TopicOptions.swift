import SwiftUI

struct TopicOptions: View {
    let chat: ServerChat
    let topic: WorkTopic
    @Environment(Model.self) private var model

    @State private var showingBudget = false
    @State private var showingLimits = false
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        if let selected = model.topic, selected.id.uuidString.lowercased() == topic.id {
            let block = model.archiveBlock(selected)
            let readOnly = model.readOnly || chat.changingWork
            Menu("Topic Actions", systemImage: "ellipsis") {
                if model.readOnly {
                    Text(chat.waiting("Reconnect to change this topic."))
                } else if chat.changingWork {
                    Text("Updating workspace…")
                }
                if topic.budget?.items.isEmpty == false {
                    Button("View Budget…", systemImage: "creditcard") { showingBudget = true }
                }
                if topic.limits != nil && !topic.archived {
                    Button("Edit Requirements…", systemImage: "slider.horizontal.3") { showingLimits = true }
                        .disabled(readOnly)
                }
                Button("Rename Topic…", systemImage: "pencil") { name = topic.title; renaming = true }
                    .disabled(readOnly)
                if !topic.archived {
                    Button(topic.pinned ? "Unpin Topic" : "Pin Topic", systemImage: topic.pinned ? "pin.slash" : "pin") {
                        Task { await chat.perform(topic.pinned ? "unpin" : "pin", target: topic.id, rev: topic.rev) }
                    }
                    .disabled(readOnly)
                    Divider()
                }
                Button(topic.archived ? "Unarchive Topic" : "Archive Topic",
                       systemImage: topic.archived ? "arrow.uturn.backward" : "archivebox") {
                    model.done(selected.id, !topic.archived)
                }
                .disabled(readOnly || block != nil)
                if let block { Text(block) }
            }
            .menuIndicator(.hidden)
            .alert("Rename Topic", isPresented: $renaming) {
                TextField("Topic name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let title = String(name.trimmed.prefix(100))
                    Task { await chat.perform("update_topic", target: topic.id, rev: topic.rev, title: title) }
                }
                .disabled(readOnly || name.trimmed.isEmpty)
            }
            .sheet(isPresented: $showingBudget) { BudgetDetail(chat: chat, topicID: topic.id) }
            .sheet(isPresented: $showingLimits) { ProjectLimitsEditor(chat: chat, topic: topic) }
            .help("Topic Actions")
            .accessibilityLabel("Topic Actions for \(topic.title)")
        }
    }
}
