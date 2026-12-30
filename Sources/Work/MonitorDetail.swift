import Charts
import SwiftUI

struct MonitorDetail: View {
    let chat: ServerChat
    let id: String
    var place = DetailPlace.sheet
    @State private var stopping: WebMonitor?
    @State private var failure = false

    private var item: WebMonitor? { chat.workspace?.monitors?.first { $0.id == id } }
    private var hold: Bool { chat.reviewsPaused }

    var body: some View {
        ProjectSheet(title: "Web Monitor", preferredHeight: 212, place: place) { scroll in
            if let item {
                details(item, scroll: scroll)
            } else {
                ContentUnavailableView("Monitor unavailable", systemImage: "binoculars",
                                       description: Text(chat.readProblem == nil
                                           ? "Open Tasks to see your current monitors."
                                           : chat.waiting("Reconnect to see your monitors.")))
            }
        } actions: {
            if let item, item.live {
                controls(item)
                    .disabled(chat.locked)
            }
        }
        .confirmationDialog("Stop checking \(stopping?.title ?? "this monitor")?",
                            isPresented: $stopping.isPresent(),
                            titleVisibility: .visible, presenting: stopping) { item in
            Button("Stop Monitor", role: .destructive) { update(item, "stop_monitor") }
        } message: { _ in
            Text("Monitoring will stop. You can still review recent checks.")
        }
    }

    private func details(_ m: WebMonitor, scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Label(m.status == "active" && hold ? "Background research paused" : m.label,
                      systemImage: m.status == "met" ? "checkmark.circle.fill" : m.running ? "arrow.clockwise" : "binoculars")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Text(verbatim: m.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if m.title != m.detail {
                    Text(verbatim: m.detail).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            if chat.readProblem != nil {
                Label(chat.waiting(m.live ? "Reconnect to see the latest readings and change this monitor."
                                   : "Reconnect to see the latest readings."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            } else if failure {
                Label(m.live ? "Couldn’t update this. Check the details and try again." :
                    "This monitor has already ended.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
            if m.status == "paused" && hold {
                Text(chat.workspace?.paused == true
                     ? "Resume background work before resuming this monitor."
                     : "Choose Balanced or Proactive in Your Day to resume this monitor.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            reading(m).itemCard(place)
            if place == .overChat { Divider() }
            VStack(alignment: .leading, spacing: 10) {
                if m.live && m.status == "active" && !m.running && !hold {
                    if let next = m.dueAt, next < m.endsAt {
                        ProjectField("Next check", next <= .now ? "When a check is available" : date(next))
                    } else {
                        ProjectField("Next check", "No more scheduled checks")
                    }
                }
                ProjectDisclosure(scroll: scroll) {
                    VStack(alignment: .leading, spacing: 10) {
                        ProjectField("Topic", chat.topicTitle(m.topicId))
                        if m.live {
                            ProjectField("Ends", date(m.endsAt))
                            ProjectField("Alerts", m.policy)
                        }
                        if let task = chat.workspace?.tasks.first(where: { $0.id == m.taskId }) {
                            ProjectField("Linked task", task.title)
                        }
                    }.padding(.top, 10)
                } label: { Text("Monitor Details") }
            }
            if let history = m.history, !history.isEmpty {
                ProjectDisclosure(scroll: scroll) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(history) { row in
                            if row.id != history.first?.id { Divider() }
                            VStack(alignment: .leading, spacing: 4) {
                                VStack(alignment: .leading, spacing: 4) {
                                    ProjectField(date(row.at), m.formatted(row.value))
                                        .monospacedDigit()
                                    if row.matched {
                                        Label("Matched", systemImage: "checkmark.circle.fill")
                                            .font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                                if let summary = row.summary?.nonEmpty {
                                    Text(verbatim: summary).font(.callout).foregroundStyle(.secondary)
                                }
                                if let source = row.source { reference(source) }
                            }
                        }
                    }
                    .padding(.top, 12)
                } label: { Text("Recent Checks (\(history.count))") }
            }
        }
    }

    private func reading(_ m: WebMonitor) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if m.unverified {
                Label("Latest check unverified", systemImage: "questionmark.circle").font(.headline)
                if let date = m.checked {
                    Text("No comparable result on \(self.date(date)).")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if let value = m.value, !value.isEmpty {
                let stamp = m.lastVerified?.at ?? (m.unverified ? nil : m.checked)
                let result = VStack(alignment: .leading, spacing: 3) {
                    if m.unverified { Text("Last verified reading").font(.subheadline).foregroundStyle(.secondary) }
                    Text(verbatim: m.formatted(value))
                        .font(m.numeric ? .largeTitle.weight(.semibold) : .title2.weight(.semibold))
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                    if let stamp {
                        Text(date(stamp)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                if let source = m.lastVerified?.source {
                    AdaptivePair(spacing: 12, stacked: 4) { result } trailing: { reference(source) }
                } else {
                    result
                }
            } else if !m.unverified {
                Label(m.running ? "Looking for the first result" : "No readings yet", systemImage: "clock")
                    .font(.headline)
            }
            let points = m.points
            let threshold = Double(m.threshold ?? "")
            let showsTrend = points.count > 1 && threshold?.isFinite == true
            HStack(spacing: 8) {
                if showsTrend {
                    DashedKey().stroke(.secondary, style: .init(lineWidth: 1.5, dash: [4, 3]))
                        .frame(width: 21, height: 2).accessibilityHidden(true)
                }
                Text("\(Text("Target").foregroundStyle(.secondary))  \(Text(verbatim: m.condition).fontWeight(.medium))")
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.callout)
            .accessibilityElement(children: .combine)
            if showsTrend, let threshold {
                MonitorTrend(points: points, target: threshold, condition: m.condition)
            }
        }
    }

    private func date(_ date: Date) -> String {
        date.formatted(.dateTime.day().month().year().hour().minute())
    }

    @ViewBuilder private func reference(_ source: String) -> some View {
        if let url = URL.externalHTTPS(source), let host = url.host() {
            Link(destination: url) {
                Label(host, systemImage: "arrow.up.right.square")
                    .lineLimit(nil).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: ProjectRow.minimumHeight, alignment: .leading)
            }
            .help(source)
            .accessibilityLabel("Open source on \(host)")
        }
    }

    @ViewBuilder private func controls(_ m: WebMonitor) -> some View {
        if m.status == "active" {
            Button("Check Now", systemImage: "arrow.clockwise") { update(m, "check_monitor") }
                .disabled(hold || m.running)
                .accessibilityHint("Uses a scheduled check")
                .help("Use a scheduled check now")
        } else {
            Button("Resume", systemImage: "play") { update(m, "resume_monitor") }.disabled(hold)
        }
        #if os(macOS)
        if m.status == "active" { Button("Pause", systemImage: "pause") { update(m, "pause_monitor") } }
        Button("Stop…", role: .destructive) { stopping = m }
        #else
        Menu("Monitor Actions", systemImage: "ellipsis") {
            if m.status == "active" {
                Button("Pause Monitor", systemImage: "pause") { update(m, "pause_monitor") }
            }
            Button("Stop Monitor…", systemImage: "stop", role: .destructive) { stopping = m }
        }
        #endif
    }

    private func update(_ item: WebMonitor, _ action: String) {
        Task { failure = await chat.perform(action, target: item.id, rev: item.rev) == nil }
    }
}

private struct DashedKey: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

private struct MonitorTrend: View {
    let points: [WebMonitor.Point]
    let target: Double
    let condition: String
    @Environment(\.dynamicTypeSize) private var size

    private var bounds: ClosedRange<Double> {
        let values = points.map(\.amount) + [target]
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        let inset = max((high - low) * 0.12, high * 0.004, 0.0001)
        return (low - inset)...(high + inset)
    }

    var body: some View {
        Chart {
            RuleMark(y: .value("Target", target))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .foregroundStyle(Color.secondary)
                .accessibilityLabel("Target")
                .accessibilityValue(condition)
            ForEach(points) { row in
                LineMark(x: .value("Date", row.at), y: .value("Value", row.amount),
                         series: .value("Readings", row.segment))
                    .symbol(.circle)
                    .symbolSize(row.id == points.last?.id ? 44 : 20)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel(row.at.dayAndTime)
                    .accessibilityValue(row.formatted)
            }
        }
        .chartYScale(domain: bounds)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: size.isAccessibilitySize ? 2 : nil)) { _ in
                AxisValueLabel()
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: size.isAccessibilitySize ? 3 : 4)) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartXScale(range: .plotDimension(padding: 6))
        .frame(height: size.isAccessibilitySize ? 175 : 136)
        .padding(.top, 6)
        .accessibilityLabel("Recent verified readings")
    }
}
