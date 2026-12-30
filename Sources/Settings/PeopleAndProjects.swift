import SwiftUI

/// Who and what Pip found in the connected accounts, and how they belong together.
struct PeopleAndProjects: View {
    let chat: ServerChat
    let workspace: ChatWorkspace

    var body: some View {
        if let people = workspace.people, !people.isEmpty {
            ContactDirectory(chat: chat, profiles: people)
        }
        if let edges = workspace.knowledge, !edges.isEmpty {
            RelationshipBrowser(chat: chat, edges: edges)
        }
        matters("Ongoing matters", kind: "issue")
        matters("People by topic", kind: "person")
    }

    @ViewBuilder private func matters(_ title: String, kind: String) -> some View {
        let nodes = workspace.matterNodes ?? []
        let groups = Dictionary(grouping: nodes.filter { $0.kind == kind }, by: \.cluster)
        if !groups.isEmpty {
            DisclosureGroup("\(title) · \(groups.count)") {
                ForEach(groups.sorted { $0.key < $1.key }, id: \.key) { _, group in
                    MatterHistory(chat: chat, first: group[0], group: group, nodes: nodes, reports: workspace.reports ?? [])
                }
            }
        }
    }
}

private struct ContactDirectory: View {
    let chat: ServerChat
    let profiles: [ContactProfile]
    @State private var search = ""
    @State private var selected: String?
    @State private var note = ""
    @State private var revision = 0
    @State private var failed = false

    private var matches: [ContactProfile] {
        profiles.filter { person in
            search.isEmpty || ([person.name, person.organization ?? ""] + person.identities).joined(separator: " ").localizedStandardContains(search)
        }
    }

    var body: some View {
        DisclosureGroup("People · \(profiles.count)") {
            if let person = profiles.first(where: { $0.id == selected }) {
                Button("All people") { selected = nil }
                details(person)
            } else {
                SearchField("Search people and accounts", text: $search)
                ForEach(matches) { person in
                    Button { open(person) } label: {
                        ProjectRow(title: person.name, note: [person.organization, person.identities.first].compactMap { $0 }.joined(separator: " · "),
                                   icon: "person.crop.circle")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private func details(_ person: ContactProfile) -> some View {
        Text(verbatim: person.name).font(.headline)
        if let organization = person.organization { Text(verbatim: organization).foregroundStyle(.secondary) }
        Text(verbatim: person.identities.joined(separator: "\n")).font(.callout).textSelection(.enabled)
        TextField("Private note for Pip", text: $note, axis: .vertical)
        Button("Save note") { Task { await save(person) } }
            .disabled(chat.changingWork || note.count > 320 || note == (person.note ?? ""))
        if failed { Text("Couldn’t save. Copy your note and reopen this contact.") }
        ForEach(person.activity.enumerated(), id: \.offset) { _, fact in
            VStack(alignment: .leading, spacing: 3) {
                Text(fact.kind).font(.caption).foregroundStyle(.secondary)
                Text(verbatim: fact.detail).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
        }
    }

    private func open(_ person: ContactProfile) {
        note = person.note ?? ""
        revision = person.rev
        selected = person.id
        failed = false
    }

    private func save(_ person: ContactProfile) async {
        failed = await chat.perform("contact_note", target: person.id, rev: revision, answer: note.nonEmpty) == nil
        if !failed { selected = nil }
    }
}

private struct RelationshipBrowser: View {
    let chat: ServerChat
    let edges: [KnowledgeEdge]
    @State private var query = ""
    @State private var selected: String?
    @State private var correction = ""
    @State private var failed = false

    private var matches: [KnowledgeEdge] {
        edges.filter { edge in
            query.isEmpty || [edge.label, edge.proof, edge.correction ?? "", chat.topicTitle(edge.topicId)].joined(separator: " ").localizedStandardContains(query)
        }
    }

    var body: some View {
        DisclosureGroup("Relationships · \(edges.count)") {
            if let edge = edges.first(where: { $0.id == selected }) {
                Button("All relationships") { selected = nil }
                details(edge)
                let ends = [edge.src, edge.dst]
                rows(edges.filter { $0.id != edge.id && $0.hidden != true && (ends.contains($0.src) || ends.contains($0.dst)) })
            } else {
                SearchField("Search people, projects and evidence", text: $query)
                rows(matches)
            }
        }
    }

    @ViewBuilder private func details(_ edge: KnowledgeEdge) -> some View {
        Text(verbatim: edge.label).font(.headline)
        Text(verbatim: edge.proof).textSelection(.enabled)
        Text(edge.observed.formatted()).font(.caption).foregroundStyle(.secondary)
        TextField("Describe the correct relationship", text: $correction, axis: .vertical).softField()
        HStack {
            Button("Save correction") { change(edge, "correct", answer: correction) }
                .disabled(correction.isEmpty || correction.count > 240)
            if edge.hidden == true || edge.correction != nil {
                Button("Undo") { change(edge, "undo") }
            } else {
                Button("Hide") { change(edge, "hide") }
            }
        }
        .buttonStyle(.borderless).disabled(chat.locked)
        if failed { Text("The evidence changed. Refresh and try again.").foregroundStyle(.secondary) }
    }

    private func rows(_ edges: [KnowledgeEdge]) -> some View {
        ForEach(edges) { edge in
            Button {
                correction = edge.correction ?? ""
                selected = edge.id
                failed = false
            } label: {
                ProjectRow(title: edge.correction ?? edge.label,
                           note: chat.topicTitle(edge.topicId) + " · " + (edge.hidden == true ? "Hidden" : edge.certainty.capitalized),
                           icon: "point.3.connected.trianglepath.dotted")
            }
            .buttonStyle(.plain)
        }
    }

    private func change(_ edge: KnowledgeEdge, _ status: String, answer: String? = nil) {
        Task {
            failed = await chat.perform("relationship_feedback", target: edge.id, rev: edge.rev, status: status, answer: answer) == nil
            if !failed { selected = nil }
        }
    }
}
