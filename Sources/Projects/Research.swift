import SwiftUI

/// The sources are standalone HTTPS lines of the delivery, shown by their real host and never by a label from the response.
/// The text of a monitor has links like any other message.
struct ResearchReply: View {
    let chat: ServerChat
    let row: ServerMessage
    let report: ScheduleLink
    var tail = false
    @Environment(Model.self) private var model

    #if os(iOS)
    private let actionHeight: CGFloat = 44
    #else
    private let actionHeight: CGFloat = 22
    #endif

    var body: some View {
        let content = ResearchContent(row.body)
        let sources = content.citations
        let text = content.text
        VStack(alignment: .leading, spacing: 6) {
            if report.kind == "research" {
                let sites = sources.compactMap { $0.host()?.replacing(/^www\./, with: "") }
                SessionEntry(title: report.detail, about: sites.isEmpty ? "Research" : (sites.count == 1 ? "1 source" : "\(sites.count) sources") + " · " + sites.prefix(3).joined(separator: ", "),
                             summary: text.opening, tail: tail && (row.documents ?? []).isEmpty && ratings.isEmpty, open: openDetails) { EmptyView() }
            } else {
                Button { openDetails() } label: {
                    HStack(spacing: 5) {
                        Label("Monitor update", systemImage: report.symbol)
                        Image(systemName: "chevron.forward").font(.caption2).accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: actionHeight).contentShape(.rect)
                }.buttonStyle(.plain).foregroundStyle(.secondary).help("View check details")
                if !text.isEmpty {
                    DocumentBody(source: text, inChat: true, links: .open).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !sources.isEmpty, report.kind != "research" {
                DisclosureGroup {
                    ForEach(sources.enumerated(), id: \.offset) { index, url in
                        Link(destination: url) {
                            Label(url.host() ?? url.absoluteString, systemImage: "arrow.up.right.square")
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: actionHeight, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .multilineTextAlignment(.leading)
                        .help(url.absoluteString)
                        .accessibilityLabel("Source \(index + 1), \(url.host() ?? url.absoluteString)")
                    }
                } label: {
                    Text(sources.count == 1 ? "1 source" : "\(sources.count) sources").fontWeight(.medium)
                        .frame(minHeight: actionHeight)
                }.font(.callout)
            }
            if !(row.documents ?? []).isEmpty || ratings.count > 0 {
                if report.kind != "research" { Divider() }
                AdaptiveRow(spacing: 16, stacked: 10) { controls }
            }
        }
    }

    private func openDetails() {
        model.openBeside(report.kind == "monitor" ? .monitor(report.id) : .research(report))
    }

    private var ratings: [ResearchRating] {
        chat.workspace?.researchRatings?.filter { $0.messageId == row.id } ?? []
    }

    @ViewBuilder private var controls: some View {
        ForEach(row.documents ?? []) { doc in
            Button { model.openBeside(.document(doc)) } label: {
                Label(row.documents?.count == 1 ? "Open report" : doc.title, systemImage: "doc.text")
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: actionHeight).contentShape(.rect)
            }
            .font(.callout).buttonStyle(.borderless).help(doc.title)
        }
        ForEach(ratings) { item in
            ResearchFeedback(chat: chat, result: item, showTitle: ratings.count > 1)
        }
    }
}

/// Research brings its own bubble. A monitor's update is a plain message.
struct ReportBubble: ViewModifier {
    let on, tail: Bool
    func body(content: Content) -> some View { if on { content.assistantBubble(tail: tail) } else { content } }
}

extension ScheduleLink {
    var researchKey: String { id + "/" + (when?.description ?? outcome) }
}

struct ResearchRow: View {
    let chat: ServerChat
    let link: ScheduleLink
    var showTopic = false
    let open: () -> Void

    private var status: (String, String, Color) {
        switch link.outcome {
        case "running": ("In progress", "globe", .accentColor)
        case "delivered": ("Done", "checkmark.circle.fill", .green)
        case "deferred": ("Done · View findings", "checkmark.circle.fill", .green)
        case "failed": ("Failed", "exclamationmark.circle", .orange)
        default: (link.status, "clock", .secondary)
        }
    }

    var body: some View {
        let report = chat.researchRun(link)?.documentId
        let title = chat.workspace?.documents?.first { $0.id == report }?.title ?? link.detail
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: status.1).foregroundStyle(status.2).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).font(.body.weight(.medium)).lineLimit(3)
                    Text(verbatim: showTopic ? chat.topicTitle(link.topicId) + " · " + status.0 : status.0)
                        .font(.caption).foregroundStyle(.secondary)
                    if chat.researchQuestion(link) != nil {
                        Label("Waiting for input", systemImage: "hand.raised.fill")
                            .font(.caption.weight(.medium)).foregroundStyle(.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 5)
            .rowTapTarget()
        }
        .buttonStyle(.plain).help(link.detail)
    }
}

struct ResearchDetail: View {
    let chat: ServerChat
    let link: ScheduleLink
    var place = DetailPlace.sheet
    @Environment(Model.self) private var model
    @State private var retryRun: ScheduleActivity?
    @State private var pendingQuestion: Prompt?
    @State private var report: SavedDocument?
    @State private var editing: WorkSchedule?
    @State private var stopping: WorkSchedule?
    @State private var selectedTask: WorkTask?

    /// The schedule, for as long as it can still run.
    private var active: WorkSchedule? { chat.workspace?.schedules?.first { $0.id == link.id && $0.topicId == link.topicId } }

    var body: some View {
        let current = link.resolved(in: chat.workspace)
        let run = chat.researchRun(current)
        ProjectSheet(title: "Research", width: 520, preferredHeight: 420, place: place) { scroll in
            VStack(alignment: .leading, spacing: 18) {
                heading(current, finished: current.outcome == "delivered" || run?.findings != nil).itemCard(place)
                if let run, run.outcome == "failed", active == nil { failure(run) }
                if let question = chat.researchQuestion(current) {
                    Button { pendingQuestion = question } label: {
                        ProjectRow(title: "Waiting for input", note: question.title, icon: "hand.raised.fill", warning: true)
                    }
                    .buttonStyle(.plain)
                }
                // The conversation has only the opening of this.
                if let body = chat.researchMessage(link)?.body {
                    findings(body).frame(maxWidth: .infinity, alignment: .leading).itemCard(place)
                }
                if let body = run?.findings, current.outcome == "deferred" {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Saved for your next brief", systemImage: "moon").font(.callout).foregroundStyle(.secondary)
                        findings(body)
                    }
                } else if let id = run?.documentId, let saved = chat.workspace?.documents?.first(where: { $0.id == id && $0.topicId == link.topicId }) {
                    Button("Open report", systemImage: "doc.text") { report = saved }
                }
                if let active { progress(active, scroll: scroll) }
                if let queries = current.searchQueries, !queries.isEmpty { searches(queries).itemCard(place) }
                let sources = chat.researchCitations(for: current)
                if !sources.isEmpty { cited(sources).itemCard(place) }
                visited(current.visitedSites ?? []).itemCard(place)
            }
        } actions: {
            if let active {
                if let task = chat.workspace?.tasks.first(where: { $0.plan?.scheduleId == link.id }) {
                    Button("View Task Plan") { selectedTask = task }
                } else if !active.running && active.managed != true {
                    Button("Edit…") { editing = active }.disabled(chat.locked)
                }
                Button(active.running ? "Stop Research…" : "Cancel Research…", role: .destructive) { stopping = active }
                    .disabled(chat.locked)
            }
        }
        .sheet(item: $pendingQuestion) { PromptPage(chat: chat, id: $0.id, place: .sheet) }
        .sheet(item: $report) { DocumentReader(chat: chat, item: $0) }
        .sheet(item: $editing) { ScheduleEditor(chat: chat, item: $0) }
        .sheet(item: $selectedTask) { TaskSheet(chat: chat, id: $0.id) }
        .confirmationDialog(stopping?.running == true ? "Stop this research?" : "Cancel this research?",
                            isPresented: $stopping.isPresent(), titleVisibility: .visible, presenting: stopping) { item in
            Button(item.running ? "Stop Research" : "Cancel Research", role: .destructive) {
                Task { await chat.perform("cancel_schedule", target: item.id, rev: item.rev) }
            }
            Button("Keep Research", role: .cancel) {}
        } message: { item in
            Text(item.running ? "Pip stops checking. Earlier reports stay." : "Pip won’t start this scheduled check.")
        }
    }

    private func heading(_ current: ScheduleLink, finished: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                let running = current.outcome == "running"
                Text(running ? "Researching…" : finished ? "Research complete" : current.status)
                    .font(.headline).accessibilityAddTraits(.isHeader)
                if running { ProgressView().controlSize(.small).accessibilityHidden(true) }
            }
            Text(verbatim: chat.topicTitle(link.topicId)).font(.callout).foregroundStyle(.secondary)
            Text(verbatim: current.detail).textSelection(.enabled)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func failure(_ run: ScheduleActivity) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(run.failureTitle, systemImage: "exclamationmark.circle")
            if let count = run.totalParts, count > 0 { Text("\(run.completedParts ?? 0) of \(count) checks saved") }
            if let count = run.retries { Text("Automatic retries · \(count)") }
            if run.retryRev != nil && !model.readOnly {
                Button("Retry research", systemImage: "arrow.clockwise") { retryRun = run }
                    .disabled(chat.changingWork)
                    .confirmationDialog("Retry this research? This can use model quota.", isPresented: $retryRun.isPresent(), presenting: retryRun) { saved in
                        Button("Retry research") {
                            Task { await chat.perform("retry_research", target: saved.id, rev: saved.retryRev) }
                        }
                    }
            }
            if let problem = chat.workProblem { Text(problem.localizedDescription).foregroundStyle(.red) }
        }
        .font(.callout)
    }

    private func findings(_ body: String) -> some View {
        DocumentBody(source: ResearchContent(body).text, inChat: true).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func progress(_ active: WorkSchedule, scroll: ScrollViewProxy) -> some View {
        if !active.running, let date = active.dueAt {
            Label(date.dayAndTime, systemImage: "calendar").font(.callout).foregroundStyle(.secondary)
        }
        if let parts = active.parts, !parts.isEmpty {
            let done = active.finishedParts ?? 0
            ProjectDisclosure(scroll: scroll) {
                ForEach(parts.enumerated(), id: \.offset) { _, part in
                    Text(verbatim: part).font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                }
            } label: {
                Text(done == parts.count ? "Combining findings…" : "\(done) of \(parts.count) checks complete")
                    .font(.callout.weight(.medium)).monospacedDigit()
            }
            .itemCard(place)
        }
        if let stop = active.stopWhen?.nonEmpty { Text(verbatim: stop).font(.callout).foregroundStyle(.secondary) }
        if let error = chat.workProblem ?? chat.readProblem {
            Label(error.localizedDescription, systemImage: "exclamationmark.circle")
                .font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func searches(_ queries: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Search queries").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(queries, id: \.self) { query in
                Label {
                    Text(verbatim: query).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                }
            }
        }
    }

    private func cited(_ sources: [URL]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Cited sources").font(.headline).accessibilityAddTraits(.isHeader).padding(.bottom, 4)
            ForEach(sources, id: \.self) { url in
                if url != sources.first { Divider() }
                CitedSource(url: url, repeated: sources.contains { $0 != url && $0.host() == url.host() && $0.path() == url.path() })
            }
        }
    }

    private func visited(_ sites: [String]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Sites visited").font(.headline).accessibilityAddTraits(.isHeader)
            if sites.isEmpty {
                Text(active != nil ? "Sites appear here as Pip opens pages." : "Pip used search results without opening the pages.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(sites, id: \.self) { Text(verbatim: $0).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                Text("Only sites reported by the research tool are shown.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct CitedSource: View {
    let url: URL
    /// Another source has the same page, so only the complete address tells them apart.
    let repeated: Bool

    var body: some View {
        let path = url.path(percentEncoded: false)
        Link(destination: url) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: url.host() ?? url.absoluteString).fontWeight(.medium)
                    Group {
                        if repeated {
                            Text(verbatim: url.absoluteString)
                        } else if !path.isEmpty && path != "/" {
                            Text(verbatim: path).lineLimit(2).truncationMode(.middle)
                        }
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right").font(.callout).foregroundStyle(.tint).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 8)
            #if os(iOS)
            .frame(minHeight: 44)
            #endif
            .contentShape(.rect)
        }
        .buttonStyle(.plain).help(url.absoluteString)
    }
}

private extension ScheduleActivity {
    var failureTitle: String {
        switch failure {
        case "busy", "overloaded": "The AI service was busy."
        case "timeout": "The AI service took too long."
        case "commit_failed": "The result couldn’t be saved."
        case "permissions": "Check the permissions for scheduled reads in Connectors."
        case "interrupted": "The run was interrupted."
        default: "The AI service didn’t return a usable result."
        }
    }
}
