import SwiftUI

private enum Involvement: String, CaseIterable {
    case lead, contribute, follow

    var title: String {
        switch self {
        case .lead: "I lead"
        case .contribute: "I contribute"
        case .follow: "I follow"
        }
    }

    var explanation: String {
        switch self {
        case .lead: "Flag blockers I can resolve, even when nobody mentions me."
        case .contribute: "Prioritize requests and deadlines for my part of the work."
        case .follow: "Keep routine updates quiet unless I’m needed."
        }
    }
}

private extension WorkTopic {
    var contextCaption: String {
        guard let area = context?.area, !area.isEmpty else { return "Set context" }
        let role = Involvement(rawValue: context?.responsibility ?? "")
        return [areaTitle(area), role?.title].compactMap { $0 }.joined(separator: " · ")
    }
}

struct TopicContextButton: View {
    let chat: ServerChat
    let topic: WorkTopic
    var showTitle = false
    @State private var editing: WorkTopic?

    var body: some View {
        let proposed = topic.context?.state == "suggested"
        let caption = (proposed ? "Review · " : "") + topic.contextCaption
        let icon = LifeArea(rawValue: topic.context?.area ?? "")?.symbol ?? "tag"
        Button { editing = topic } label: {
            if showTitle {
                ProjectRow(title: topic.title, note: caption, icon: icon)
            } else {
                Label(caption, systemImage: icon).font(.callout).foregroundStyle(.tint)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: ProjectRow.minimumHeight, minHeight: ProjectRow.minimumHeight)
                    .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
        .lineLimit(nil)
        .accessibilityLabel(Text(verbatim: showTitle ? topic.title : caption))
        .accessibilityValue(Text(verbatim: showTitle ? caption : ""))
        .accessibilityHint(proposed ? "Review Pip’s suggestion before it takes effect." : "Edit the area and your role.")
        .disabled(chat.changingWork || topic.archived)
        .sheet(item: $editing) { TopicContextEditor(chat: chat, original: $0) }
    }
}

struct PersonalContextView: View {
    let chat: ServerChat

    var body: some View {
        let topics = chat.workspace?.topics.filter { !$0.archived } ?? []
        WorkList {
            Section {
                if let problem = chat.readProblem {
                    ReadProblem(title: chat.workspace == nil ? "Context unavailable" : "Context may be out of date", problem: problem)
                } else if chat.workspace == nil {
                    ProgressView("Loading context…")
                }
            }
            topicSection("Review suggestions", rows: topics.filter { $0.context?.state == "suggested" })
            topicSection("Confirmed projects", rows: topics.filter { $0.context?.state == "confirmed" })
            topicSection("Unclassified", rows: topics.filter {
                let state = $0.context?.state ?? ""
                return state.isEmpty || state == "cleared"
            })
            if topics.isEmpty && chat.workspace != nil && chat.readProblem == nil {
                Section {
                    Text("Create a topic to set its area and your role.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .navigationTitle("Personal Context").inlineTitle()
    }

    @ViewBuilder private func topicSection(_ title: String, rows: [WorkTopic]) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows) { TopicContextButton(chat: chat, topic: $0, showTitle: true) }
            }
        }
    }
}

private struct TopicContextEditor: View {
    let chat: ServerChat
    let original: WorkTopic
    @Environment(\.dismiss) private var dismiss
    @State private var area: String
    @State private var newName = ""
    @FocusState private var editingName: Bool
    @State private var role: String

    // A colon cannot occur in a server area key.
    private static let create = ":new"
    private var creating: Bool { area == Self.create }
    private var selectedArea: String { creating ? newName.trimmed.lowercased() : area }
    private var areaIssue: String? {
        if !creating { return area.isEmpty ? "Choose an area or create one." : nil }
        if let issue = areaNameIssue(selectedArea) { return issue }
        if chat.areaKeys.contains(selectedArea) { return "This area already exists. Choose it from the list." }
        return nil
    }

    @State private var failed = false

    init(chat: ServerChat, original: WorkTopic) {
        self.chat = chat
        self.original = original
        _area = State(initialValue: original.context?.area ?? "")
        _role = State(initialValue: original.context?.responsibility ?? "")
    }

    var body: some View {
        let suggested = original.context?.state == "suggested"
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: original.title).font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        if suggested {
                            Text("Pip’s suggestion. Confirm it to use it.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Picker("Area", selection: $area) {
                        Text("Choose…").tag("")
                        ForEach(Set(chat.areaKeys + [original.context?.area ?? ""]).filter { !$0.isEmpty }.sorted(), id: \.self) {
                            Text(areaTitle($0)).tag($0)
                        }
                        Divider()
                        Text("New Area…").tag(Self.create)
                    }
                    if creating {
                        TextField("Area name", text: $newName, prompt: Text("Travel, Family, Volunteering"))
                            .focused($editingName)
                            .onAppear { editingName = true }
                    }
                    Picker("My role", selection: $role) {
                        Text("Unspecified").tag("")
                        ForEach(Involvement.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let areaIssue {
                            Text(areaIssue)
                        } else if creating {
                            Text("Add a timing rule for it in Your Day.")
                        }
                        Text(Involvement(rawValue: role)?.explanation ?? "Optional. Helps Pip prioritize updates.")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    NavigationLink {
                        Relationships(chat: chat, topicID: original.id, canEdit: !original.archived)
                    } label: {
                        Label("People, Places & Projects", systemImage: "point.3.connected.trianglepath.dotted")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let state = original.context?.state, state != "cleared" {
                    Section {
                        Button(suggested ? "Dismiss Suggestion" : "Clear Context", role: .destructive) { submit(clear: true) }
                            .disabled(chat.changingWork)
                    } footer: {
                        Text("Your topic stays. Pip won’t suggest this again.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .formStyle(.grouped)
            .lineLimit(nil)
            .navigationTitle("Project Context")
            .inlineTitle()
            .alert("Couldn’t update project context", isPresented: $failed) {
                Button("OK") {}
            } message: {
                if chat.workProblem == .workConflict {
                    Text("This topic changed. Reopen this page.")
                } else if chat.workProblem == .unavailable {
                    Text("Can’t reach your server. Check your connection.")
                } else if let problem = chat.workProblem ?? chat.readProblem {
                    Text(problem.localizedDescription)
                } else {
                    Text("Reopen the latest topic and try again.")
                }
            }
            .toolbar {
                EditorToolbar(title: suggested ? "Confirm" : "Save", canSave: areaIssue == nil && !chat.changingWork, dismiss: dismiss) {
                    submit(clear: false)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 390, idealWidth: 430, minHeight: 385, idealHeight: 465)
        #endif
    }

    private func submit(clear: Bool) {
        guard clear || areaIssue == nil else { return }
        let key = selectedArea
        Task {
            if await chat.perform("topic_context", target: original.id, rev: original.rev, status: clear ? "clear" : "save",
                                  area: clear ? nil : key, responsibility: clear || role.isEmpty ? nil : role) != nil {
                dismiss()
            } else { failed = true }
        }
    }
}
