import SwiftUI

struct History: View {
    @Environment(Model.self) private var model

    var body: some View {
        Group {
            if let chat = model.server {
                ActivityFeed(chat: chat).id(chat.account.id)
            } else {
                ContentUnavailableView("Connect to See Activity", systemImage: "server.rack")
            }
        }
        .navigationTitle("Activity")
        .activityPages(model.server)
    }
}

enum ActivityPage: Hashable {
    case updates, usage, decisions
}

extension View {
    /// Whatever opens a page that has links by value must do so by value too. SwiftUI puts a page opened with
    /// `NavigationLink { … }` on top of every page opened by value, so the inner page would end up below it.
    func activityPages(_ chat: ServerChat?) -> some View {
        navigationDestination(for: ActivityPage.self) { page in
            if let chat {
                Group {
                    switch page {
                    case .updates: UpdatesView(chat: chat)
                    case .usage: UsageDashboard(chat: chat)
                    case .decisions: DecisionLab(chat: chat)
                    }
                }
                .paneDestination()
            }
        }
    }
}

private enum ActivityFilter: String, CaseIterable {
    case all = "All", background = "Background", decisions = "Decisions", issues = "Failures"

    func matches(_ event: ActivityEvent) -> Bool {
        switch self {
        case .all: true
        case .background: event.runsInBackground
        case .decisions: event.asksOwner
        case .issues: ["failed", "unknown", "expired"].contains(event.state)
        }
    }
}

private struct ActivityFeed: View {
    let chat: ServerChat
    @Environment(\.scenePhase) private var phase
    @State private var snapshot: ActivitySnapshot?
    @State private var failed = false
    @State private var retry = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var compact: Bool { sizeClass == .compact }
    #else
    private let compact = false
    #endif
    @State private var filter = ActivityFilter.all
    @State private var expanded: String?

    private var outdated: Bool { failed || chat.readProblem != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if outdated { warning }
                if let workspace = chat.workspace {
                    let count = UpdatesView.count(workspace)
                    link(to: .updates, "Updates", note: count == 0 ? "" : "\(count) from your topics", icon: "newspaper").onCard()
                    AutomationCenter(chat: chat, workspace: workspace).onCard()
                }
                if let snapshot {
                    ActivitySummary(chat: chat, data: snapshot, current: !outdated)
                        .labeledContentStyle(DetailFieldStyle()).onCard()
                    VStack(alignment: .leading, spacing: 10) {
                        link(to: .usage, "Usage & Cost", icon: "chart.bar.xaxis")
                        Divider()
                        link(to: .decisions, "Decision Lab", icon: "slider.horizontal.3")
                        ActivityDetails(data: snapshot)
                    }
                    .labeledContentStyle(DetailFieldStyle())
                    .onCard()
                    if !snapshot.items.isEmpty {
                        TabsOrMenu(title: "Show activity", selection: $filter,
                                   options: ActivityFilter.allCases.map { ($0, $0.rawValue) }, menuOnly: compact)
                    }
                    // Keep the picker outside the changing collection.
                    LazyVStack(alignment: .leading, spacing: 8) { timeline(snapshot) }
                        .onCard()
                        .id(filter)
                        .transaction { $0.animation = nil }
                } else if !outdated {
                    ProgressView("Loading activity…").frame(maxWidth: .infinity).padding()
                }
            }
            .padding(16)
            .frame(maxWidth: 656)
            .frame(maxWidth: .infinity)
        }
        .background(Color.panel.ignoresSafeArea())
        .disclosureGroupStyle(RowDisclosure())
        .onChange(of: filter) { expanded = nil }
        // A new revision of the workspace reads again right away.
        .task(id: "\(chat.workspace?.version ?? -1)-\(chat.live)-\(phase == .active)-\(retry)") {
            if phase == .active { await keepReading() }
        }
    }

    /// The timer also catches a new day on the server or a change of quiet hours, which edit nothing.
    private func keepReading() async {
        while !Task.isCancelled {
            do {
                let result = try await chat.api.activity()
                try Task.checkCancellation()
                snapshot = result
                failed = false
            } catch {
                if Task.isCancelled { return }
                failed = true
            }
            do { try await Task.sleep(for: .seconds(failed ? 15 : 60)) } catch { return }
        }
    }

    private var warning: some View {
        let text = Label(snapshot == nil ? "Activity unavailable" : "Activity may be out of date", systemImage: "exclamationmark.triangle")
        let button = Button("Try Again") { retry += 1 }
            .buttonStyle(.bordered)
            #if os(iOS)
            .controlSize(.large)
            #endif
        return AdaptivePair(stacked: 8) { text } trailing: { button }
            .fixedSize(horizontal: false, vertical: true)
    }

    private func link(to page: ActivityPage, _ title: String, note: String = "", icon: String) -> some View {
        NavigationLink(value: page) { ProjectRow(title: title, note: note, icon: icon) }.buttonStyle(.plain)
    }

    @ViewBuilder private func timeline(_ snapshot: ActivitySnapshot) -> some View {
        let items = snapshot.items.filter(filter.matches)
        let running = items.filter { $0.state == "running" }
        let days = Dictionary(grouping: items.filter { $0.state != "running" }) { Calendar.current.startOfDay(for: $0.startedAt) }
        if items.isEmpty {
            let empty = snapshot.items.isEmpty
            ContentUnavailableView(empty ? "No Activity Yet" : "No Matching Activity",
                                   systemImage: "waveform.path.ecg",
                                   description: empty ? nil : Text("Try a different filter."))
        }
        if !running.isEmpty {
            Text("In progress").font(.headline).accessibilityAddTraits(.isHeader)
            rows(running)
        }
        ForEach(days.sorted { $0.key > $1.key }, id: \.key) { day, events in
            Text(day, format: .dateTime.weekday(.wide).month().day().year())
                .font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
            rows(events)
        }
        if snapshot.items.count == 100 {
            Text("Only the latest 100 events.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func rows(_ events: [ActivityEvent]) -> some View {
        ForEach(events) { event in
            ActivityRow(event: event, chat: chat, expanded: $expanded)
                .overlay(alignment: .bottom) { Divider() }
        }
    }
}

private struct AutomationCenter: View {
    let chat: ServerChat
    let workspace: ChatWorkspace

    var body: some View {
        let plans = workspace.briefPlans ?? []
        let paused = workspace.paused == true
        VStack(alignment: .leading, spacing: 14) {
            ForEach(workspace.activeBriefs ?? []) { brief in
                ProjectRow(title: brief.kind == "morning" ? "Preparing the morning brief" : "Preparing a meeting brief",
                           note: chat.topicTitle(brief.topicId), icon: "calendar", showsDisclosure: false)
            }
            if !plans.isEmpty {
                DisclosureGroup("Briefs · \(plans.count)") {
                    ForEach(plans) { BriefPlanRow(chat: chat, plan: $0) }
                }
            }
            Button(paused ? "Resume background work" : "Pause background work") {
                Task { await chat.perform(paused ? "resume" : "pause") }
            }
            .disabled(chat.changingWork)
        }
    }
}
