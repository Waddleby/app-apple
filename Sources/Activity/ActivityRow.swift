import SwiftUI

struct ActivityRow: View {
    let event: ActivityEvent
    let chat: ServerChat
    @Binding var expanded: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var title: String {
        switch event.kind {
        case "connector_event":
            if let entity = event.details?.resource?.nonEmpty { return entity }
        case "task":
            if let task = chat.workspace?.tasks.first(where: { $0.id == event.details?.taskId || $0.turnId == event.id }) { return task.title }
        case _ where event.scheduled:
            if let run = chat.workspace?.scheduleActivity?.first(where: { $0.id == event.id }) { return run.detail }
        default: break
        }
        return event.label
    }

    private var color: Color {
        switch event.state {
        case "failed": .red
        case "pending": .orange
        default: .secondary
        }
    }

    var body: some View {
        let open = expanded == event.id
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(reduceMotion ? nil : .default) { expanded = open ? nil : event.id }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    symbol
                    summary(open: open)
                    Image(systemName: open ? "chevron.down" : "chevron.forward")
                        .font(.caption.bold()).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .rowTapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                ActivityEventDetails(event: event, chat: chat, showsLabel: title != event.label)
                    .labeledContentStyle(DetailFieldStyle())
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private var symbol: some View {
        if event.state == "running" {
            ProgressView().controlSize(.small).frame(width: 20).accessibilityHidden(true)
        } else if !typeSize.isAccessibilitySize {
            Image(systemName: event.state == "failed" ? "exclamationmark.triangle.fill" : event.icon)
                .foregroundStyle(color).frame(minWidth: 20).accessibilityHidden(true)
        }
    }

    private func summary(open: Bool) -> some View {
        let text = VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.body.weight(.medium)).lineLimit(open || typeSize.isAccessibilitySize ? nil : 2)
            Text("\(event.outcome) · \(chat.topicTitle(event.topicId))")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        let time = Text(event.startedAt, style: .time).font(.caption).monospacedDigit().foregroundStyle(.secondary)
        return AdaptivePair(alignment: .firstTextBaseline, spacing: 8, stacked: 3) { text } trailing: { time }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ActivityEventDetails: View {
    let event: ActivityEvent
    let chat: ServerChat
    let showsLabel: Bool
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var rule: NotificationRule? { chat.workspace?.notifications?.first { $0.id == event.id } }

    /// An update that still asks for a decision can't be dismissed.
    private var canDismiss: Bool {
        guard event.kind == "connector_event", ["delivered", "deferred"].contains(event.state) else { return false }
        guard let message = rule?.messageId.nonEmpty else { return true }
        return !chat.openPrompts.contains { $0.messageId == message }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if showsLabel { Text(event.label).font(.headline) }
            triage
            rows(event.evidence)
            if let count = event.details?.groupSize, count > 1 {
                Text("\(count) changes from the same connector shared one AI check.").foregroundStyle(.secondary)
            }
            if let explanation = event.explanation { Text(explanation).foregroundStyle(.secondary) }
            rows(event.measurements)
            if let rule { NotificationFeedback(chat: chat, rule: rule) }
            if canDismiss {
                Button(event.state == "deferred" ? "Leave out of brief" : "Dismiss update") {
                    Task { await chat.perform("dismiss_update", target: event.id) }
                }
                .buttonStyle(.textRow).disabled(chat.locked)
            }
            Button("Open conversation", systemImage: "bubble.left") {
                if model.hub != .activity { dismiss() }
                model.showingAdvanced = false
                model.open(conversation: event.topicId)
            }
            .buttonStyle(.textRow)
        }
        .font(.subheadline).monospacedDigit()
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// What the quick check decided, unless the event was too important for one.
    @ViewBuilder private var triage: some View {
        if event.details?.critical == true {
            Label("Critical event · Sent without a quick check", systemImage: "bolt.fill")
        } else if event.details?.priority == true {
            Label("Priority change", systemImage: "flag")
        } else if let route = event.details?.triage?.nonEmpty {
            if let vote = event.details?.triageVote?.nonEmpty, ["shadow", "filter"].contains(route) {
                LabeledContent(route == "shadow" ? "Triage suggestion only" : "Triage", value: vote.capitalized)
            } else if let note = event.triageNote(route) {
                Text(note)
            }
            CountRow("Batch token allowance used", event.details?.triageTokens)
        }
    }

    private func rows(_ facts: [(label: String, value: String)]) -> some View {
        ForEach(facts, id: \.label) { LabeledContent($0.label, value: $0.value) }
    }
}
