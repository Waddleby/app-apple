import SwiftUI

struct ConversationMemoryPanel: View {
    enum ListKind: String, Identifiable {
        case memories = "Memories", history = "Learning history"
        var id: String { rawValue }
    }
    let chat: ServerChat
    let topic: WorkTopic?
    let readOnly: Bool
    var expanded: ListKind? = nil
    @State private var showing: ListKind?
    @State private var draft: MemoryDraft?
    @State private var retry = 0
    @State private var failed = false

    private func heading(_ kind: ListKind, count: Int) -> some View {
        HStack {
            Text(kind.rawValue).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            if count > 2 {
                Button("Show more") { showing = kind }
                    .buttonStyle(.borderless).accessibilityLabel("Show more " + kind.rawValue.lowercased())
            }
        }
    }

    @ViewBuilder private func heading(_ event: LearningEvent) -> some View {
        Text(event.label).font(.subheadline.weight(.medium))
        Text(event.at, format: .dateTime.month().day().year().hour().minute()).font(.caption).foregroundStyle(.secondary)
    }

    private func noteRow(_ note: MemoryNote, book: ChatMemory, event: LearningEvent? = nil) -> some View {
        Button {
            draft = MemoryDraft(version: book.version, text: note.body, topicID: topic?.id, note: note)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                if let event { heading(event) }
                if let title = note.lessonTitle { Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary) }
                Text(verbatim: note.concise ?? note.body).lineLimit(expanded == nil ? 3 : nil)
                if note.needsReview {
                    Label("Needs review", systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.secondary)
                }
                if let source = note.sourceTopic, !source.isEmpty, source != chat.account.chatId {
                    Text("From " + chat.topicTitle(source)).font(.caption).foregroundStyle(.secondary)
                } else if let n = note.evidence, n > 0 {
                    Text("Based on \(n) message\(n == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                }
                if note.concise != nil { Text("Review original").font(.caption).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).modifier(InspectorCard())
        }.buttonStyle(.plain).disabled(readOnly || topic?.archived == true)
    }

    @ViewBuilder private func contents(_ book: ChatMemory) -> some View {
        let notes = book.notes.filter { $0.profilePage == nil }.sorted { ($0.revision ?? 0) > ($1.revision ?? 0) }
        if expanded != .history {
            if expanded == nil { heading(.memories, count: notes.count) }
            if notes.isEmpty { Text(topic == nil ? "No global memories yet." : "No memories in this topic yet.").foregroundStyle(.secondary) }
            ForEach(notes.prefix(expanded == nil ? 2 : notes.count)) { note in noteRow(note, book: book) }
            if topic?.archived != true {
                Button("Add Memory…", systemImage: "plus") {
                    draft = MemoryDraft(version: book.version, text: "", topicID: topic?.id)
                }.disabled(readOnly)
            }
        }
        if topic == nil, expanded != .memories {
            let events = chat.workspace?.learning ?? []
            if expanded == nil { heading(.history, count: events.count).padding(.top, 8) }
            if events.isEmpty { Text("New lessons and skills will appear here.").foregroundStyle(.secondary) }
            ForEach(events.prefix(expanded == nil ? 2 : events.count)) { event in
                if let note = book.notes.first(where: { $0.id == event.noteId }) {
                    noteRow(note, book: book, event: event)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        heading(event)
                        if let skill = chat.workspace?.personalSkills?.first(where: { $0.id == event.skillId && $0.topicId == chat.account.chatId }) {
                            PersonalSkillRow(chat: chat, guide: skill).disabled(readOnly)
                        } else if let detail = event.explanation {
                            Text(verbatim: detail)
                            Button("Undo") { Task { await chat.perform("undo_adaptation", target: event.id) } }
                                .disabled(readOnly || chat.changingWork)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(12).modifier(InspectorCard())
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if failed {
                Button("Couldn’t load memories. Retry") { retry += 1 }
            } else if let book = chat.memory(for: topic?.id), book.book == (topic?.id ?? chat.account.chatId) {
                contents(book)
            } else { ProgressView("Loading memories…") }
        }
        .task(id: "\(topic?.id ?? chat.account.chatId)-\(topic?.memoryVersion ?? 0)-\(retry)") {
            failed = false
            do { try await chat.loadMemory(for: topic?.id) }
            catch { if !Task.isCancelled { failed = true } }
        }
        .sheet(item: $draft) { MemoryEditor(chat: chat, draft: $0) }
        .sheet(item: $showing) { kind in
            ProjectSheet(title: kind.rawValue, width: 500, preferredHeight: 520) { _ in
                ConversationMemoryPanel(chat: chat, topic: topic, readOnly: readOnly, expanded: kind)
            } actions: { EmptyView() }
        }
    }
}

private extension LearningEvent {
    var label: String {
        switch kind {
        case "suggested": "Suggested a memory"
        case "inferred": "Noticed a pattern"
        case "confirmed": "Confirmed a lesson"
        case "shortened": "Suggested shorter wording"
        case "skill_proposed": "Suggested a skill"
        case "skill_enabled": "Enabled a skill"
        case "skill_helpful": "Helpful skill"
        case "skill_paused", "skill_missed": "Paused a skill"
        case "hours", "priority", "meeting": "Adjusted your routine"
        default: "Saved a memory"
        }
    }
}

private extension MemoryNote {
    var lessonTitle: String? {
        switch lesson {
        case "episode": "Past experience"
        case "procedure": "Procedure"
        case "correction": "Correction"
        case "opportunity": "Opportunity"
        case "preference": "Preference"
        default: nil
        }
    }
}
