import SwiftUI

struct Relationships: View {
    let chat: ServerChat
    let topicID: String
    let canEdit: Bool
    @State private var showNew = false
    @State private var selected: ContextLink?
    @State private var forgetting: ContextLink?

    private var items: [ContextLink] {
        (chat.workspace?.links ?? []).filter { $0.topicId == topicID }
    }

    var body: some View {
        WorkList {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(topicID == chat.account.chatId ? "Global relationships" : chat.topicTitle(topicID))
                        .font(.headline).accessibilityAddTraits(.isHeader)
                    if chat.workspace != nil && items.isEmpty && chat.readProblem == nil {
                        Text("No relationships saved here yet.")
                    }
                    if !canEdit {
                        Text("Relationships are read-only here.").font(.callout)
                    }
                }
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                if let error = chat.readProblem {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(items.isEmpty ? "Relationships unavailable" : "Relationships may be out of date",
                              systemImage: "exclamationmark.triangle")
                        Text(error.localizedDescription).font(.callout).foregroundStyle(.secondary)
                    }
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                } else if chat.workspace == nil {
                    Text("Relationships unavailable").foregroundStyle(.secondary)
                }
                if let error = chat.workProblem, error != chat.readProblem {
                    FormIssue(error.localizedDescription)
                }
                if canEdit {
                    Button("Add Relationship…", systemImage: "plus") { showNew = true }
                        .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                        .disabled(chat.readProblem != nil)
                }
            }
            ForEach(["person", "place", "project"], id: \.self) { kind in
                let entries = items.filter { $0.kind == kind }
                if !entries.isEmpty {
                    Section(kind == "person" ? "People" : kind == "place" ? "Places" : "Projects") {
                        ForEach(entries) { link in
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: link.title).fontWeight(.medium)
                                    Text(verbatim: link.reference)
                                        .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                                    if let source = link.source, !source.isEmpty {
                                        Text(sourceName(source) + (link.inactive == true ? " · Inactive" : ""))
                                            .font(.caption).foregroundStyle(.secondary)
                                    } else if link.inactive == true {
                                        Text("Inactive").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                if canEdit {
                                    Menu {
                                        if link.inactive != true {
                                            Button("Edit…", systemImage: "pencil") { selected = link }
                                        }
                                        Button("Forget…", systemImage: "trash", role: .destructive) { forgetting = link }
                                    } label: {
                                        Image(systemName: "ellipsis.circle")
                                            #if os(iOS)
                                            .frame(minWidth: 44, minHeight: 44)
                                            #else
                                            .frame(minWidth: 28, minHeight: 28)
                                            #endif
                                            .contentShape(.rect)
                                    }
                                    .menuIndicator(.hidden).fixedSize()
                                    .accessibilityLabel("Options for \(link.title)")
                                    .accessibilityValue(Text(verbatim: link.reference))
                                    .disabled(chat.locked)
                                }
                            }.padding(.vertical, 5)
                        }
                    }
                }
            }
        }
        .navigationTitle("People, Places & Projects").inlineTitle()
        .sheet(isPresented: $showNew) { RelationshipEditor(chat: chat, topicID: topicID) }
        .sheet(item: $selected) { link in RelationshipEditor(chat: chat, topicID: topicID, link: link) }
        .confirmationDialog("Forget this relationship?", isPresented: $forgetting.isPresent(), titleVisibility: .visible, presenting: forgetting) { link in
            Button("Forget", role: .destructive) {
                Task { await chat.perform("forget_link", target: link.id, rev: link.rev) }
            }
        } message: { link in
            Text("The chat stays.\n\n\(link.title)\n\(link.reference)")
        }
    }
}

private struct RelationshipEditor: View {
    let chat: ServerChat
    let link: ContextLink?
    @Environment(\.dismiss) private var dismiss
    @State private var value: LinkEdit
    @State private var failed = false
    @State private var saving = false

    init(chat: ServerChat, topicID: String, link: ContextLink? = nil) {
        self.chat = chat
        self.link = link
        _value = State(initialValue: LinkEdit(topicId: topicID, kind: link?.kind ?? "place",
             title: link?.title ?? "", reference: link?.reference ?? "", source: link?.source ?? ""))
    }

    private var reference: String { value.reference.trimmed }
    private var name: String { value.title.trimmed }
    private var validName: Bool { (1...100).contains(name.count) }
    private var validReference: Bool { (3...160).contains(reference.count) }
    private var connections: [ConnectorHealth] { chat.workspace?.connections ?? [] }

    private func field(_ label: LocalizedStringKey, text: Binding<String>, hint: Text, valid: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline.weight(.medium)).accessibilityHidden(true)
            TextField(label, text: text, prompt: Text("Required"))
                .labelsHidden()
                .accessibilityHint(hint)
                #if os(iOS)
                .frame(minHeight: 44)
                #endif
            if !text.wrappedValue.isEmpty && !valid {
                hint.font(.footnote).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kind", selection: $value.kind) {
                        Text("Person").tag("person")
                        Text("Place").tag("place")
                        Text("Project").tag("project")
                    }.disabled(link != nil)
                    field("Name", text: $value.title, hint: Text("Use 1–100 characters."), valid: validName)
                    Picker("Match against", selection: $value.source) {
                        Text("My own notes").tag("")
                        if !value.source.isEmpty && !connections.contains(where: { $0.id == value.source }) {
                            Text("\(sourceName(value.source)) (unavailable)").tag(value.source).disabled(true)
                        }
                        ForEach(connections) { source in
                            Text(source.name).tag(source.id)
                        }
                    }.disabled(link != nil)
                    field(value.source == "homeassistant" ? "Entity ID" : "Reference",
                          text: $value.reference, hint: Text("Use 3–160 characters."), valid: validReference)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                } footer: {
                    if value.source == "homeassistant" {
                        Text("Use the exact device ID, like sensor.office_temperature.")
                    } else if value.source.isEmpty {
                        Text("For example, “Sam” and “travel companion”.")
                    } else {
                        Text("Use a booking reference, issue number or sender address.")
                    }
                }
                .disabled(saving)
                if let problem = chat.readProblem {
                    Label(problem.localizedDescription, systemImage: "exclamationmark.circle")
                        .fixedSize(horizontal: false, vertical: true)
                } else if failed {
                    Label(chat.workProblem == .workConflict
                          ? "This may have changed. Check the latest version."
                          : "Couldn’t save. Check the name and reference.",
                          systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                } else if chat.changingWork && !saving {
                    ProgressView("Updating workspace…")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(link == nil ? "Add Relationship" : "Edit Relationship")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        var change = value
                        change.title = name
                        change.reference = reference
                        failed = false
                        saving = true
                        Task {
                            defer { saving = false }
                            if await chat.perform("save_link", target: link?.id, rev: link?.rev, link: change) != nil {
                                dismiss()
                            } else { failed = true }
                        }
                    } label: {
                        if saving {
                            ProgressView().controlSize(.small).accessibilityLabel("Saving relationship")
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(!validName || !validReference || chat.locked || saving)
                }
            }
        }
        .interactiveDismissDisabled(saving)
        #if os(macOS)
        .frame(minWidth: 320, idealWidth: 455, minHeight: 280, idealHeight: 380)
        .presentationSizing(.fitted)
        #endif
    }
}
