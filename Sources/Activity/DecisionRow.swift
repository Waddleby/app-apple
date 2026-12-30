import SwiftUI

/// One update and why it reached the owner or didn't.
struct DecisionRow: View {
    let chat: ServerChat
    let event: DecisionLabReport.Event
    let loading: Bool
    /// The one event that is open, and the one with feedback that may not have arrived.
    @Binding var expanded: String?
    @Binding var unconfirmed: String?
    let refresh: () async -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var detail: String {
        let state = event.marked ? "Marked as missed" : event.critical ? "Critical" : nil
        return [state, event.state.capitalized, event.at.dayAndTime]
            .compactMap { $0?.nonEmpty }.joined(separator: " · ")
    }

    var body: some View {
        let open = expanded == event.id
        VStack(alignment: .leading, spacing: 9) {
            Button { expanded = open ? nil : event.id } label: { header(open: open) }
                .buttonStyle(.plain).accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                Text(event.rationale).fixedSize(horizontal: false, vertical: true).font(.callout)
                facts
                if event.marked || event.canMark { feedback }
            }
            if unconfirmed == event.id {
                Text("Couldn’t confirm this change.").font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Refresh to check", systemImage: "arrow.clockwise") { Task { await refresh() } }
                    .buttonStyle(.borderless).disabled(loading)
            }
        }
        .labeledContentStyle(.report)
        .padding(.vertical, 6)
    }

    private func header(open: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: event.marked ? "flag.fill" : event.critical ? "bolt.fill" : "point.3.connected.trianglepath.dotted")
                .foregroundStyle(event.marked ? Color.orange : .secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: event.resource.nonEmpty ?? sourceName(event.source)).fontWeight(.medium)
                    .lineLimit(open || typeSize.isAccessibilitySize ? nil : 2)
                Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: open ? "chevron.up" : "chevron.down")
                .foregroundStyle(.secondary).font(.caption).accessibilityHidden(true)
        }
        #if os(iOS)
        .frame(minHeight: 44)
        #endif
        .contentShape(.rect)
    }

    private var facts: some View {
        Group {
            if !event.pattern.isEmpty {
                LabeledContent("Local pattern", value: event.pattern.replacing("_", with: " ").capitalized)
                CountRow("Prior checks", event.examples)
            }
            if !event.vote.isEmpty { LabeledContent("Screening vote", value: event.vote.capitalized) }
            CountRow("Updates checked together", event.group)
            if let elapsed = event.elapsedMs {
                LabeledContent("Time to decision", value: elapsed < 1000 ? "\(elapsed) ms" : Duration.milliseconds(elapsed).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)))
            }
            if event.instructionBytes + event.contextBytes > 0 {
                DisclosureGroup("Request size for this group") {
                    LabeledContent("Instructions", value: event.instructionBytes.formatted() + " B")
                    LabeledContent("Input", value: event.contextBytes.formatted() + " B")
                    LabeledContent("Tool descriptions", value: event.toolBytes.formatted() + " B")
                }
            }
        }
        .monospacedDigit()
    }

    @ViewBuilder private var feedback: some View {
        Button {
            Task {
                if await chat.perform(event.marked ? "clear_missed" : "mark_missed", target: event.id) != nil {
                    await refresh()
                } else {
                    unconfirmed = event.id
                }
            }
        } label: {
            Label(event.marked ? "Undo missed update" : "Pip missed this", systemImage: event.marked ? "arrow.uturn.backward" : "flag")
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                #if os(iOS)
                .frame(minHeight: 44)
                #endif
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(loading || chat.locked)
        if chat.readProblem != nil {
            Text("Feedback is unavailable while reconnecting.").font(.callout).foregroundStyle(.secondary)
        }
    }
}

private extension DecisionLabReport.Event {
    var rationale: String {
        if critical { return "The app asked for a check right away. Your alert settings still apply." }
        switch reason {
        case "replaced": return "A newer reading arrived before this one needed a check."
        case "familiar": return "As usual for this time of day."
        case "triage_noise": return "The quick check found only routine changes."
        case "triage_context": return "Pip kept this for context without interrupting you."
        case "no_update": return "Pip found no useful next step."
        case "timely": return "This needed timely attention."
        case "quiet_hours", "background", "learned_brief", "frequency": return "Saved for a brief so it wouldn’t interrupt you."
        case "muted": return "You muted this."
        case "superseded": return "The facts changed before this was sent."
        case "": return priority ? "Priority check." : "Waiting for an assessment."
        default: return "Decision · " + reason.replacing("_", with: " ")
        }
    }
}
