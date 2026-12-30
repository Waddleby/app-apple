import SwiftUI
import Charts

struct UsageDashboard: View {
    let chat: ServerChat
    @Environment(\.scenePhase) private var phase
    @State private var days = 7
    @State private var report: UsageReport?
    @State private var failed = false
    @State private var reload = 0

    var body: some View {
        VStack(spacing: 0) {
            PageTabs("Period", selection: $days, [(1, "Today"), (7, "7 days"), (30, "30 days")])
                .frame(maxWidth: 380)
                .padding(.horizontal)
                .padding(.vertical, 8)
            if let report, report.days == days {
                if failed {
                    Label("Refresh failed. Showing the last report.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .padding(.horizontal)
                        .padding(.bottom, 6)
                }
                UsageContents(report: report, account: chat.account.id)
                    .refreshable { await read(days) }
            } else if failed {
                ContentUnavailableView {
                    Label("Usage unavailable", systemImage: "chart.bar.xaxis")
                } description: {
                    Text("Check your connection and server version.")
                } actions: {
                    Button("Try Again") { reload += 1 }
                }
            } else {
                ProgressView("Loading usage…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.panel.ignoresSafeArea())
        .navigationTitle("Usage & Cost").inlineTitle()
        .task(id: "\(days)-\(phase == .active)-\(reload)") {
            guard phase == .active else { return }
            failed = false
            let range = days
            while !Task.isCancelled {
                await read(range)
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }

    private func read(_ range: Int) async {
        do {
            let snapshot = try await chat.api.usage(days: range)
            guard !Task.isCancelled, range == days else { return }
            report = snapshot
            failed = false
        } catch {
            if !Task.isCancelled && range == days { failed = true }
        }
    }
}

private func elapsed(_ ms: Int?) -> String {
    guard let ms else { return "No sample" }
    if ms < 1000 { return "\(ms.formatted()) ms" }
    return (Double(ms) / 1_000).formatted(.number.precision(.fractionLength(1))) + " s"
}

func usageName(_ name: String) -> String {
    switch name {
    case "part": "Parallel research"
    case "merge": "Research summaries"
    case "route": "Quick checks"
    case "investigate": "Investigations"
    case "critical": "Critical updates"
    case "connector": "Connector checks"
    case "worker": "Private investigations"
    case "reflection": "Memory review"
    case "preparation": "Meeting preparation"
    case "schedule": "Scheduled follow-ups"
    case "morning": "Morning briefs"
    case "meeting": "Meeting briefs"
    case "chat": "Conversation follow-ups"
    case "triage", "screening": "Screening"
    case "unknown": "Unreported"
    default: workName(name).prefix(1).uppercased() + workName(name).dropFirst()
    }
}

private func reportedTokens(_ row: UsageReport.Row) -> String? {
    row.reported == 0 && row.calls > 0 ? nil : row.tokens.formatted()
}

private struct UsageContents: View {
    let report: UsageReport
    let account: UUID

    var body: some View {
        WorkList {
            Section {
                UsageTrend(report: report)
                LabeledContent("Model calls", value: report.total.calls, format: .number)
                CountRow("Busy before start", report.total.busy)
                CountRow("Failed or uncertain", report.total.errors)
                CountRow("Still running", report.total.pending)
            } footer: {
                Text("Usage reported for \(report.total.reported) of \(report.total.calls) calls, in \(report.zone)")
            }
            Section("Direct replies") {
                LabeledContent("First text · median", value: elapsed(report.direct.firstMs))
                LabeledContent("Full response · median", value: elapsed(report.direct.medianMs))
                LabeledContent("Full response · 95th percentile", value: elapsed(report.direct.p95Ms))
            }
            TokenCost(report: report, account: account)
            breakdown("Kinds of work", report.roles)
            breakdown("Models", report.models, identifiers: true)
            breakdown("Background work", report.background)
            ConnectorBreakdown(report: report)
        }
        .labeledContentStyle(DetailFieldStyle(spacing: 8, label: nil))
        .monospacedDigit()
    }

    @ViewBuilder private func breakdown(_ title: String, _ rows: [UsageReport.Row], identifiers: Bool = false) -> some View {
        if let top = rows.first {
            Section {
                ForEach(rows) { row in
                    let tokens = reportedTokens(row) ?? "Unavailable"
                    DisclosureGroup {
                        LabeledContent("Calls", value: row.calls, format: .number)
                        LabeledContent("Reported tokens", value: tokens)
                        LabeledContent("Median response", value: elapsed(row.medianMs))
                        if row.detailed > 0 {
                            LabeledContent("Uncached input", value: row.uncached, format: .number)
                            LabeledContent("Cached input", value: row.cached, format: .number)
                            LabeledContent("Output", value: row.output, format: .number)
                        }
                        CountRow("Usage unavailable", row.calls - row.reported)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            LabeledContent(identifiers && row.name != "unknown" ? row.name : usageName(row.name),
                                           value: tokens)
                            if top.tokens > 0 && row.reported > 0 {
                                ProgressView(value: Double(row.tokens), total: Double(top.tokens))
                                    .tint(.accentColor)
                                    .accessibilityHidden(true)
                            }
                        }.padding(.vertical, 5)
                    }
                }
            } header: { Text(title) }
        }
    }
}

private struct UsageTrend: View {
    let report: UsageReport
    @State private var selected: String?
    @ScaledMetric(relativeTo: .caption) private var chartHeight: CGFloat = 132

    private func summary(_ row: UsageReport.Row) -> Text {
        guard let tokens = reportedTokens(row) else {
            return Text("Tokens unavailable · \(row.calls.formatted()) calls")
        }
        return Text("\(tokens) reported tokens · \(row.calls.formatted()) calls")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Reported tokens").font(.subheadline).foregroundStyle(.secondary)
                if let tokens = reportedTokens(report.total) {
                    ViewThatFits(in: .horizontal) {
                        Text(tokens).font(.largeTitle.bold())
                        Text(tokens).font(.title2.bold())
                        Text(tokens).font(.headline).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Unavailable").foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            if report.days > 1 && report.total.tokens > 0 {
                Chart(report.daily) { row in
                    BarMark(x: .value("Day", row.name), y: .value("Tokens", row.tokens))
                        .clipShape(.rect(cornerRadius: 3))
                        .foregroundStyle(Color.accentColor)
                        .opacity(selected == nil || selected == row.name ? 1 : 0.35)
                        .accessibilityLabel(row.name)
                        .accessibilityValue(summary(row))
                }
                .chartXSelection(value: $selected)
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                        AxisGridLine()
                        AxisValueLabel(format: IntegerFormatStyle<Int>.number.notation(.compactName))
                    }
                }
                .frame(height: chartHeight).padding(.top, 6)
                Group {
                    if let entry = report.daily.first(where: { $0.name == selected }) {
                        LabeledContent(entry.name) { summary(entry) }
                    } else {
                        LabeledContent(report.start, value: report.end)
                    }
                }.font(.footnote).foregroundStyle(.secondary)
                .onChange(of: report.days) { selected = nil }
            }
        }.padding(.vertical, 6)
    }
}

private struct ConnectorBreakdown: View {
    let report: UsageReport

    var body: some View {
        Section {
            if report.sources.isEmpty {
                Text("No connector updates in this period.").foregroundStyle(.secondary)
            } else {
                LabeledContent("Updates received", value: report.sources.map(\.received).reduce(0, +), format: .number)
                LabeledContent("Agent checks", value: report.sources.map(\.calls).reduce(0, +), format: .number)
                LabeledContent("First checks avoided · estimate", value: report.total.grouped, format: .number)
                ForEach(report.sources) { source in
                    DisclosureGroup {
                        LabeledContent("Updates received", value: source.received, format: .number)
                        LabeledContent("Critical", value: source.critical, format: .number)
                        LabeledContent("Agent checks", value: source.calls, format: .number)
                        LabeledContent("Reported tokens", value: source.tokens, format: .number)
                        LabeledContent("Cross-source findings", value: source.findings, format: .number)
                        LabeledContent("Published", value: source.delivered, format: .number)
                        LabeledContent("Held for a brief", value: source.deferred, format: .number)
                        LabeledContent("Silent", value: source.silent, format: .number)
                        LabeledContent("Marked useful", value: source.useful, format: .number)
                        LabeledContent("Dismissed", value: source.dismissed, format: .number)
                        CountRow("In progress", source.pending)
                        CountRow("Failed", source.failed)
                    } label: {
                        LabeledContent(sourceName(source.name), value: "\(source.received.formatted()) updates · \(source.calls.formatted()) checks")
                    }
                }
            }
        } header: { Text("Connector activity") } footer: {
            Text("Checks include retries.")
        }
    }
}
