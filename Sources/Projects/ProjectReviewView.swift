import SwiftUI

struct ProjectReviewButton: View {
    let chat: ServerChat
    let topicID: String
    var showTopic = false
    @State private var showing = false

    private var review: ProjectReview? { chat.workspace?.reviews?.first { $0.topicId == topicID } }
    private var note: String {
        if chat.workspace?.paused == true { return "Background work paused" }
        if chat.workspace?.initiative == "Quiet" { return "Reviews are off" }
        guard let review else { return "Check deadlines, blockers and costs" }
        if review.stale { return "Plan changed since the last check" }
        if review.dismissed { return "Dismissed until something changes" }
        let count = review.findings.count
        if count == 0 { return review.preparation == nil ? "No issues at the last check" : "Prepared a starting point" }
        if showTopic, review.preparation == nil, let first = review.findings.first { return first.text }
        let summary = count == 1 ? "1 item to review" : "\(count) items to review"
        return review.preparation == nil ? summary : summary + " and a private draft"
    }
    var body: some View {
        Button { showing = true } label: {
            ProjectRow(title: showTopic ? chat.topicTitle(topicID) : "Project Review", note: note, icon: "checklist",
                       warning: review?.findings.contains { ["overdue", "budget"].contains($0.kind) } == true)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing) { ProjectReviewDetail(chat: chat, topicID: topicID) }
    }
}

struct ProjectReviewDetail: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    let chat: ServerChat
    let topicID: String
    @State private var failed = false
    @State private var selected: ProjectReview.Finding?
    private var review: ProjectReview? { chat.workspace?.reviews?.first { $0.topicId == topicID } }
    private var topic: WorkTopic? { chat.workspace?.topics.first { $0.id == topicID } }
    private var disabled: Bool {
        chat.reviewsPaused || topic?.archived != false
    }

    var body: some View {
        ProjectSheet(title: "Project Review", preferredHeight: 240) { _ in
            VStack(alignment: .leading, spacing: 13) {
                Text(chat.topicTitle(topicID)).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ChangeStatus(chat: chat, failure: failed ? "Couldn’t update the review. Try again." : nil)
                if disabled {
                    Text("Needs an active project, and Balanced or Proactive in Your Day.")
                } else if let review {
                    if review.dismissed && !review.stale {
                        Text("Hidden from For You until the findings change.").font(.callout).foregroundStyle(.secondary)
                    }
                    if review.stale {
                        Label("This project has changed. Check again for current findings.", systemImage: "arrow.clockwise")
                    } else if review.findings.isEmpty {
                        Label("No issues at the last check.", systemImage: "checkmark.circle")
                    } else {
                        ForEach(review.findings, id: \.key) { finding($0) }
                    }
                    if let draft = review.preparation, let item = chat.workspace?.tasks.first(where: { $0.id == review.preparedTask }) {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Label(item.title, systemImage: "doc.text").font(.headline).accessibilityAddTraits(.isHeader)
                            Text("Not sent. Dismissing the review deletes it.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Text(verbatim: draft).textSelection(.enabled)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        ProjectField("Last check", review.checked.dayAndTime)
                        ProjectField("Next check", review.next.dayAndTime)
                        if let revisit = review.revisit {
                            ProjectField("Before the deadline", revisit.dayAndTime)
                        }
                    }
                    .font(.subheadline).monospacedDigit()
                } else if chat.readProblem == nil && !chat.changingWork {
                    Text("Not checked yet")
                }
            }
            .lineLimit(nil)
            .frame(maxWidth: .infinity, alignment: .leading)
        } actions: {
            if !disabled {
                Button("Check Now") { change("review_project", rev: topic?.rev) }.disabled(chat.locked)
                if let review, !review.dismissed && (!review.findings.isEmpty || review.preparation != nil) {
                    let hint = review.preparation == nil
                        ? "Hides this review from For You until the findings change."
                        : "Hides this review from For You and removes the private draft."
                    Button("Dismiss") { change("dismiss_review", rev: review.rev) }
                        .accessibilityLabel("Dismiss Review")
                        .accessibilityHint(Text(hint))
                        .help(hint)
                        .disabled(chat.locked)
                }
            }
        }
        .sheet(item: $selected) { item in
            if item.kind == "budget" || item.kind == "dates" {
                BudgetDetail(chat: chat, topicID: topicID)
            } else if chat.workspace?.scenarios?.contains(where: { $0.id == item.id }) == true {
                ScenarioDetail(chat: chat, id: item.id)
            } else if chat.workspace?.shortlists?.contains(where: { $0.id == item.id }) == true {
                ShortlistDetail(chat: chat, id: item.id)
            } else if chat.workspace?.monitors?.contains(where: { $0.id == item.id }) == true {
                MonitorDetail(chat: chat, id: item.id)
            } else if let doc = chat.workspace?.documents?.first(where: { $0.id == item.id }) {
                DocumentReader(chat: chat, item: doc)
            } else {
                TaskSheet(chat: chat, id: item.id)
            }
        }
    }

    @ViewBuilder private func finding(_ item: ProjectReview.Finding) -> some View {
        if let other = item.relatedTopic, other != topicID {
            Button {
                dismiss()
                model.open(conversation: other)
            } label: {
                ProjectRow(title: item.text, note: "Open " + chat.topicTitle(other), icon: symbol(item.kind), warning: true)
            }
            .buttonStyle(.plain)
        } else if opens(item) {
            Button { selected = item } label: {
                ProjectRow(title: item.text, note: note(item), icon: symbol(item.kind), warning: ["overdue", "budget"].contains(item.kind))
            }
            .buttonStyle(.plain)
        } else {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: item.text).fontWeight(.medium)
                    if item.due != nil { Text(note(item)).font(.subheadline).foregroundStyle(.secondary) }
                }
            } icon: {
                Image(systemName: symbol(item.kind)).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func opens(_ item: ProjectReview.Finding) -> Bool {
        ["budget", "dates", "opportunity", "alternative", "unavailable", "outdated"].contains(item.kind)
            || chat.workspace?.tasks.contains { $0.id == item.id } == true
    }

    private func note(_ item: ProjectReview.Finding) -> String {
        if let due = item.due {
            let date = due.dayAndTime
            return item.kind == "overdue" ? "Overdue since \(date)" : "Due \(date)"
        }
        return item.kind.capitalized
    }

    private func symbol(_ kind: String) -> String {
        switch kind {
        case "dependency": "arrow.triangle.branch"
        case "deadline", "overdue": "clock"
        case "budget": "creditcard"
        case "outdated": "arrow.clockwise"
        case "opportunity", "alternative": "arrow.left.arrow.right"
        default: "exclamationmark.circle"
        }
    }

    private func change(_ action: String, rev: Int?) {
        Task { failed = await chat.perform(action, target: topicID, rev: rev) == nil }
    }
}
