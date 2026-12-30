import SwiftUI

/// Results and changes worth reading, but not waiting for anyone. Opened from Activity.
struct UpdatesView: View {
    @Environment(Model.self) private var model
    let chat: ServerChat
    @State private var today: DayPlan?
    @State private var showProgress = false

    private var work: ChatWorkspace? { chat.workspace }

    /// How many entries the page has, for the row that opens it. Progress is only known once it loads.
    static func count(_ work: ChatWorkspace) -> Int {
        reports(work).count + reviews(work).count + (work.opportunities ?? []).count + (work.highlights ?? []).count
    }

    private static func reviews(_ work: ChatWorkspace) -> [ProjectReview] {
        (work.reviews ?? []).filter { (!$0.findings.isEmpty || $0.preparation != nil) && !$0.dismissed && !$0.stale }
    }

    private static func reports(_ work: ChatWorkspace) -> [MatterReport] {
        var seen = Set<String>()
        return (work.reports ?? []).filter { report in
            guard !report.duplicate, report.at > .now.addingTimeInterval(-86400),
                  let node = work.matterNodes?.first(where: { $0.id == report.issue }) else { return false }
            return seen.insert(node.cluster).inserted
        }
    }

    var body: some View {
        WorkList {
            if let work {
                worthKnowing(work)
                handled(work)
                if Self.count(work) == 0 && today?.brief?.changes.isEmpty != false && today?.brief?.finished.isEmpty != false {
                    Section {
                        ContentUnavailableView("No updates", systemImage: "tray")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .navigationTitle("Updates").inlineTitle()
        .task(id: work?.version) { today = try? await chat.api.today() }
    }

    @ViewBuilder private func worthKnowing(_ work: ChatWorkspace) -> some View {
        let news = Self.reports(work)
        let suggestions = work.opportunities ?? []
        let changed = Self.reviews(work).filter { !$0.findings.isEmpty }
        let changes = today?.brief?.changes ?? []
        let finished = today?.brief?.finished ?? []
        let updates = (work.highlights ?? []).filter { !["morning", "evening", "research"].contains($0.kind) }
        if !news.isEmpty || !suggestions.isEmpty || !changed.isEmpty || !updates.isEmpty || !changes.isEmpty || !finished.isEmpty {
            Section("Worth knowing") {
                ForEach(news.prefix(5)) { report in
                    if let node = work.matterNodes?.first(where: { $0.id == report.issue }) {
                        DisclosureGroup(node.title + " · " + report.phase.capitalized) {
                            Text(report.summary).textSelection(.enabled)
                            Text(node.source).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(changed) { ProjectReviewButton(chat: chat, topicID: $0.topicId, showTopic: true) }
                ForEach(suggestions) { OpportunityRow(chat: chat, item: $0, showTopic: true) }
                if !changes.isEmpty || !finished.isEmpty {
                    let summary = [
                        changes.isEmpty ? nil : "\(changes.count) updated",
                        finished.isEmpty ? nil : "\(finished.count) completed"
                    ].compactMap { $0 }.joined(separator: " · ")
                    Button { showProgress.toggle() } label: {
                        HStack {
                            ProjectRow(title: "Recent progress", note: summary, icon: "clock.arrow.circlepath", showsDisclosure: false)
                            Image(systemName: showProgress ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(showProgress ? "Expanded" : "Collapsed")
                    if showProgress {
                        DigestRows(rows: changes, icon: "doc.text")
                        DigestRows(rows: finished, icon: "checkmark.circle")
                    }
                }
                updateRows(updates)
            }
        }
    }

    @ViewBuilder private func updateRows(_ items: [Highlight]) -> some View {
        ForEach(items.prefix(3)) { InboxUpdate(chat: chat, item: $0) }
        if items.count > 3 {
            DisclosureGroup("Earlier updates (\(items.count - 3))") {
                ForEach(items.dropFirst(3)) { InboxUpdate(chat: chat, item: $0) }
            }
        }
    }

    @ViewBuilder private func handled(_ work: ChatWorkspace) -> some View {
        let ready = Self.reviews(work).filter { $0.findings.isEmpty && $0.preparation != nil }
        let results = (work.highlights ?? []).filter { ["morning", "evening", "research"].contains($0.kind) }
        if !ready.isEmpty || !results.isEmpty {
            Section("Handled by " + model.name) {
                ForEach(ready) { ProjectReviewButton(chat: chat, topicID: $0.topicId, showTopic: true) }
                updateRows(results)
            }
        }
    }
}

/// Lines of the day's digest.
struct DigestRows: View {
    let rows: [String]
    let icon: String

    var body: some View {
        ForEach(rows.enumerated(), id: \.offset) { _, text in
            Label {
                Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: icon).foregroundStyle(.secondary)
            }
            .padding(.vertical, 3)
        }
    }
}

struct OpportunityRow: View {
    @Environment(Model.self) private var model
    let chat: ServerChat
    let item: Opportunity
    var showTopic = false
    @State private var comparing = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showTopic { link(item.topicId, icon: "bubble.left") }
            if let at = item.observed {
                Text("\(item.reason ?? "Project comparison") · \(at.dayAndTime)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(verbatim: item.title).font(.headline).fixedSize(horizontal: false, vertical: true)
            Text(verbatim: item.detail).fixedSize(horizontal: false, vertical: true)
            Text(verbatim: item.evidence).font(.callout).foregroundStyle(.secondary)
            if let impact = item.impact {
                DisclosureGroup("Estimated impact") { ImpactSummary(impact: impact).padding(.top, 6) }
            }
            if let alternatives = item.alternatives, !alternatives.isEmpty {
                Text("Other options · " + alternatives.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
            }
            if let related = item.relatedTopic { link(related, icon: "link") }
            SourceLink(item.source).buttonStyle(.borderless)
            AdaptiveRow(spacing: 14, stacked: 6) { actions }.padding(.top, 3)
            if failed { FormIssue("The offer may have changed. Try again.") }
        }
        .padding(.vertical, 7)
        .sheet(isPresented: $comparing) {
            if item.kind == "monitor" { MonitorDetail(chat: chat, id: item.id) }
            else if item.kind == "scenario" { ScenarioDetail(chat: chat, id: item.id) }
            else { ShortlistDetail(chat: chat, id: item.id) }
        }
    }

    @ViewBuilder private var actions: some View {
        Button(item.kind == "monitor" ? "View Monitor" : "Compare Options") { comparing = true }
            .buttonStyle(.bordered)
        Button("Dismiss") {
            Task {
                failed = await chat.perform("dismiss_opportunity", target: item.id, rev: item.rev) == nil
            }
        }
        .buttonStyle(.textRow)
        .accessibilityLabel("Dismiss \(item.title)")
        .disabled(model.readOnly || chat.locked)
        .help("Hide this recommendation until the offer changes")
    }

    private func link(_ topic: String, icon: String) -> some View {
        Button(chat.topicTitle(topic), systemImage: icon) {
            model.showingAdvanced = false
            model.open(conversation: topic)
        }
        .buttonStyle(.textRow).font(.callout)
    }
}

struct InboxUpdate: View {
    @Environment(Model.self) private var model
    let chat: ServerChat
    let item: Highlight
    var onOpen: (() -> Void)?
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                onOpen?()
                model.showingAdvanced = false
                model.open(conversation: item.topicId)
                if let seq = item.seq { chat.messageTarget = MessageAnchor(id: item.id, seq: seq) }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
                    AdaptivePair(alignment: .firstTextBaseline, spacing: 6, stacked: 3) {
                        Text(verbatim: heading).font(.headline)
                    } trailing: {
                        Text(item.date, format: .relative(presentation: .named)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.forward").font(.caption.weight(.medium))
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .rowTapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the original message.")
            Group {
                let content = item.kind == "meeting" ? item.body.components(separatedBy: "\n\nJoin · ").first ?? item.body : item.body
                let expandable = content.count > 130 || content.components(separatedBy: "\n").count > 3
                if expanded || !expandable {
                    DocumentBody(source: content, inChat: true)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text((try? AttributedString(markdown: content, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(content))
                        .lineLimit(3).textSelection(.enabled)
                        .environment(\.openURL, OpenURLAction { _ in .discarded })
                }
                if expandable {
                    Button(expanded ? "Show less" : "Show more") { expanded.toggle() }
                        .buttonStyle(.textRow)
                        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                }
                if let url = item.meetingURL {
                    Link(destination: url) {
                        Label("Join Google Meet", systemImage: "video")
                            .multilineTextAlignment(.leading)
                            .rowTapTarget()
                    }.buttonStyle(.borderless)
                }
                ForEach(chat.workspace?.notifications?.filter { $0.messageId == item.id } ?? []) { rule in
                    NotificationFeedback(chat: chat, rule: rule)
                }
            }
        }.padding(.vertical, 6)
    }

    private var heading: String {
        let project = chat.topicTitle(item.topicId)
        switch item.kind {
        case "morning": return "Morning brief"
        case "evening": return "Evening brief"
        case "custom": return "Brief · " + project
        case "meeting": return "Meeting · " + project
        case "research": return "Research · " + project
        case "reminder": return "Reminder · " + project
        default: return project
        }
    }

    private var symbol: String {
        switch item.kind {
        case "morning": "sunrise"
        case "evening": "moon.stars"
        case "meeting": "person.2"
        case "research": "magnifyingglass"
        case "reminder": "bell"
        default: "bubble.left"
        }
    }
}
