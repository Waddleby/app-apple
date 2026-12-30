import SwiftUI

struct AccountDraft: Identifiable {
    let id = UUID()
    let link: LinkedFacts.Account
    let title: String
    let areas: [String]
    let creating: Bool
}

/// An area from the list, or the name of a new one.
private struct AreaChoice: Equatable {
    // A colon cannot occur in a server area key.
    static let automatic = ":auto", create = ":new"
    var key: String
    var name = ""

    func area(known: [String]) -> String { key == Self.create ? areaKey(name, known: known) : key }
    func issue(known: [String]) -> String? { key == Self.create ? areaNameIssue(area(known: known)) : nil }
}

private struct AreaPicker: View {
    let title: LocalizedStringKey
    let areas: [String]
    var automatic: String?
    @Binding var choice: AreaChoice
    @FocusState private var naming: Bool

    var body: some View {
        Picker(title, selection: $choice.key) {
            if let automatic { Text("Let \(automatic) decide").tag(AreaChoice.automatic) }
            ForEach(areas, id: \.self) { Text(areaTitle($0)).tag($0) }
            Text("No area").tag("")
            Divider()
            Text("New Area…").tag(AreaChoice.create)
        }
        if choice.key == AreaChoice.create {
            TextField("Area name", text: $choice.name, prompt: Text("Volunteering"))
                .focused($naming)
                .onAppear { naming = true }
            if !choice.name.isEmpty, let issue = choice.issue(known: areas) { FormIssue(issue) }
        }
    }
}

/// Names a new area for an account and files the repositories of a GitHub account.
struct AccountAreaEditor: View {
    private struct Row: Identifiable {
        let id = UUID()
        var name = ""
        var choice = AreaChoice(key: "work")
    }

    let chat: ServerChat
    let draft: AccountDraft
    let saved: () -> Void
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choice: AreaChoice
    @State private var rows: [Row]
    @State private var failed = false
    @FocusState private var focused: UUID?

    init(chat: ServerChat, draft: AccountDraft, saved: @escaping () -> Void) {
        self.chat = chat
        self.draft = draft
        self.saved = saved
        let current = draft.link.origin == "owner" ? draft.link.area : AreaChoice.automatic
        _choice = State(initialValue: AreaChoice(key: draft.creating ? AreaChoice.create : current))
        _rows = State(initialValue: (draft.link.repositories ?? []).map { Row(name: $0.name, choice: AreaChoice(key: $0.area)) })
    }

    // An empty line is no repository.
    private var filled: [Row] { rows.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty } }

    private func issue(_ row: Row) -> String? {
        guard filled.contains(where: { $0.id == row.id }), focused != row.id else { return nil }
        guard let name = RepositoryArea.name(from: row.name) else { return "Write it as owner/repository, or owner/* for all of them." }
        return filled.contains { $0.id != row.id && RepositoryArea.name(from: $0.name) == name } ? "This repository is listed twice." : nil
    }

    private var areasNamed: Bool {
        ([choice] + filled.map(\.choice)).allSatisfy { $0.issue(known: draft.areas) == nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                if failed && !chat.changingWork {
                    FormIssue(chat.workProblem == .workConflict
                              ? "Settings changed. Reopen this form."
                              : chat.workProblem == .unavailable
                              ? "Can’t reach your server. Check your connection."
                              : "Couldn’t save. A new area may need a server update.")
                }
                Section {
                    AreaPicker(title: "Area", areas: draft.areas, automatic: model.name, choice: $choice)
                } header: {
                    Text(verbatim: draft.title)
                } footer: {
                    if choice.key == AreaChoice.create {
                        Text("Choose when its updates reach you in Your Day.")
                    } else if choice.key.isEmpty {
                        Text("\(model.name) won’t guess an area. Your corrections and linked topics still count.")
                    }
                }
                if draft.link.repositories != nil { repositories }
            }
            .formStyle(.grouped)
            .disabled(chat.changingWork)
            .navigationTitle("Used For")
            .inlineTitle()
            .toolbar {
                EditorToolbar(saving: chat.changingWork, canSave: areasNamed, dismiss: dismiss, save: save)
            }
        }
        .interactiveDismissDisabled(chat.changingWork)
        #if os(macOS)
        .frame(minWidth: 390, idealWidth: 460, minHeight: 260, idealHeight: draft.link.repositories == nil ? 280 : 480)
        #endif
    }

    @ViewBuilder private var repositories: some View {
        Section {
            Button("Add Repository", systemImage: "plus") {
                let row = Row()
                rows.insert(row, at: 0)
                focused = row.id
            }
            .disabled(rows.count >= RepositoryArea.limit)
        } header: {
            Text("Repositories")
        } footer: {
            Text("Only the exceptions. Use owner/* for all repositories of an owner.")
        }
        ForEach($rows) { $row in
            Section {
                TextField("Repository", text: $row.name, prompt: Text(verbatim: "owner/repository"))
                    .focused($focused, equals: row.id)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                if let issue = issue(row) { FormIssue(issue) }
                AreaPicker(title: "Area", areas: draft.areas, choice: $row.choice)
                Button("Remove", role: .destructive) { rows.removeAll { $0.id == row.id } }
                    .accessibilityLabel("Remove \(row.name.isEmpty ? "repository" : row.name)")
            }
        }
    }

    private func save() {
        // Leaving the field shows what is wrong with its repository.
        focused = nil
        let names = filled.compactMap { RepositoryArea.name(from: $0.name) }
        guard areasNamed, names.count == filled.count, Set(names).count == names.count,
              let rev = chat.workspace?.attention?.rev else { return }
        let list = draft.link.repositories == nil ? nil : filled.compactMap { row in
            RepositoryArea.name(from: row.name).map { RepositoryArea(name: $0, area: row.choice.area(known: draft.areas)) }
        }
        let area = choice.area(known: draft.areas)
        let edit = choice.key == AreaChoice.automatic
            ? AttentionEdit(mode: "auto_account", account: draft.link.id, repositories: list)
            : AttentionEdit(mode: "account", account: draft.link.id, area: area, repositories: list)
        failed = false
        Task {
            if await chat.perform("set_attention", rev: rev, attention: edit) != nil {
                saved()
                dismiss()
            } else { failed = true }
        }
    }
}

private extension RepositoryArea {
    /// Accepts a pasted GitHub address too.
    static func name(from typed: String) -> String? {
        let name = typed.trimmingCharacters(in: .whitespaces).lowercased()
            .replacing(/^(?:https?:\/\/)?(?:www\.)?github\.com\//, with: "")
            .replacing(/(?:\.git)?\/*$/, with: "")
        return name.wholeMatch(of: /[a-z0-9_\-]{1,39}\/(?:\*|[a-z0-9_.\-]{1,100})/) == nil ? nil : name
    }
}

/// Turns a typed name into the key of an area. The server and the web app know open source by one key.
private func areaKey(_ name: String, known: [String]) -> String {
    let words = name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return known.first { $0.replacing("_", with: " ") == words } ?? (words == "open source" ? "open_source" : words)
}
