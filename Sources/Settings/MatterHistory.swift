import SwiftUI

/// One matter or person from several sources, with what happened.
struct MatterHistory: View {
    let chat: ServerChat
    let first: MatterNode
    let group, nodes: [MatterNode]
    let reports: [MatterReport]

    var body: some View {
        let ids = Set(group.map(\.id))
        let history = reports.filter { ids.contains($0.issue ?? "") || ids.contains($0.person ?? "") }
        DisclosureGroup {
            if first.kind == "person" { Group { person(history) }.frame(maxWidth: .infinity, alignment: .leading) }
            ForEach(group) { node in
                SourceEditor(chat: chat, node: node, linked: group.count > 1,
                             peers: nodes.filter { $0.topicId == node.topicId && $0.kind == node.kind && $0.cluster != node.cluster })
                    .id("\(node.id)-\(node.rev)")
            }
            ForEach(history) { report in
                VStack(alignment: .leading, spacing: 3) {
                    Text(stamp(report)).font(.caption).foregroundStyle(.secondary)
                    Text(report.summary).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
            }
        } label: {
            ProjectRow(title: group.first { !$0.label.isEmpty }?.label ?? first.ref,
                       note: [chat.topicTitle(first.topicId), history.first?.phase.capitalized].compactMap { $0?.nonEmpty }.joined(separator: " · "),
                       icon: first.kind == "issue" ? "point.3.connected.trianglepath.dotted" : "person", showsDisclosure: false)
        }
    }

    @ViewBuilder private func person(_ history: [MatterReport]) -> some View {
        let projects = Set(history.compactMap { event in nodes.first { $0.id == event.issue }?.title }).sorted()
        let people = Set(group.flatMap { $0.related ?? [] }).sorted()
        if group.contains(where: { $0.priority == true }) { Label("Priority contact", systemImage: "star.fill") }
        if group.contains(where: { $0.linked == true }) { Label("Linked through Contacts", systemImage: "person.crop.circle.badge.checkmark") }
        if !projects.isEmpty { Text("Shared work · " + projects.joined(separator: ", ")) }
        if !people.isEmpty { Text("Also involved · " + people.joined(separator: ", ")) }
        ForEach(Set(group.flatMap { $0.promises ?? [] }).sorted(), id: \.self) { promise in
            Label(promise, systemImage: "circle.dashed")
        }
    }

    private func stamp(_ report: MatterReport) -> String {
        let refs = nodes.filter { $0.id == report.person || $0.id == report.issue }
        let when = [report.at.dayAndTime, report.phase.capitalized]
        let sources = refs.prefix(1).map(\.source) + refs.map(\.title)
        return (when + sources + (report.duplicate ? ["Repeat"] : [])).joined(separator: " · ")
    }
}

private struct SourceEditor: View {
    let chat: ServerChat
    let node: MatterNode
    let linked: Bool
    let peers: [MatterNode]
    @State private var label: String
    @State private var pending: MatterNode?

    init(chat: ServerChat, node: MatterNode, linked: Bool, peers: [MatterNode]) {
        self.chat = chat
        self.node = node
        self.linked = linked
        self.peers = peers
        _label = State(initialValue: node.label)
    }

    var body: some View {
        VStack(alignment: .leading) {
            Text(node.origin).font(.caption)
            HStack {
                TextField("Name or role", text: $label).softField()
                Button("Save") { change("label", title: label) }.disabled(label == node.label || label.count > 100)
            }
            HStack {
                if !peers.isEmpty {
                    Menu("Link with…") {
                        ForEach(peers) { peer in
                            Button(peer.label.isEmpty ? peer.origin : peer.label + " · " + peer.origin) { pending = peer }
                        }
                    }
                }
                if linked || !node.independent {
                    Button(linked ? "Separate" : "Keep separate") { change("separate") }
                }
            }
        }
        .disabled(chat.changingWork)
        .confirmationDialog("Link \(node.origin) with \(pending?.origin ?? "")?", isPresented: $pending.isPresent(), titleVisibility: .visible, presenting: pending) { peer in
            Button("Link sources") { change("link", answer: peer.id) }
        } message: { _ in
            Text("You can undo this.")
        }
    }

    private func change(_ status: String, title: String? = nil, answer: String? = nil) {
        Task { await chat.perform("matter_node", target: node.id, rev: node.rev, title: title, status: status, answer: answer) }
    }
}
