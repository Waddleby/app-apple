import SwiftUI

struct ServerSchedules: View {
    let chat: ServerChat
    @State private var creatingRoutine = false
    @State private var history = false

    var body: some View {
        let active = chat.workspace?.schedules ?? []
        let runs = (chat.workspace?.scheduleActivity ?? []).filter { $0.kind != "monitor" }
        let latest = runs.first { run in
            run.scheduleId != nil && !active.contains { $0.id == run.scheduleId }
        }
        if chat.workspace != nil {
            Section("Routines") {
                ForEach(chat.workspace?.briefPlans ?? []) { BriefPlanRow(chat: chat, plan: $0) }
                Button { creatingRoutine = true } label: {
                    actionLabel("New Routine…", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .sheet(isPresented: $creatingRoutine) { RoutineEditor(chat: chat) }
            }
        }
        if !active.isEmpty || chat.readProblem == nil {
            Section("Active Schedules") {
                ForEach(active) { ScheduleButton(chat: chat, link: $0.link, showTopic: true) }
                if active.isEmpty {
                    Label("No reminders or follow-ups scheduled", systemImage: "calendar.badge.clock")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 5)
                }
            }
        }
        if !runs.isEmpty {
            Section("Schedule Activity") {
                if let link = latest?.link { ScheduleButton(chat: chat, link: link, showTopic: true) }
                Button { history = true } label: {
                    actionLabel("View Recent Runs", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.borderless)
                .sheet(isPresented: $history) {
                    NavigationStack {
                        WorkList { ScheduleActivitySection(chat: chat, onOpen: { history = false }) }
                            .navigationTitle("Recent Runs").inlineTitle()
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) { Button("Done") { history = false } }
                            }
                    }
                    #if os(macOS)
                    .frame(minWidth: 340, idealWidth: 460, minHeight: 300, idealHeight: 420)
                    #endif
                }
            }
        }
    }

    private func actionLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .multilineTextAlignment(.leading)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: ProjectRow.minimumHeight, alignment: .leading)
            .contentShape(.rect)
    }
}

extension ScheduleLink {
    var title: String {
        switch kind {
        case "research": "Web research"
        case "monitor": "Web monitor"
        case "reminder": "Reminder"
        case "followup": "Follow-up"
        default: "Recurring check"
        }
    }
    var symbol: String {
        switch kind {
        case "research": "globe"
        case "monitor": "binoculars"
        case "reminder": "bell.fill"
        case "followup": "calendar.badge.clock"
        default: "repeat"
        }
    }
    var status: String {
        switch outcome {
        case "scheduled": cadence == "once" ? "Scheduled" : cadence.capitalized
        case "silent": "No update"
        case "deferred": "Saved for morning brief"
        case "met": "Target reached"
        case "active": "Watching"
        case "running": "Checking now"
        default: outcome.capitalized
        }
    }
    var subtitle: String {
        guard let when, outcome != "running", outcome != "cancelled" else { return status }
        let day = Calendar.current.isDate(when, equalTo: .now, toGranularity: .year)
            ? when.formatted(.dateTime.month().day()) : when.formatted(date: .abbreviated, time: .omitted)
        let date = Calendar.current.isDateInToday(when) ? "Today" :
            Calendar.current.isDateInTomorrow(when) ? "Tomorrow" : day
        let time = date + ", " + when.formatted(date: .omitted, time: .shortened)
        return outcome == "scheduled" && cadence == "once" ? time : status + " · " + time
    }
}

struct ScheduleButton: View {
    let chat: ServerChat
    let link: ScheduleLink
    var showTopic = false
    var inChat = false
    var inOverview = false
    @Environment(Model.self) private var model
    @State private var showing = false
    @Environment(\.dynamicTypeSize) private var textSize

    @ViewBuilder private func timing(_ current: ScheduleLink) -> some View {
        let time = Text(verbatim: current.subtitle).font(.subheadline).monospacedDigit()
        if showTopic {
            let topic = Text(verbatim: chat.topicTitle(current.topicId)).font(.caption)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    time.fixedSize()
                    Spacer(minLength: 12)
                    topic.fixedSize()
                }
                VStack(alignment: .leading, spacing: 3) {
                    time
                    topic.lineLimit(textSize.isAccessibilitySize ? nil : 2)
                }
            }
        } else {
            time
        }
    }

    var body: some View {
        let current = link.resolved(in: chat.workspace)
        Button {
            if inChat && current.kind == "research" { model.openBeside(.research(current)) }
            else if inChat && current.kind == "monitor" { model.openBeside(.monitor(current.id)) }
            else { showing = true }
        } label: {
            if inChat && current.kind == "research" {
                HStack(spacing: 6) {
                    Image(systemName: current.outcome == "failed" ? "exclamationmark.circle" : "globe")
                        .accessibilityHidden(true)
                    Text(current.outcome == "running" ? "Researching…" :
                         current.outcome == "scheduled" ? "Research scheduled" : "Research · " + current.status)
                        .fontWeight(.medium)
                    Image(systemName: "chevron.forward").font(.caption2).accessibilityHidden(true)
                }
                .font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .rowTapTarget().help(current.detail)
                .accessibilityHint(current.detail)
            } else if inOverview {
                ProjectRow(title: current.detail, note: current.subtitle, icon: current.symbol)
            } else {
                HStack(spacing: 10) {
                    if !textSize.isAccessibilitySize {
                        Image(systemName: current.symbol)
                            .font(.body.weight(.medium))
                            .foregroundStyle(inChat ? Color.accentColor : Color.secondary)
                            .frame(width: inChat ? 30 : 20)
                            .accessibilityLabel(current.title)
                            .accessibilityHidden(inChat)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        if inChat || textSize.isAccessibilitySize {
                            Text(current.title).font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                        }
                        Text(verbatim: current.detail).fontWeight(.medium)
                            .lineLimit(textSize.isAccessibilitySize || (inChat && current.delivery) ? nil : 2)
                        timing(current).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.forward").font(.caption.bold())
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, inChat ? 11 : 6)
                .padding(.horizontal, inChat ? 13 : 0)
                .frame(minHeight: ProjectRow.minimumHeight)
                .background(Color.accentColor.opacity(inChat ? 0.09 : 0), in: .rect(cornerRadius: 16))
                .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
        .help(link.kind == "monitor" ? "View monitor" : link.kind == "research" ? "View research" : "View schedule")
        .sheet(isPresented: $showing) {
            if link.kind == "monitor" { MonitorDetail(chat: chat, id: link.id) }
            else if link.kind == "research" { ResearchDetail(chat: chat, link: link) }
            else { ScheduleDetail(chat: chat, link: link) }
        }
    }
}

struct ScheduleDetail: View {
    let chat: ServerChat
    let link: ScheduleLink
    @Environment(\.dismiss) private var dismiss
    @State private var editing: WorkSchedule?
    @State private var cancelling: WorkSchedule?

    var body: some View {
        let current = link.resolved(in: chat.workspace)
        let active = chat.workspace?.schedules?.first { $0.id == link.id }
        NavigationStack {
            Form {
                Section {
                    Label {
                        Text(verbatim: current.detail).font(.headline).textSelection(.enabled)
                    } icon: {
                        Image(systemName: current.symbol).foregroundStyle(.tint)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if let error = chat.workProblem ?? chat.readProblem {
                        FormIssue(error.localizedDescription)
                    }
                    LabeledContent("Status", value: current.outcome == "scheduled" ? "Scheduled" : current.status)
                    if let when = current.when, current.outcome != "cancelled", current.outcome != "running" {
                        LabeledContent(current.outcome == "scheduled" ? "Next run" : "Scheduled for",
                                       value: when.dayAndTime)
                    }
                    LabeledContent("Conversation", value: chat.topicTitle(current.topicId))
                    if let active {
                        if let parts = active.parts, !parts.isEmpty {
                            let done = active.finishedParts ?? 0
                            ProgressView(value: Double(done), total: Double(parts.count)) {
                                Text(done == parts.count ? "Combining findings…" : "Research · \(done) of \(parts.count) checked")
                            }
                            ForEach(parts, id: \.self) { Text(verbatim: $0).font(.callout) }
                        }
                        if let stop = active.stopWhen, !stop.isEmpty {
                            LabeledContent("Stop condition", value: stop)
                            if let until = active.expiresAt {
                                LabeledContent("Expires", value: until.dayAndTime)
                            }
                            if let left = active.checksLeft {
                                LabeledContent("Checks remaining", value: String(left))
                            }
                        }
                        if active.cadence != "once" {
                            if current.delivery || active.running, let next = active.dueAt {
                                LabeledContent("Next run", value: next.dayAndTime)
                            }
                            LabeledContent("Repeats", value: active.cadence.capitalized + " · " + active.zone)
                            if current.detail != active.detail {
                                LabeledContent("Current instructions", value: active.detail)
                            }
                        }
                    }
                }
                .labeledContentStyle(DetailFieldStyle())
                .lineLimit(nil)
                if let active {
                    Section {
                        if active.managed == true {
                            if let ref = active.recordId {
                                RecordButton(chat: chat, link: RecordLink(id: ref, title: active.detail), compact: true)
                            } else if let plan = chat.workspace?.scenarios?.first(where: { $0.quote?.scheduleId == active.id }) {
                                ScenarioButton(chat: chat, item: plan)
                            } else if active.detail == "Review project blockers" {
                                ProjectReviewButton(chat: chat, topicID: active.topicId)
                            } else {
                                Text("Open the document to change how Pip keeps it up to date.").foregroundStyle(.secondary)
                            }
                        } else if let task = chat.workspace?.tasks.first(where: { $0.plan?.scheduleId == active.id }) {
                            NavigationLink("View Task Plan") { ServerTaskDetail(chat: chat, id: task.id) }
                        } else {
                            Button("Edit Schedule…") { editing = active }.disabled(active.running)
                        }
                        Button("Cancel Schedule…", role: .destructive) { cancelling = active }
                    }
                    .disabled(chat.locked)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(current.title)
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheet(item: $editing) { ScheduleEditor(chat: chat, item: $0) }
        .confirmationDialog("Cancel this schedule?", isPresented: $cancelling.isPresent(), titleVisibility: .visible, presenting: cancelling) { item in
            Button("Cancel Schedule", role: .destructive) {
                Task { await chat.perform("cancel_schedule", target: item.id, rev: item.rev) }
            }
            Button("Keep Schedule", role: .cancel) {}
        } message: { item in
            Text(item.cadence == "once" ? "This will stop the pending reminder or follow-up." :
                "This will stop the current and all future checks.")
        }
        #if os(macOS)
        .frame(width: 440, height: active == nil ? 245 : 365)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }
}

struct ScheduleEditor: View {
    let chat: ServerChat
    let item: WorkSchedule
    @State private var detail: String
    @State private var date: Date
    @Environment(\.dismiss) private var dismiss

    init(chat: ServerChat, item: WorkSchedule) {
        self.chat = chat
        self.item = item
        _detail = State(initialValue: item.detail)
        _date = State(initialValue: item.dueAt ?? .now)
    }

    private var detailIssue: String? {
        if detail.trimmed.isEmpty {
            return item.kind == "reminder" ? "Enter a reminder." : "Enter instructions."
        }
        if detail.contains(where: \.isNewline) { return "Remove line breaks." }
        if detail.unicodeScalars.count > 240 { return "Shorten the text to 240 characters or fewer." }
        return nil
    }

    var body: some View {
        let detailLabel = item.kind == "reminder" ? "Reminder" : "Instructions"
        let issue = detailIssue
        let needsFutureDate = date != item.dueAt && date <= .now
        NavigationStack {
            Form {
                Section {
                    TextField(detailLabel, text: $detail, axis: .vertical)
                        .labelsHidden()
                        .lineLimit(1...6)
                } header: {
                    Text(detailLabel)
                } footer: {
                    if let issue { warning(issue) }
                }
                Section {
                    #if os(iOS)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
                    #else
                    DatePicker("Next run", selection: $date).labelsHidden()
                    #endif
                } header: {
                    Text("Next run")
                } footer: {
                    if needsFutureDate { warning("Choose a future date and time.") }
                    if let expiry = item.expiresAt {
                        Text("Choose a time before \(expiry.dayAndTime).")
                    }
                    if item.cadence != "once" {
                        Text("Repeats \(item.cadence) in \(item.zone). Times are shown in your device’s time zone.")
                    }
                }
                if let problem = chat.workProblem ?? chat.readProblem {
                    switch problem {
                    case .workBusy: warning("You can’t edit this right now.")
                    case .workConflict: warning("This changed. Reopen it.")
                    case .invalidWork: warning("Check the text and next run time, then try again.")
                    default: warning(problem.localizedDescription)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(chat.changingWork)
            .navigationTitle(item.kind == "research" ? "Edit Research" : "Edit Schedule")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(chat.changingWork)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(chat.changingWork ? "Saving…" : "Save") {
                        Task {
                            let result = await chat.perform("update_schedule", target: item.id, rev: item.rev,
                                                            title: detail, at: date == item.dueAt ? nil : date)
                            if result != nil { dismiss() }
                        }
                    }
                    .disabled(chat.changingWork || needsFutureDate || issue != nil)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 340, idealWidth: 456, minHeight: 250, idealHeight: 290)
        #endif
    }

    private func warning(_ message: String) -> some View {
        Label {
            Text(message).foregroundStyle(.primary)
        } icon: {
            Image(systemName: "exclamationmark.circle").foregroundStyle(.red)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ScheduleActivitySection: View {
    let chat: ServerChat
    var onOpen: (() -> Void)?
    @Environment(Model.self) private var model

    var body: some View {
        let runs = chat.workspace?.scheduleActivity ?? []
        Section {
            if let problem = chat.readProblem {
                ReadProblem(title: runs.isEmpty ? "Schedule activity unavailable" : "Recent runs may be out of date", problem: problem)
            } else if chat.workspace == nil {
                ProgressView("Loading recent runs…")
            } else if runs.isEmpty {
                Text("No recent schedule activity.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(runs) { run in
                Button {
                    onOpen?()
                    model.open(conversation: run.topicId)
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: run.detail).fontWeight(.medium)
                            result(for: run)
                            Text(verbatim: chat.topicTitle(run.topicId))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.forward").font(.caption.bold())
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    .multilineTextAlignment(.leading)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 5)
                    .rowTapTarget()
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the conversation")
            }
        } header: {
            if onOpen == nil { Text("Recent Runs") }
        }
    }

    private func result(for run: ScheduleActivity) -> some View {
        let outcome = switch run.outcome {
        case "silent": "No update"
        case "deferred": "Saved for morning brief"
        default: run.outcome.capitalized
        }
        let status = Text(verbatim: outcome)
            .font(.subheadline.weight(run.outcome == "failed" ? .semibold : .regular))
        let time = Text(run.startedAt, format: .dateTime.month().day().hour().minute())
            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        return AdaptivePair(alignment: .firstTextBaseline, spacing: 0, stacked: 3, gap: 12) { status } trailing: { time }
    }
}
