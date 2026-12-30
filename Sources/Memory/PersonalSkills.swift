import SwiftUI

struct PersonalSkillRow: View {
    let chat: ServerChat
    let guide: PersonalSkill
    @State private var editing: PersonalSkill?

    var body: some View {
        Button { editing = guide } label: {
            ProjectRow(title: guide.title, note: chat.topicTitle(guide.topicId),
                       icon: "book.closed", value: guide.state == "proposed" ? "Review" : guide.state.capitalized)
        }
        .buttonStyle(.plain)
        .sheet(item: $editing) { SkillReview(chat: chat, original: $0) }
    }
}

private struct SkillReview: View {
    let chat: ServerChat
    let original: PersonalSkill
    @State private var text: String
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false
    @State private var confirm = false

    init(chat: ServerChat, original: PersonalSkill) {
        self.chat = chat
        self.original = original
        _text = State(initialValue: original.body)
    }

    private var current: PersonalSkill? {
        chat.workspace?.personalSkills?.first { $0.id == original.id }
    }

    private var stale: Bool { current?.rev != original.rev }

    private var locked: Bool { stale || chat.locked }

    private var procedureIssue: String? {
        if text.isBlank { return "Enter a procedure." }
        if text.count > 1024 { return "Shorten the procedure to 1,024 characters or fewer." }
        return nil
    }

    @ViewBuilder private var feedback: some View {
        Button("Helpful") { commit("helpful") }
        Button("Not helpful · Pause") { commit("missed") }
    }

    private func commit(_ status: String) {
        Task {
            if await chat.perform("personal_skill", target: original.id, rev: original.rev,
                                  status: status, answer: status == "enable" ? text : nil) != nil {
                dismiss()
            } else { failed = true }
        }
    }

    var body: some View {
        ProjectSheet(title: "Personal skill", preferredHeight: 270) { _ in
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(original.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Label(chat.topicTitle(original.topicId), systemImage: "bubble.left")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ChangeStatus(chat: chat, failure: current == nil ? "This skill is no longer available."
                             : stale ? "This skill changed. Reopen it to review the latest version."
                             : failed ? "Couldn’t update this skill. Check your connection." : nil)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Procedure").font(.headline).accessibilityHidden(!stale)
                    if stale {
                        Text(verbatim: text).textSelection(.enabled)
                    } else {
                        TextField("When to use this and what to do", text: $text, axis: .vertical)
                            .softField().lineLimit(3...10).accessibilityLabel("Procedure")
                            .disabled(locked)
                        if let procedureIssue {
                            Label(procedureIssue, systemImage: "exclamationmark.triangle").font(.callout)
                        }
                    }
                    Text("Only works here, when you ask.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if original.state == "enabled", let current, current.rev == original.rev, current.uses > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(current.uses == 1 ? "Pip used this version in one reply." : "Pip used this version in \(current.uses) replies.")
                        AdaptiveRow(spacing: 12, stacked: 8) { feedback }
                            .buttonStyle(.bordered)
                            .disabled(locked || text != original.body)
                    }
                } else if original.rating == "missed" {
                    Text("Paused after your feedback. Edit it before you turn it on again.")
                }
                Divider()
                Button(original.state == "proposed" ? "Dismiss suggestion" : "Delete skill…", role: .destructive) {
                    if original.state == "proposed" { commit("delete") } else { confirm = true }
                }
                .disabled(locked)
            }
            #if os(iOS)
            .controlSize(.large)
            #endif
        } actions: {
            if original.state == "enabled" {
                Button("Pause") { commit("pause") }
                    .disabled(locked)
            }
            Button(original.state == "enabled" ? "Save" : "Enable") { commit("enable") }
                .buttonStyle(.borderedProminent)
                .disabled(locked || procedureIssue != nil ||
                          (text == original.body && original.state == "enabled"))
        }
        .confirmationDialog("Delete “\(original.title)”?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { commit("delete") }
                .disabled(locked)
        }
    }
}
