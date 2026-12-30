import SwiftUI

/// What happened today, in numbers.
struct ActivitySummary: View {
    let chat: ServerChat
    let data: ActivitySnapshot
    /// Whether the last read worked. Without it there is no status.
    let current: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading
            checks
            CountRow("Waiting for processing", data.waitingInputs)
            if data.reported > 0 {
                LabeledContent("Reported tokens", value: data.tokens, format: .number).monospacedDigit()
            }
            Text(data.reported > 0
                 ? "\(data.timeZone) · Usage reported for \(data.reported) \(data.reported == 1 ? "call" : "calls")"
                 : data.timeZone)
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder private var heading: some View {
        let title = Text("Today").font(.title2.bold()).accessibilityAddTraits(.isHeader)
        if current {
            let status = Label(chat.live ? "Live" : "Syncing", systemImage: chat.live ? "waveform.path.ecg" : "arrow.triangle.2.circlepath")
                .font(.subheadline.weight(.medium)).foregroundStyle(chat.live ? Color.green : .secondary)
            AdaptivePair(stacked: 4) { title } trailing: { status }
        } else {
            title
        }
    }

    @ViewBuilder private var checks: some View {
        LabeledContent("Scheduled AI checks", value: data.scheduledAI ? data.scheduleRuns.formatted() : "Off").monospacedDigit()
        LabeledContent("Connector checks", value: data.connectorChecks ? data.connectorRuns.formatted() : "Off").monospacedDigit()
        if data.connectorChecks, let received = data.receivedEvents, let screened = data.screenedOut {
            Text("\(received) events received · \(screened) handled without waking · \(data.directEvents ?? 0) critical")
                .font(.caption).foregroundStyle(.secondary)
        }
        CountRow("Screening allowance used", data.triageTokens)
        LabeledContent("Proactive updates", value: data.updatesUsed, format: .number).monospacedDigit()
        CountRow("Queued changes", data.pendingWakes)
        if chat.workspace?.paused == true {
            Label("Automation paused", systemImage: "pause.circle")
        } else if data.quiet {
            Label("Quiet hours · Routine updates go to the brief", systemImage: "moon")
        }
    }
}

/// How updates were checked and delivered, for someone who wants to look into it.
struct ActivityDetails: View {
    let data: ActivitySnapshot

    var body: some View {
        if let route = data.routing, let deeper = data.investigations,
           route.attempts + deeper.attempts > 0 || data.comparison != nil {
            DisclosureGroup("How updates were checked") {
                checks(route, deeper).monospacedDigit().padding(.top, 8)
            }
        }
        if let calls = data.calls {
            VStack(alignment: .leading, spacing: 12) {
                DisclosureGroup("Processing and delivery") { processing(calls).padding(.top, 8) }
                if let sources = data.sources, !sources.isEmpty {
                    DisclosureGroup("Connected sources") {
                        ForEach(sources, id: \.source) { SourceStatus(source: $0) }
                    }
                }
            }
            .monospacedDigit()
        }
    }

    private func checks(_ route: ActivitySnapshot.Stage, _ deeper: ActivitySnapshot.Stage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            stage("Quick checks", route)
            stage("Investigations", deeper)
            CountRow("Evidence searches", deeper.reads)
            LabeledContent("Findings", value: data.findings ?? 0, format: .number)
            retries
            if let matches = data.comparison {
                Divider()
                Text("Current booking conflicts").fontWeight(.medium)
                LabeledContent("Flagged by both", value: matches.both, format: .number)
                LabeledContent("Reference check only", value: matches.onlyRule, format: .number)
                LabeledContent("Assistant only", value: matches.onlyModel, format: .number)
                CountRow("Not yet assessed", matches.unassessed)
                Text("Your mail and calendar disagree about a booking. Check which one is right.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func processing(_ calls: ActivitySnapshot.Calls) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Model requests", value: calls.attempts, format: .number)
            if let returned = calls.returned { LabeledContent("Responses received", value: returned, format: .number) }
            CountRow("Repeat attempts", calls.retries)
            CountRow("Failed requests", calls.failed)
            CountRow("Outcome unknown", calls.uncertain)
            CountRow("Declined before processing", calls.busy)
            LabeledContent("Screening requests", value: calls.screenings, format: .number)
            CountRow("Usage unavailable", calls.unknownUsage)
            CountRow("Recovered after restart", calls.recovered)
            LabeledContent("Updates released", value: calls.notices, format: .number)
            LabeledContent("Push attempts", value: calls.pushAttempts, format: .number)
            LabeledContent("Accepted by Apple", value: calls.accepted, format: .number)
            retries
        }
    }

    private var retries: some View { Text("Includes retries.").font(.caption).foregroundStyle(.secondary) }

    private func stage(_ label: LocalizedStringKey, _ stats: ActivitySnapshot.Stage) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            LabeledContent(label, value: stats.attempts, format: .number)
            if let ms = stats.medianMs {
                let seconds = (Double(ms) / 1000).formatted(.number.precision(.fractionLength(1)))
                Text("Median \(seconds) s · \(stats.reported == 0 ? "No token count" : "\(stats.tokens.formatted()) tokens")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct SourceStatus: View {
    let source: ActivitySnapshot.Source

    private var coverage: String {
        switch source.status {
        case "sample": "Recent sample"
        case "partial": "Partial read"
        case "baseline": "Initial snapshot"
        case "reset": "History restarted"
        case "history": "Change history"
        default: "Current snapshot"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(sourceName(source.source), value: source.connected ? coverage : "Disconnected")
            Text(source.readAt.map { "Last read \(time($0))" } ?? "No recorded read")
            if source.pending > 0 { Text("\(source.pending) \(source.pending == 1 ? "change" : "changes") awaiting storage") }
            if source.filtered > 0 { Text("\(source.filtered) filtered during the last read") }
            if let gap = source.gapAt, let reason = source.lastGap {
                Label("\(source.gaps) \(source.gaps == 1 ? "gap" : "gaps") · \(reason.replacing("_", with: " ")) on \(time(gap))", systemImage: "exclamationmark.triangle")
            }
        }
        .font(.callout).padding(.top, 8)
    }

    private func time(_ date: Date) -> String { date.dayAndTime }
}
