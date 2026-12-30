import SwiftUI

/// Shows how the server filters updates, and lets the owner mark what it should have told them.
struct DecisionLab: View {
    private enum Failure { case review, older }

    let chat: ServerChat
    @State private var days = 7
    @State private var report: DecisionLabReport?
    @State private var events: [DecisionLabReport.Event] = []
    @State private var next: String?
    @State private var expanded: String?
    @State private var failure: Failure?
    /// The event with feedback that may not have arrived.
    @State private var unconfirmed: String?
    @State private var request = UUID()
    @State private var loading = false

    var body: some View {
        VStack(spacing: 0) {
            TabsOrMenu(title: "Period", selection: $days, options: [(1, "24 hours"), (7, "7 days"), (30, "30 days")])
                .frame(maxWidth: 380).frame(maxWidth: .infinity)
                .padding(.horizontal).padding(.vertical, 8)
            if let report, report.days == days {
                if failure == .review {
                    Button("Refresh failed. Try again", systemImage: "arrow.clockwise") { Task { await read() } }
                        .disabled(loading).padding(.bottom, 8)
                }
                WorkList {
                    if let suite = report.evaluation { Section { PolicyLink(suite: suite) } }
                    RoutingComparison(report: report)
                    OwnerFeedback(report: report)
                    recent
                }
                .refreshable { await read() }
            } else if failure == nil || loading {
                ProgressView("Comparing decisions…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("No review available", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("Check your connection and server version.")
                } actions: {
                    Button("Try Again") { Task { await read() } }
                }
            }
        }
        .background(Color.panel.ignoresSafeArea())
        .navigationTitle("Decision Lab").inlineTitle()
        .navigationDestination(for: DecisionLabReport.Evaluation.self) { PolicyResults(suite: $0).paneDestination() }
        .toolbar {
            Button {
                Task { await read() }
            } label: {
                if loading && report?.days == days {
                    ProgressView().controlSize(.small).accessibilityLabel("Refreshing decisions")
                } else {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
            .disabled(loading)
        }
        .task(id: days) { expanded = nil; await read() }
    }

    private var recent: some View {
        Section {
            if events.isEmpty {
                Text("No connector updates in this period.").foregroundStyle(.secondary)
            }
            ForEach(events) { event in
                DecisionRow(chat: chat, event: event, loading: loading, expanded: $expanded, unconfirmed: $unconfirmed) { await read() }
            }
            if next != nil {
                Button(failure == .older ? "Retry older updates" : "Show older updates") {
                    Task { await read(older: true) }
                }
                .disabled(loading)
            }
        } header: {
            Text("Recent decisions")
        } footer: {
            Text("Mark what Pip should have told you. Similar changes get more attention for 30 days.")
        }
    }

    private func read(older: Bool = false) async {
        let id = UUID()
        request = id
        loading = true
        defer { if request == id { loading = false } }
        do {
            let page = try await chat.api.reviewRouting(days: days, before: older ? next : nil)
            guard !Task.isCancelled, request == id, page.days == days else { return }
            failure = nil
            unconfirmed = nil
            report = page
            let known = Set(older ? events.map(\.id) : [])
            events = (older ? events : []) + page.recent.filter { !known.contains($0.id) }
            next = page.next
        } catch {
            guard request == id, !Task.isCancelled else { return }
            failure = older ? .older : .review
            unconfirmed = nil
        }
    }
}

extension LabeledContentStyle where Self == DetailFieldStyle {
    /// For a report. The label is as strong as its value.
    static var report: DetailFieldStyle { DetailFieldStyle(spacing: 8, label: nil, stackedLabel: nil) }
}

private struct PolicyLink: View {
    let suite: PolicySuite

    var body: some View {
        NavigationLink(value: suite) {
            HStack(spacing: 12) {
                if !suite.cases.isEmpty {
                    let passed = suite.passed == suite.cases.count
                    Image(systemName: passed ? "checkmark.circle" : "exclamationmark.triangle")
                        .foregroundStyle(passed ? Color.green : .orange)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Proactive checks").font(.body.weight(.medium))
                    Text(suite.cases.isEmpty ? "No scenarios available" : "\(suite.passed) of \(suite.cases.count) scenarios passed")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.callout)
            }
            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)
        }
    }
}

private struct OwnerFeedback: View {
    let report: DecisionLabReport

    var body: some View {
        if let feedback = report.feedback {
            Section("Your feedback") {
                LabeledContent("Useful updates", value: feedback.helpful, format: .number)
                LabeledContent("Not useful", value: feedback.dismissed, format: .number)
                LabeledContent("Missed updates", value: report.flagged, format: .number)
                if feedback.replies + feedback.usefulSkills + feedback.pausedSkills > 0 {
                    LabeledContent("Helpful skill versions", value: feedback.usefulSkills, format: .number)
                    LabeledContent("Paused by feedback", value: feedback.pausedSkills, format: .number)
                    LabeledContent("Replies using personal skills", value: feedback.replies, format: .number)
                    if let ms = feedback.medianMs {
                        LabeledContent("Median reply time", value: Duration.milliseconds(ms).formatted(.units(allowed: [.seconds, .milliseconds])))
                    }
                    if feedback.reported > 0 { LabeledContent("Reported tokens", value: feedback.tokens, format: .number) }
                }
            }
            .labeledContentStyle(.report).monospacedDigit()
        }
        if let trends = report.feedback?.trends, !trends.isEmpty {
            Section("Outcomes over time") {
                ForEach(trends, id: \.kind) { LabeledContent($0.kind, value: "\($0.current) · previously \($0.previous)") }
            }
            .labeledContentStyle(.report).monospacedDigit()
        }
        if let silent = report.silent, !silent.isEmpty {
            Section("Kept quiet") {
                DisclosureGroup {
                    ForEach(silent.sorted { $0.key < $1.key }, id: \.key) { reason, count in
                        LabeledContent(reason.replacing("_", with: " ").capitalized, value: count, format: .number)
                    }
                } label: {
                    LabeledContent("Silent updates", value: silent.values.reduce(0, +), format: .number)
                }
            }
            .labeledContentStyle(.report).monospacedDigit()
        }
    }
}

private struct RoutingComparison: View {
    let report: DecisionLabReport

    var body: some View {
        Section {
            Group {
                LabeledContent("Incoming updates", value: report.observations, format: .number)
                LabeledContent("Replaced by fresher data", value: report.replaced, format: .number)
                LabeledContent("Critical bypasses", value: report.direct, format: .number)
                LabeledContent("Misses you flagged", value: report.flagged, format: .number)
                LabeledContent("Agent calls", value: report.calls, format: .number)
                LabeledContent("Agent tokens", value: report.reported > 0 ? report.tokens.formatted() : "Not reported")
                CountRow("Screening tokens", report.screening)
                if let ms = report.medianMs { LabeledContent("Median agent time", value: "\(ms.formatted()) ms") }
            }
            .labeledContentStyle(.report).monospacedDigit()
        } header: { Text("What happened") } footer: {
            if report.calls > 0 {
                Text("Tokens from \(report.reported) of \(report.calls) calls, without screening.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Section {
            if report.compared > 0 {
                trial("Review every group", report.baseline)
                trial("Learn local patterns", report.adaptive)
                if report.scored > 0 { trial("Apply screening votes", report.scorer) }
            } else {
                Text("Comparisons start when new routine updates finish processing.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: { Text("Compare filters") } footer: {
            if report.compared > 0 {
                Text("The bars show how many updates reach Pip. A potential miss is a useful update the filter would hide.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func trial(_ title: String, _ value: DecisionLabReport.Trial) -> some View {
        let groups = value.groups == 1 ? "1 group" : "\(value.groups.formatted()) groups"
        let misses = value.risks == 1 ? "1 potential miss" : "\(value.risks.formatted()) potential misses"
        let unverified = "\(value.unverified.formatted()) unverified"
        let details = Group {
            Text(misses)
                .fontWeight(value.risks > 0 ? .semibold : .regular)
                .foregroundStyle(value.risks > 0 ? Color.primary : Color.secondary)
            Text(unverified)
            Text(groups)
        }
        return VStack(alignment: .leading, spacing: 6) {
            LabeledContent(title, value: "\(value.kept.formatted()) of \(report.compared.formatted())")
                .labeledContentStyle(.report)
                .fontWeight(.medium)
            ProgressView(value: Double(value.kept), total: Double(report.compared))
                .progressViewStyle(.linear)
            AdaptiveRow(spacing: 12, stacked: 3) { details }
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .monospacedDigit()
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text("\(value.kept) of \(report.compared) updates would reach Pip. \(misses), \(unverified), \(groups)."))
    }
}
