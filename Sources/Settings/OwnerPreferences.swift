import SwiftUI

struct OwnerPreferences: View {
    let chat: ServerChat
    let kind: OwnerProfile.Kind
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MemoryDraft?
    @State private var version: Int?
    /// The note the form edits, and what it says.
    @State private var original: MemoryNote?
    @State private var saved: OwnerProfile
    @State private var profile: OwnerProfile
    @State private var error: String?
    @State private var saving = false
    @State private var confirming = false
    @State private var addingID = UUID().uuidString.lowercased()

    init(chat: ServerChat, kind: OwnerProfile.Kind) {
        self.chat = chat
        self.kind = kind
        let empty = OwnerProfile(kind: kind)
        _saved = State(initialValue: empty)
        _profile = State(initialValue: empty)
    }

    private var entries: [MemoryNote] { chat.memory?.notes.filter { $0.profilePage == kind.rawValue } ?? [] }
    private var dirty: Bool { profile.text != (original?.body ?? "") }
    private var tooLong: Bool { profile.text.utf8.count > 1024 }
    /// Clearing the owner's own words forgets them. Plain choices keep the conversation.
    private var forgetsChat: Bool { saved.written.contains { profile.value($0).isEmpty } }

    var body: some View {
        Form {
            if kind == .account { account } else { replies }
            if let error { Text(error).foregroundStyle(.red) }
            if tooLong { Text("Shorten this profile to 1,024 bytes.").foregroundStyle(.red) }
            otherEntries
        }
        .formStyle(.grouped)
        .navigationTitle(kind == .account ? "Account" : "Reply Style & Voice").inlineTitle()
        .toolbar {
            #if os(macOS)
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            #endif
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { if forgetsChat { confirming = true } else { Task { await save() } } }
                    .disabled(!dirty || version == nil || tooLong)
                    .confirmationDialog("Remove what you cleared?", isPresented: $confirming, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) { Task { await save() } }
                    } message: {
                        Text("Pip also stops using all earlier messages, documents and meeting notes, in all topics. You still see them. Tasks, reminders, promises, project details, workflows, watches and ordered research stay. Open questions and browser sessions end. Unconfirmed suggestions go too.")
                    }
            }
        }
        .disabled(saving || chat.readProblem != nil)
        .interactiveDismissDisabled(saving)
        .sheet(item: $draft) { MemoryEditor(chat: chat, draft: $0) }
        .onChange(of: chat.memory?.version, initial: true) { load() }
    }

    private var account: some View {
        Section {
            fields(profile.fields)
        } header: { Text("About you") } footer: { wordingHint }
    }

    @ViewBuilder private var replies: some View {
        Section {
            fields(profile.fields.filter { !$0.advanced && !$0.multiline })
            DisclosureGroup("Advanced reply settings") { fields(profile.fields.filter(\.advanced)) }
            fields(profile.fields.filter(\.multiline))
        } header: { Text("Written replies") } footer: { wordingHint }
        Section {
            NavigationLink {
                VoicePreferences(api: chat.api, traits: [
                    "tone": profile.values["Base style and tone: "] ?? "",
                    "warmth": profile.values["Warmth: "] ?? "",
                    "enthusiasm": profile.values["Enthusiasm: "] ?? "",
                    "lead": profile.values["Start replies with: "] ?? ""
                ])
            } label: { Label("Voice mode", systemImage: "waveform") }
            .disabled(dirty)
        } footer: {
            if dirty { Text("Save your reply preferences before editing voice mode.") }
        }
    }

    /// Notes the form can't show as fields.
    @ViewBuilder private var otherEntries: some View {
        let other = entries.filter { $0.id != original?.id }
        if !other.isEmpty {
            Section(kind == .account ? "Personal context" : "Saved instructions") {
                ForEach(other) { note in
                    Button {
                        if let book = chat.memory { draft = MemoryDraft(version: book.version, text: note.body, note: note) }
                    } label: {
                        Text(verbatim: note.body).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(dirty)
                }
            }
        }
    }

    // There from the start. A hint that appears while typing ends up behind the keyboard.
    @ViewBuilder private var wordingHint: some View {
        if !saved.written.isEmpty {
            Text("If you change your own words, earlier messages may still contain the old ones. To hide them from Pip, clear the text instead.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func fields(_ items: [OwnerProfile.Field]) -> some View {
        ForEach(items) { field in
            let value = Binding { profile.values[field.id] ?? "" } set: { profile.values[field.id] = $0 }
            if field.options.isEmpty {
                VStack(alignment: .leading) {
                    Text(field.label).font(.subheadline)
                    TextField(field.label, text: value, axis: field.multiline ? .vertical : .horizontal)
                        .labelsHidden().lineLimit(field.multiline ? 3...8 : 1...1)
                }
            } else {
                Picker(field.label, selection: value) {
                    Text("Default").tag("")
                    ForEach(field.options, id: \.self) { Text($0).tag($0) }
                }
            }
        }
    }

    private func load() {
        guard !dirty, let book = chat.memory else { return }
        let matches = entries.filter { $0.category != "identity" }.compactMap { note in
            OwnerProfile(kind: kind, text: note.body).map { (note, $0) }
        }
        let match = matches.count == 1 ? matches.first : nil
        original = match?.0
        saved = match?.1 ?? OwnerProfile(kind: kind)
        profile = saved
        version = matches.count > 1 ? nil : book.version
        if matches.count > 1 { error = "Review duplicate entries below before editing." }
    }

    private func save() async {
        guard let version, !saving, dirty else { return }
        saving = true
        defer { saving = false }
        let text = profile.text.nonEmpty
        let change = MemoryChange(category: kind == .account ? "about" : "communication", chatId: chat.account.chatId, version: version,
                                  action: text == nil ? .forget : original == nil ? .add : .edit, id: original?.id ?? addingID, body: text)
        do {
            try await chat.changeMemory(change)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
