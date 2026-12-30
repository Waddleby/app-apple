import SwiftUI

struct RecordButton: View {
    let chat: ServerChat
    let link: RecordLink
    var compact = false
    @State private var open = false

    var body: some View {
        if compact {
            Button("View source and changes", systemImage: "doc.text.magnifyingglass") { open = true }
                .buttonStyle(.textRow).font(.callout)
                .multilineTextAlignment(.leading)
                .accessibilityValue(Text(verbatim: link.title))
                .sheet(isPresented: $open) { RecordDetail(chat: chat, id: link.id) }
        } else {
            Button { open = true } label: {
                ProjectRow(title: link.title, note: "Source and project changes", icon: "doc.text.magnifyingglass")
                    .padding(10)
                    .background(.quaternary.opacity(0.55), in: .rect(cornerRadius: 16))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $open) { RecordDetail(chat: chat, id: link.id) }
        }
    }
}

extension RecordedFacts.Deadline {
    var label: String {
        switch kind {
        case "cancellation": "Cancel by"
        case "payment": "Payment due"
        case "renewal": "Renewal"
        case "check_in": "Check in"
        case "follow_up": "Follow up"
        default: kind
        }
    }
}

struct RecordDetail: View {
    let chat: ServerChat
    let id: String
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var item: ProjectRecord?
    @State private var publicSearch: ProjectRecord?
    @State private var creating: ProjectRecord?
    @State private var projectName = ""
    @State private var monitor: RecordAlert?
    @State private var pendingUndo: ProjectRecord?
    @State private var previous: RecordLink?
    @State private var problem = false
    @State private var failed = false
    @State private var reload = 0

    private var blocked: Bool { chat.locked || problem }

    var body: some View {
        ProjectSheet(title: "Project Update", width: 556, preferredHeight: 340) { scroll in
            if let item {
                VStack(alignment: .leading, spacing: 14) {
                    if failed || problem {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(problem ? "Couldn’t refresh this update." : "This may have worked. Check before you try again.",
                                  systemImage: "exclamationmark.triangle")
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Refresh") { failed = false; reload += 1 }
                                .buttonStyle(.bordered)
                        }
                    } else if let error = chat.readProblem {
                        Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                            .fixedSize(horizontal: false, vertical: true)
                    } else if chat.changingWork {
                        ProgressView("Updating…").controlSize(.small)
                    }
                    RecordSummary(chat: chat, item: item)
                    if let old = item.earlier, let prior = item.priorId {
                        Button("View earlier version", systemImage: "clock.arrow.circlepath") {
                            previous = RecordLink(id: prior, title: old.title)
                        }
                        .buttonStyle(.textRow)
                    }
                    if item.status == "current" {
                        followUps(item)
                    }
                    evidence(item, scroll: scroll)
                }
            } else if problem {
                ContentUnavailableView {
                    Label("Update unavailable", systemImage: "doc.questionmark")
                } description: {
                    Text(chat.readProblem?.localizedDescription ?? "Check your connection and try again.")
                } actions: {
                    Button("Try Again") { problem = false; reload += 1 }
                }
            } else {
                ProgressView("Loading update…").frame(maxWidth: .infinity, minHeight: 150)
            }
        } actions: {
            if let item {
                actions(item).disabled(blocked)
            }
        }
        .task(id: "\(chat.workspace?.version ?? 0)/\(reload)") {
            do {
                let page = try await chat.api.records(.detail, id: id)
                try Task.checkCancellation()
                item = page.items.first
                problem = item == nil
            } catch {
                if !Task.isCancelled { problem = true }
            }
        }
        .alert("New Project", isPresented: $creating.isPresent(), presenting: creating) { selected in
            TextField("Project name", text: $projectName)
            Button("Create") { submit("file_record", selected, name: projectName) }
                .disabled(projectName.trimmed.isEmpty || projectName.unicodeScalars.count > 100)
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $previous) { ref in RecordDetail(chat: chat, id: ref.id) }
        .sheet(item: $publicSearch) { value in PriceWatchForm(chat: chat, item: value) }
        .sheet(item: $monitor) { value in MonitorDetail(chat: chat, id: value.id) }
        .confirmationDialog("Undo this project update?", isPresented: $pendingUndo.isPresent(), titleVisibility: .visible,
                            presenting: pendingUndo) { current in
            Button("Undo Update") { submit("undo_record", current) }
        } message: { _ in
            Text("Brings back the earlier details. Your booking doesn’t change.")
        }
    }

    @ViewBuilder private func actions(_ value: ProjectRecord) -> some View {
        if value.status == "review" {
            Button(value.earlier == nil ? "Dismiss" : "Keep Previous") { submit("dismiss_record", value) }
            if value.topicId == chat.account.chatId {
                Menu("Choose Project") {
                    ForEach((chat.workspace?.topics ?? []).filter { !$0.archived }) { topic in
                        Button(topic.title) { submit("file_record", value, destination: topic.id) }
                    }
                    Divider()
                    Button("New Project…", systemImage: "plus") {
                        projectName = ""
                        creating = value
                    }
                }
            } else if value.stale == true {
                Button("Recalculate") { submit("refresh_record", value) }.buttonStyle(.borderedProminent)
            } else if value.needsCorrection != true {
                Button("Use Update") { submit("confirm_record", value) }.buttonStyle(.borderedProminent)
            }
        } else if value.canUndo == true {
            Button("Undo Update", systemImage: "arrow.uturn.backward") { pendingUndo = value }
        }
    }

    @ViewBuilder private func followUps(_ value: ProjectRecord) -> some View {
        if let alerts = value.alerts, !alerts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                Text("Follow-ups").font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(alerts) { alert in
                    if alert.kind == "alternative", chat.workspace?.monitors?.contains(where: { $0.id == alert.id }) == true {
                        Button { monitor = alert } label: {
                            ProjectRow(title: "Lower price", note: alert.status.capitalized, icon: "binoculars")
                        }.buttonStyle(.plain)
                    } else if let active = chat.workspace?.schedules?.first(where: { $0.id == alert.id }) {
                        ScheduleButton(chat: chat, link: active.link, inOverview: true)
                    } else {
                        ProjectField(alert.kind.capitalized.replacing("_", with: " "), alert.status.capitalized)
                    }
                }
                if canWatch(value, alerts) {
                    Button("Watch for a Lower Price…", systemImage: "binoculars") { publicSearch = value }
                        .buttonStyle(.textRow).disabled(blocked)
                }
            }
        }
    }

    private func canWatch(_ item: ProjectRecord, _ alerts: [RecordAlert]) -> Bool {
        item.current.refunded == nil && item.current.state != "noted" &&
        (Decimal(string: item.current.total ?? "") ?? 0) > 0 &&
        alerts.contains { $0.kind == "cancellation" && $0.cutoff > Date.now } &&
        !alerts.contains { $0.kind == "alternative" } && !chat.reviewsPaused
    }

    private func evidence(_ item: ProjectRecord, scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Label("Source", systemImage: "quote.opening").font(.headline).accessibilityAddTraits(.isHeader)
            if let file = item.file {
                AttachmentButton(chat: chat, file: file, inOverview: true)
            } else {
                Text("\(chat.topicTitle(item.origin)) · \(item.created.dayAndTime)")
                    .foregroundStyle(.secondary).font(.subheadline)
            }
            let quoteLayout = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            ForEach(Array((item.reading.quotes ?? []).enumerated()), id: \.offset) { i, text in
                quoteLayout {
                    if item.file?.kind == "pdf", item.pages.indices.contains(i) {
                        Text("p. \(item.pages[i])").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .fixedSize().accessibilityLabel("Page \(item.pages[i])")
                    }
                    Text(verbatim: text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let original = item.original, original != item.reading.quotes?.joined(separator: "\n") {
                ProjectDisclosure(scroll: scroll) {
                    Text(verbatim: original).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                } label: { Text("Original message") }
            }
        }
    }

    private func submit(_ action: String, _ value: ProjectRecord, destination: String? = nil, name: String? = nil) {
        Task {
            failed = await chat.perform(action, target: value.id, rev: value.rev, title: name, status: destination) == nil
            reload += 1
        }
    }
}

struct RecordSummary: View {
    let chat: ServerChat
    let item: ProjectRecord

    private var status: String {
        switch item.status {
        case "review": item.needsCorrection == true ? "Needs correction" : "Needs review"
        case "undone": "Undone"
        case "superseded": "Replaced"
        case "dismissed": "Dismissed"
        default: item.current.state.capitalized
        }
    }

    var body: some View {
        let r = item.current
        VStack(alignment: .leading, spacing: 12) {
            let state = Label(status, systemImage: item.status == "review" ? "questionmark.circle" : r.symbol)
                .fontWeight(.semibold)
            let topic = Text(verbatim: chat.topicTitle(item.topicId)).foregroundStyle(.secondary)
            AdaptivePair(alignment: .firstTextBaseline, spacing: 8, stacked: 4) { state } trailing: { topic }
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: r.title).font(.title2.bold()).textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: [r.kind, r.reference].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
            }
            .fixedSize(horizontal: false, vertical: true)
            if item.stale == true {
                Label("Your budget changed. Recalculate this first.", systemImage: "arrow.clockwise")
                    .fixedSize(horizontal: false, vertical: true)
            } else if let question = item.question, !question.isEmpty && item.status == "review" {
                Text(verbatim: question).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            if let old = item.earlier, old.interval != r.interval, let interval = old.interval {
                ProjectField("Earlier dates", interval)
            }
            if let dates = r.interval { ProjectField("Dates", dates) }
            ForEach(Array((r.facts ?? []).enumerated()), id: \.offset) { _, fact in
                ProjectField(fact.label, fact.value)
            }
            if let payment = item.payment, let unit = r.currency {
                Divider()
                if let old = item.earlier, let earlier = old.total, old.total != payment.total || old.currency != unit {
                    ProjectField("Previous total", moneyText(earlier, old.currency ?? unit)).monospacedDigit()
                }
                if let total = payment.total {
                    ProjectField("Total", moneyText(total, unit)).font(.headline).monospacedDigit()
                }
                if r.paid != nil { ProjectField("Paid", moneyText(payment.paid, unit)).monospacedDigit() }
                if r.refunded != nil { ProjectField("Refunded", moneyText(payment.refunded, unit)).monospacedDigit() }
                if r.state != "cancelled" && payment.total != nil {
                    ProjectField("Outstanding", moneyText(payment.outstanding, unit)).monospacedDigit()
                }
            }
            if r.state != "cancelled" {
                ForEach((r.deadlines ?? []).filter { !($0.kind == "payment" && item.payment?.total != nil && item.payment?.outstanding == "0") }, id: \.kind) { deadline in
                    let date = RecordedFacts.displayTime(deadline.when)
                    ProjectField(deadline.label, deadline.lead == "off" ? "\(date) · No reminder" : date)
                }
            }
            if let changes = item.changes, !changes.isEmpty, item.stale != true {
                Divider()
                Text(item.status == "review" ? "Projected impact" : "What changed").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(changes.enumerated(), id: \.offset) { _, note in
                    Text(verbatim: note).fixedSize(horizontal: false, vertical: true)
                }
            }
            if item.status == "review" {
                Text("Only changes Waddleby. Nothing is paid, sent or booked.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

private struct PriceWatchForm: View {
    let chat: ServerChat
    let item: ProjectRecord
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var failed = false

    var body: some View {
        ProjectSheet(title: "Price Watch", preferredHeight: 240) { _ in
            VStack(alignment: .leading, spacing: 18) {
                #if os(macOS)
                Text("Watch for a Lower Price").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                #endif
                VStack(alignment: .leading, spacing: 8) {
                    if let amount = item.current.total, let currency = item.current.currency {
                        ProjectField("Total below", moneyText(amount, currency))
                    }
                    if let cutoff = item.alerts?.first(where: { $0.kind == "cancellation" })?.cutoff {
                        ProjectField("Stop checking", cutoff.dayAndTime)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Public search").font(.headline).accessibilityAddTraits(.isHeader)
                    Text("This is searched on the web. Leave out names, booking codes and contact details.")
                        .font(.callout).foregroundStyle(.secondary)
                    TextField("Public search", text: $query, prompt: Text("What should Pip compare?"), axis: .vertical)
                        .lineLimit(3...6).softField()
                    if let feedback {
                        FormIssue(feedback)
                    } else if chat.changingWork {
                        ProgressView("Updating…").controlSize(.small)
                    }
                }
            }
        } actions: {
            Button("Start Watching") {
                Task {
                    if await chat.perform("watch_record", target: item.id, rev: item.rev, title: query) == nil {
                        failed = true
                    } else { dismiss() }
                }
            }
            .disabled(chat.locked || !valid)
        }
    }

    private var feedback: String? {
        if let problem = chat.readProblem { return problem.localizedDescription }
        if !query.isEmpty && !valid {
            let value = query.trimmed
            if value.isEmpty { return "Describe what to compare, including dates." }
            if value.unicodeScalars.count > 240 { return "Shorten the search to 240 characters or fewer." }
            return "Use plain text, without links or line breaks."
        }
        guard failed, !chat.changingWork else { return nil }
        if chat.workProblem == .workConflict { return "This changed. Check the latest details." }
        return "Check the search text and try again."
    }

    private var valid: Bool {
        let value = query.trimmed
        return !value.isEmpty && value.unicodeScalars.count <= 240 && !value.contains("://") &&
            value.rangeOfCharacter(from: .controlCharacters.union(CharacterSet(charactersIn: "@{}"))) == nil
    }
}
