import SwiftUI

/// Keep the version the owner actually saw, even if another device updates
/// the list while the sheet is open.
struct MemoryDraft: Identifiable {
    let version: Int
    let text: String
    var topicID: String?
    var note: MemoryNote?
    var initialCategory: String?
    let id = UUID().uuidString.lowercased()
}

private let manualTopics = [
    ("identity", "Assistant role · IDENTITY.md"),
    ("communication", "Voice and style · SOUL.md"), ("about", "About me · USER.md"),
    ("core", "Core memory · MEMORY.md"), ("conventions", "How we work · AGENTS.md"),
    ("decisions", "How I decide"),
    ("research", "Research standards"), ("delivery", "When to interrupt me"),
    ("routines", "Recurring workflows"), ("avoidance", "Things to avoid"),
    ("example_prefer", "Writing I like"), ("example_avoid", "Writing to avoid")
]

private func categoryTitle(_ key: String) -> String {
    manualTopics.first { $0.0 == key }?.1 ?? key.capitalized
}

private let categories = ["general", "travel", "lodging", "home", "work", "agenda", "project"] + manualTopics.map { $0.0 }

private enum KnowledgeFilter: String, CaseIterable {
    case all = "All", manual = "Operating manual", review = "Needs review", saved = "Confirmed", skills = "Skills"
}

enum MemoryPage: Hashable {
    case preferences
    case context
    case relationships(String)

    @ViewBuilder func destination(chat: ServerChat, canEdit: Bool) -> some View {
        switch self {
        case .preferences:
            Memory()
        case .context:
            PersonalContextView(chat: chat)
        case .relationships(let id):
            let editable = id == chat.account.chatId || chat.workspace?.topics.first(where: { $0.id == id })?.archived == false
            Relationships(chat: chat, topicID: id, canEdit: canEdit && editable)
        }
    }
}

extension ServerChat {
    struct ReceiptNote: Identifiable {
        let note: MemoryNote
        let topicID: String?
        let version: Int
        var id: String { (topicID ?? "global") + "/" + note.id }
    }

    /// Select only the exact notes linked by the server. The reply can save
    /// both global and local notes, regardless of the current selection.
    func receiptNotes(for reply: ServerMessage) -> [ReceiptNote] {
        guard reply.memoryReceipt != nil else { return [] }
        func matches(in topic: String?) -> [ReceiptNote] {
            guard let book = memory(for: topic), book.book == (topic ?? account.chatId) else { return [] }
            return book.notes.filter { $0.savedBy == reply.id }.map {
                ReceiptNote(note: $0, topicID: topic, version: book.version)
            }
        }
        var notes = matches(in: nil)
        if let topic = reply.topicId { notes += matches(in: topic) }
        return notes
    }
}

struct MemoryReceiptButton: View {
    let text: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "brain").accessibilityHidden(true)
                Text(verbatim: text)
                Image(systemName: "chevron.forward").imageScale(.small).accessibilityHidden(true)
            }
            .font(.caption).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12).timelineActionLabel()
        }
        .buttonStyle(.plain)
        .help("View memories from this reply")
        .accessibilityHint("Shows notes saved or suggested by this reply")
    }
}

struct MemoryReceiptSheet: View {
    let chat: ServerChat
    let reply: ServerMessage
    @State private var loaded = false
    @State private var failed = false
    @State private var retry = 0
    @State private var draft: MemoryDraft?

    private var topic: WorkTopic? {
        chat.workspace?.topics.first { $0.id == reply.topicId }
    }

    var body: some View {
        let notes = chat.receiptNotes(for: reply)
        let total = (reply.memoriesSaved ?? 0) + (reply.memoriesSuggested ?? 0)
        let version = topic?.memoryVersion ?? 0
        let outdated = reply.topicId != nil && (chat.memory(for: reply.topicId)?.version ?? 0) < version
        ProjectSheet(title: "Memories", width: 460, preferredHeight: 180) { _ in
            VStack(alignment: .leading, spacing: 14) {
                #if os(macOS)
                Text("Memories from this reply").font(.headline).accessibilityAddTraits(.isHeader)
                #endif
                if failed {
                    Label("Couldn’t load these memories.", systemImage: "exclamationmark.circle")
                    Button("Try Again") { retry += 1 }
                } else if !loaded || outdated {
                    ProgressView("Loading memories…").controlSize(.small)
                } else {
                    ForEach(notes) { item in
                        if item.id != notes.first?.id { Divider() }
                        entry(item)
                    }
                    if notes.count < total {
                        Label(notes.isEmpty ? "The original notes are no longer available." :
                              "Some original notes are no longer available.", systemImage: "info.circle")
                            .font(.callout).foregroundStyle(.secondary)
                        Text("Edited and forgotten text isn’t kept in this reply.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } actions: {}
        .task(id: [version, retry]) {
            failed = false
            loaded = false
            do {
                try await chat.loadMemory(for: reply.topicId)
                guard !Task.isCancelled else { return }
                if (chat.memory(for: reply.topicId)?.version ?? 0) < version { throw ChatError.response }
                loaded = true
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
        .sheet(item: $draft) { MemoryEditor(chat: chat, draft: $0) }
    }

    private func entry(_ item: ServerChat.ReceiptNote) -> some View {
        let note = item.note
        let review = note.disputed == true || note.origin == "suggestion"
        let scope = item.topicID.map { chat.topicTitle($0) } ?? "Global"
        let destination = note.category.map(categoryTitle) ?? "Memory"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: destination).font(.subheadline.weight(.semibold))
                    Label(scope, systemImage: item.topicID == nil ? "globe" : "bubble.left.and.bubble.right")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if item.topicID == nil || topic?.archived == false {
                    Button {
                        draft = MemoryDraft(version: item.version, text: note.body, topicID: item.topicID, note: note)
                    } label: {
                        Text(review ? "Review…" : "Edit…").timelineActionLabel()
                    }
                    .buttonStyle(.borderless)
                    .disabled(chat.savingMemory || chat.readProblem != nil)
                }
            }
            Text(verbatim: note.body).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if review {
                Label("Needs review before use", systemImage: "hand.raised")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

extension MemoryNote {
    /// Pip doesn't rely on it until the owner has confirmed it.
    var needsReview: Bool { disputed == true || origin == "inferred" || origin == "suggestion" }
}

struct ServerMemory: View {
    @State private var filter = KnowledgeFilter.all
    @State private var search = ""

    private func includes(_ note: MemoryNote) -> Bool {
        if filter != .manual && note.profilePage != nil { return false }
        if filter == .manual && !manualTopics.contains(where: { $0.0 == note.category }) { return false }
        if filter == .skills || (filter == .review && !note.needsReview) || (filter == .saved && note.needsReview) { return false }
        return search.isEmpty || note.body.localizedStandardContains(search)
            || provenance(note).localizedStandardContains(search)
    }

    private var skills: [PersonalSkill] {
        (chat.workspace?.personalSkills ?? []).filter {
            $0.topicId == (selected ?? chat.account.chatId) &&
            (search.isEmpty || $0.title.localizedStandardContains(search) || $0.body.localizedStandardContains(search))
        }
    }

    let chat: ServerChat
    let canEdit: Bool
    // The list presents the editor. A row that the keyboard pushes away would take it along.
    @Binding var draft: MemoryDraft?
    @State private var selected: String?
    @State private var failed: String?
    @State private var retry = 0

    private var topics: [WorkTopic] { chat.workspace?.topics.filter { $0.memoryVersion != nil } ?? [] }
    private var topic: WorkTopic? { topics.first { $0.id == selected } }
    private var loadKey: String { "\(selected ?? "")-\(topic?.memoryVersion ?? 0)-\(retry)" }

    private func provenance(_ note: MemoryNote) -> String {
        var fields = [String]()
        switch note.origin {
        case "inferred": fields.append("Inferred from your conversations")
        case "suggestion": fields.append("Suggested · needs confirmation")
        case "assistant": fields.append("Saved in chat")
        default: fields.append("Saved by you")
        }
        if let id = note.sourceTopic, id != selected { fields.append(chat.topicTitle(id)) }
        if let area = note.area, !area.isEmpty { fields.append(areaTitle(area)) }
        if let category = note.category, category != "general" { fields.append(categoryTitle(category)) }
        if filter == .manual, let rev = note.revision { fields.append("r\(rev)") }
        if let count = note.evidence, count > 1, note.origin == "suggestion" || note.origin == "inferred" {
            fields.append("\(count) sources")
        }
        if let expiry = note.expires, let day = expiry.split(separator: "T").first { fields.append("Expires \(day)") }
        return fields.joined(separator: " · ")
    }

    private func scopeTitle(_ topic: WorkTopic) -> String {
        topic.title + (topic.archived ? " (Archived)" : "")
    }

    private var scopePicker: some View {
        Picker("Memory", selection: $selected) {
            Text("Global").tag(String?.none)
            ForEach(topics) { topic in
                Text(verbatim: scopeTitle(topic)).tag(Optional(topic.id))
            }
        }
    }

    private var filterPicker: some View {
        Picker("Show", selection: $filter) {
            ForEach(KnowledgeFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
    }

    @ViewBuilder private func link(_ page: MemoryPage, _ title: String, _ icon: String) -> some View {
        #if os(macOS)
        NavigationLink(value: page) {
            HStack(spacing: 8) {
                Label(title, systemImage: icon)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        #else
        NavigationLink {
            page.destination(chat: chat, canEdit: canEdit)
        } label: {
            Label(title, systemImage: icon).fixedSize(horizontal: false, vertical: true)
        }
        #endif
    }

    @ViewBuilder private var links: some View {
        if canEdit {
            link(.context, "Personal Context", "person.text.rectangle")
        }
        if chat.workspace != nil {
            link(.relationships(selected ?? chat.account.chatId), "People, Places & Projects", "point.3.connected.trianglepath.dotted")
        }
    }

    #if os(iOS)
    private func selectionMenu<Content: View>(_ name: String, value: String, @ViewBuilder picker: () -> Content) -> some View {
        Menu {
            picker().labelsHidden().pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                ProjectField(name, value)
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.medium))
            }
            .lineLimit(nil).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: ProjectRow.minimumHeight, alignment: .leading)
            .contentShape(.rect)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .accessibilityLabel(name)
        .accessibilityValue(Text(verbatim: value))
    }
    #endif

    var body: some View {
        Section {
            #if os(macOS)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SearchField("Search memories and skills", text: $search)
                    if canEdit, topic?.archived != true, let memory = chat.memory(for: selected),
                       memory.version >= (topic?.memoryVersion ?? 0), failed == nil {
                        Menu {
                            Button("Add Memory…") { add(to: memory) }
                            Button("Reply Preferences…") { add("communication", to: memory) }
                            Divider()
                            preferenceChoices(memory)
                        } label: {
                            Label("Add memory or preference", systemImage: "plus").labelStyle(.iconOnly)
                        }
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Add memory or preference")
                        .disabled(chat.readProblem != nil || chat.savingMemory)
                    }
                }
                HStack(spacing: 8) {
                    if !topics.isEmpty {
                        scopePicker.help(topic.map(scopeTitle) ?? "Global memory")
                    }
                    filterPicker.help(filter.rawValue)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .lineLimit(1)
            }
            #else
            TextField("Search memories and skills", text: $search)
            if !topics.isEmpty {
                selectionMenu("Memory", value: topic.map(scopeTitle) ?? "Global") { scopePicker }
            }
            selectionMenu("Show", value: filter.rawValue) { filterPicker }
            if filter != .manual {
                Button("Operating Manual", systemImage: "book.pages") { filter = .manual; search = "" }
            }
            links
            #endif
            if filter == .manual {
                Text("Suggestions count only after you confirm them.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.vertical, 8)
            }
        }
        .lineLimit(nil)
        .multilineTextAlignment(.leading)
        Section {
            if let error = chat.readProblem {
                ReadProblem(title: chat.memory(for: selected) == nil ? "Memory unavailable" : "Memory may be out of date", problem: error).padding(.vertical, 8)
            }
            if let selected, failed == selected {
                Button("Retry loading topic memory", systemImage: "arrow.clockwise") { retry += 1 }
                    .fixedSize(horizontal: false, vertical: true)
            } else if let memory = chat.memory(for: selected), memory.version >= (topic?.memoryVersion ?? 0) {
                #if os(iOS)
                if canEdit && topic?.archived != true {
                    Group {
                        if filter == .manual {
                            Menu("Add preference or example", systemImage: "plus") { preferenceChoices(memory) }
                        } else {
                            Button("Reply Preferences…", systemImage: "text.bubble") { add("communication", to: memory) }
                            Button("Add Memory…", systemImage: "plus") { add(to: memory) }
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .disabled(chat.readProblem != nil || chat.savingMemory)
                }
                #endif
                let notes = memory.notes.reversed().filter(includes)
                if notes.isEmpty && filter != .skills {
                    Text(emptyNotes)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 10)
                }
                ForEach(notes) { note in
                    noteRow(note, version: memory.version)
                }
                if selected == nil {
                    Text("Start a message with /private to leave memory out.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 10)
                }
            } else if selected != nil {
                ProgressView("Loading topic memory…")
            } else if chat.readProblem == nil {
                ProgressView("Loading memory…")
            }
        }
        .lineLimit(nil)
        .task(id: loadKey) {
            guard let selected else { return }
            guard topic != nil else { self.selected = nil; return }
            failed = nil
            do { try await chat.loadMemory(for: selected) }
            catch { if !Task.isCancelled { failed = selected } }
        }
        if filter != .saved {
            let visible = skills.filter { filter != .review || $0.state == "proposed" }
            if !visible.isEmpty || (filter == .skills && chat.workspace != nil) {
                Section("Reusable skills") {
                    if visible.isEmpty {
                        Text(search.isEmpty ? "No skills saved in this conversation." : "No matching skills in this conversation.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(visible) { skill in PersonalSkillRow(chat: chat, guide: skill).disabled(!canEdit) }
                }
            }
        }
        #if os(macOS)
        Section { links }
        #endif
    }

    private func preferenceChoices(_ memory: ChatMemory) -> some View {
        ForEach(manualTopics.filter { selected == nil || $0.0 != "identity" }, id: \.0) { item in
            Button(item.1) { add(item.0, to: memory) }
        }
    }

    private func add(_ category: String? = nil, to memory: ChatMemory) {
        draft = MemoryDraft(version: memory.version, text: "", topicID: selected, initialCategory: category)
    }

    private var emptyNotes: String {
        if !search.isEmpty { return "No matching memories." }
        switch filter {
        case .manual: return "No preferences or examples saved yet."
        case .review: return "No memories need review."
        case .saved: return "No confirmed memories."
        case .all, .skills:
            if selected != nil { return "No notes saved for this topic." }
            return "No global memories saved yet."
        }
    }

    private func noteRow(_ note: MemoryNote, version: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if note.disputed == true {
                Label("Not used until you confirm", systemImage: "pause.circle")
                    .font(.subheadline.weight(.medium))
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: note.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if canEdit {
                    Button {
                        draft = MemoryDraft(version: version, text: note.body, topicID: selected, note: note)
                    } label: {
                        Label("Edit or forget", systemImage: "pencil")
                            .labelStyle(.iconOnly)
                            #if os(iOS)
                            .frame(minWidth: 44, minHeight: 44)
                            #endif
                            .contentShape(.rect)
                    }
                    .help("Edit or forget")
                    .buttonStyle(.borderless)
                    .disabled(chat.readProblem != nil || chat.savingMemory)
                }
            }
            Text(verbatim: provenance(note)).font(.footnote).foregroundStyle(.secondary)
            if let examples = note.examples, !examples.isEmpty {
                DisclosureGroup {
                    ForEach(examples.enumerated(), id: \.offset) { _, example in
                        Text(verbatim: example).font(.callout).textSelection(.enabled).padding(.vertical, 3)
                    }
                } label: {
                    Text("Supporting messages").font(.subheadline)
                        .frame(minHeight: ProjectRow.minimumHeight)
                }
            }
        }
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 8)
    }
}

struct MemoryEditor: View {
    let chat: ServerChat
    let draft: MemoryDraft
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var area: String
    @State private var category: String
    @State private var problem: (message: String, forgetting: Bool)?
    @State private var confirming = false
    @FocusState private var focused: Bool

    init(chat: ServerChat, draft: MemoryDraft) {
        self.chat = chat
        self.draft = draft
        _text = State(initialValue: draft.text)
        _area = State(initialValue: draft.note?.area ?? "")
        _category = State(initialValue: draft.note?.category ?? draft.initialCategory ?? "general")
    }

    private var trimmed: String { text.trimmed }
    private var stale: Bool { chat.memory(for: draft.topicID)?.version != draft.version }
    private var guess: Bool { ["suggestion", "inferred"].contains(draft.note?.origin ?? "") }
    private var canConfirm: Bool { draft.note?.disputed == true || draft.note?.origin == "inferred" }

    private func warning(_ message: String) -> some View {
        Label {
            Text(verbatim: message).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
        }
        .font(.subheadline)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    let example = category.hasPrefix("example_")
                    TextField(example ? "Writing example" : "Memory", text: $text,
                              prompt: example ? Text("A short example without personal details") : Text("A fact or preference"),
                              axis: .vertical)
                        .labelsHidden()
                        .lineLimit(3...9)
                        .focused($focused)
                    if trimmed.utf8.count > 1024 {
                        warning(ChatError.invalidMemory.rawValue)
                    }
                    if !chat.savingMemory {
                        if stale {
                            warning(ChatError.memoryChanged.rawValue)
                        } else if let problem, !problem.forgetting {
                            warning(problem.message)
                        }
                    }
                    if let shorter = draft.note?.concise {
                        Text(verbatim: shorter).foregroundStyle(.secondary)
                        Button("Use shorter wording") { text = shorter }
                        Button("Restore original") { text = draft.text }
                    }
                    Picker("Category", selection: $category) {
                        ForEach(categories.filter { draft.topicID == nil || $0 != "identity" }, id: \.self) { Text(categoryTitle($0)).tag($0) }
                    }
                    if draft.topicID == nil && category != "identity" {
                        Picker("Area", selection: $area) {
                            Text("All areas").tag("")
                            ForEach(chat.areaKeys, id: \.self) { Text(areaTitle($0)).tag($0) }
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let id = draft.topicID {
                            Text("This note belongs to \(chat.topicTitle(id)).")
                        } else {
                            if draft.note?.lesson == "episode" {
                                Text("Past experience, only in Main Chat after you confirm it")
                            } else {
                                Text(area.isEmpty ? "Global notes can be looked up in any topic." : "Only for projects in this area, or when you ask in Main Chat.")
                            }
                            if let note = draft.note, (category == "identity" ? "" : area) != (note.area ?? "") {
                                Text("Changing the area makes Pip stop using all earlier messages, documents and meeting notes, in all topics. You still see them. Tasks, reminders, promises, project details, workflows, watches and ordered research stay. Open questions and browser sessions end. Unconfirmed suggestions go too.")
                            }
                        }
                        if ["identity", "communication", "conventions", "about", "core"].contains(category) {
                            Text("Used in replies after you confirm it. Never in web research.")
                        }
                        if canConfirm { Text("Confirm to let Pip use this memory.") }
                        if draft.note != nil { Text("Earlier messages may still contain the old wording. To hide them from Pip, \(guess ? "choose Forget the Source Too" : "forget the memory").") }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(chat.savingMemory)
                if let examples = draft.note?.examples, !examples.isEmpty {
                    Section("Based on your messages") {
                        ForEach(examples.enumerated(), id: \.offset) { _, example in
                            Text(verbatim: example)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
                if draft.note != nil {
                    Section {
                        if guess {
                            Button("Decline Suggestion") { save(.decline) }.disabled(stale || chat.savingMemory)
                        }
                        Button(guess ? "Forget the Source Too…" : "Forget Memory…", role: .destructive) { confirming = true }
                            .disabled(stale || chat.savingMemory)
                            .confirmationDialog(guess ? "Forget this suggestion and its source?" : "Forget this memory?", isPresented: $confirming, titleVisibility: .visible) {
                                Button("Forget", role: .destructive) { save(guess ? .forgetSource : .forget) }
                                    .disabled(stale || chat.savingMemory)
                            } message: {
                                Text("Pip also removes memories based on this and stops using earlier messages, documents and meeting notes\(draft.topicID == nil ? ", in all topics" : " in this topic, or in all topics if a global memory came from it"). You still see them. Tasks, reminders, promises, project details, workflows, watches and ordered research stay. Open questions and browser sessions end. Unconfirmed suggestions go too. \(guess ? "To reject only the suggestion, decline it." : "To change only the wording, edit the text.")")
                            }
                        if let problem, problem.forgetting, !chat.savingMemory, !stale {
                            warning(problem.message)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(draft.note == nil ? "Add Memory" : "Edit Memory")
            .inlineTitle()
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(chat.savingMemory)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if chat.savingMemory {
                        ProgressView().controlSize(.small).accessibilityLabel("Updating memory")
                    } else {
                        Button(canConfirm && trimmed == draft.note?.body ? "Confirm" : "Save") { save(draft.note == nil ? .add : .edit) }
                            .disabled(stale || trimmed.isEmpty || trimmed.utf8.count > 1024 || (!canConfirm && area == (draft.note?.area ?? "") && trimmed == draft.note?.body && category == (draft.note?.category ?? "general")))
                    }
                }
            }
        }
        .interactiveDismissDisabled(chat.savingMemory)
        .onAppear { focused = true }
        #if os(macOS)
            .frame(minWidth: 340, idealWidth: 460, maxWidth: 640,
                   minHeight: 280, idealHeight: draft.note == nil ? 330 : 450, maxHeight: 700)
        #endif
    }

    private func save(_ action: MemoryChange.Action) {
        let change = MemoryChange(area: !action.removes && draft.topicID == nil ? (category == "identity" ? "" : area) : nil, topicId: draft.topicID, category: action.removes ? nil : category, chatId: chat.account.chatId, version: draft.version, action: action,
                                  id: draft.note?.id ?? draft.id, body: action.removes ? nil : trimmed)
        Task {
            do {
                try await chat.changeMemory(change)
                dismiss()
            } catch {
                problem = (error.localizedDescription, action.removes)
            }
        }
    }
}
