import SwiftUI

extension Shortlist {
    var priceBasis: String {
        switch basis {
        case "person": "per person"
        case "night": "per night"
        case "item": "each"
        case "month": "per month"
        case "year": "per year"
        case "total": "total"
        default: ""
        }
    }

    var summary: String {
        if let pick = options.first(where: { $0.state == "selected" }) {
            return pick.current ? "Selected · \(pick.report.name)" : "Check availability · \(pick.report.name)"
        }
        let count = options.count { $0.current && $0.state != "dismissed" }
        return count == 1 ? "1 option" : "\(count) options"
    }
}

struct ShortlistButton: View {
    let chat: ServerChat
    let list: Shortlist
    var inChat = false
    @Environment(Model.self) private var model
    @State private var showing = false

    var body: some View {
        Button { if inChat { model.openBeside(.shortlist(list.id)) } else { showing = true } } label: {
            ProjectRow(title: list.title, note: list.summary, icon: "list.bullet.rectangle",
                       highlight: list.changed == true ? "Requirements changed" : nil)
                .padding(inChat ? 12 : 0)
                .background(.quaternary.opacity(inChat ? 0.5 : 0), in: .rect(cornerRadius: 14))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(BesideOutline(id: list.id, enabled: inChat))
        .accessibilityHint("Opens the shortlist.")
        .sheet(isPresented: $showing) { ShortlistDetail(chat: chat, id: list.id) }
    }
}

struct ShortlistDetail: View {
    let chat: ServerChat
    let id: String
    var place = DetailPlace.sheet
    @State private var error = false
    @State private var showDismissed = false
    @State private var feedback: Shortlist.Choice?
    @State private var preference: MemoryDraft?
    private var item: Shortlist? { chat.workspace?.shortlists?.first { $0.id == id } }

    var body: some View {
        ProjectSheet(title: "Shortlist", preferredHeight: 370, place: place) { scroll in
            if let list = item {
                let visible = list.options.filter { $0.state != "dismissed" || showDismissed }
                let readOnly = chat.workspace?.topics.first(where: { $0.id == list.topicId })?.archived != false
                VStack(alignment: .leading, spacing: 14) {
                    Text(verbatim: list.title).font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if chat.readProblem != nil {
                        Label("Changes are paused until the project refreshes.", systemImage: "arrow.triangle.2.circlepath")
                            .font(.callout)
                    } else if readOnly {
                        Label("This shortlist is read-only.", systemImage: "lock").font(.callout)
                    }
                    Text("Updates the budget. Nothing is booked or bought.")
                        .font(.callout).foregroundStyle(.secondary)
                    if let choice = chat.workspace?.choices?.first(where: { picked in
                        list.options.contains { $0.id == picked.subject }
                    }) {
                        ChoiceNotice(chat: chat, choice: choice)
                    }
                    if list.changed == true {
                        Label("Your requirements changed since then. Check the details.", systemImage: "arrow.triangle.2.circlepath")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if error {
                        Label("This list may have changed. Check the options.", systemImage: "exclamationmark.circle")
                            .font(.callout.weight(.medium))
                    }
                    if visible.isEmpty {
                        Text(list.options.isEmpty ? "No options yet." : "All options are dismissed.")
                            .foregroundStyle(.secondary)
                    }
                    if !visible.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(visible) { option in
                                if place == .overChat || option.id != visible.first?.id { Divider() }
                                row(option, in: list, scroll: scroll, readOnly: readOnly)
                            }
                        }
                        .itemCard(place)
                    }
                    if list.options.contains(where: { $0.state == "dismissed" }) {
                        Button(showDismissed ? "Hide Dismissed" : "Show Dismissed") { showDismissed.toggle() }
                            .buttonStyle(.textRow)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ContentUnavailableView("Shortlist unavailable", systemImage: "list.bullet.rectangle")
            }
        } actions: {}
        .sheet(item: $feedback) { choice in
            ChoiceFeedbackEditor(chat: chat, listID: id, choice: choice)
        }
        .sheet(item: $preference) { draft in
            MemoryEditor(chat: chat, draft: draft)
        }
    }

    private func row(_ item: Shortlist.Choice, in list: Shortlist, scroll: ScrollViewProxy, readOnly: Bool) -> some View {
        let report = item.report
        let name = Text(verbatim: report.name).font(.headline).accessibilityAddTraits(.isHeader)
        let disabled = chat.locked || readOnly
        return VStack(alignment: .leading, spacing: 9) {
            if item.state == "selected" {
                Label("Selected", systemImage: "checkmark.circle.fill").font(.subheadline.bold()).foregroundStyle(.tint)
            } else if item.state == "dismissed" {
                Label("Dismissed", systemImage: "minus.circle").font(.subheadline).foregroundStyle(.secondary)
            }
            AdaptivePair(alignment: .firstTextBaseline, stacked: 5) { name } trailing: { price(item, in: list) }
            if let fit = item.fit {
                Label(fit == "budget" ? "Over budget" : fit == "dates" ? "Outside your dates" : "Check against your requirements",
                      systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary).font(.callout)
            }
            Text(verbatim: report.tradeoff).fixedSize(horizontal: false, vertical: true)
            if let start = ProjectLimits.decodeDay(report.start) {
                if let end = ProjectLimits.decodeDay(report.end), end > start {
                    Text((start..<end).formatted(date: .abbreviated, time: .omitted))
                } else {
                    Text(start, format: .dateTime.day().month().year())
                }
            }
            AdaptiveRow(spacing: 12, stacked: 2) { evidence(item) }
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            if let impact = item.impact {
                ProjectDisclosure(scroll: scroll) {
                    ImpactSummary(impact: impact).padding(.top, 8)
                } label: {
                    Text("Project cost · \(impact.summary)").font(.callout)
                }
            }
            if let history = item.history, !history.isEmpty {
                ProjectDisclosure(scroll: scroll) {
                    ForEach(history.enumerated(), id: \.offset) { _, point in
                        ProjectField(point.observed.dayAndTime,
                                     point.price.isEmpty ? "No price" : "\(point.currency) \(point.price)")
                    }
                } label: {
                    Text(change(item, previous: history[0])).font(.callout)
                }
            }
            AdaptiveRow(spacing: 12, stacked: 8) { decisions(item, in: list) }
                .buttonStyle(.bordered)
                .disabled(disabled)
                .padding(.top, 2)
            if item.state != "open", item.feedbackRev != nil {
                if let reason = item.reason, !reason.isEmpty {
                    Label(item.feedbackLabel, systemImage: "text.bubble").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Text(verbatim: reason).font(.callout).textSelection(.enabled)
                }
                AdaptiveRow(spacing: 14, stacked: 8) { learningActions(item) }
                    .buttonStyle(.textRow).font(.callout)
                    .disabled(disabled)
            }
        }.padding(.vertical, 3)
    }

    @ViewBuilder private func evidence(_ item: Shortlist.Choice) -> some View {
        Text(status(item)).foregroundStyle(.secondary)
        SourceLink(item.report.source).buttonStyle(.borderless)
    }

    @ViewBuilder private func decisions(_ item: Shortlist.Choice, in list: Shortlist) -> some View {
        if item.state == "open", item.current, item.report.availability != "unavailable" {
            Button("Select") { decide("select_option", item, list) }.buttonStyle(.borderedProminent)
                .accessibilityLabel("Select \(item.report.name)")
        }
        if item.state != "open" {
            let title = item.state == "selected" ? "Deselect" : "Restore"
            Button(title) { decide("restore_option", item, list) }
                .accessibilityLabel("\(title) \(item.report.name)")
        }
        if item.state != "dismissed" {
            Button("Dismiss") { decide("dismiss_option", item, list) }
                .accessibilityLabel("Dismiss \(item.report.name)")
        }
    }

    @ViewBuilder private func price(_ item: Shortlist.Choice, in list: Shortlist) -> some View {
        if let amount = item.report.price, let currency = item.report.currency {
            Text("\(moneyText(amount, currency)) \(list.priceBasis)")
                .monospacedDigit().fontWeight(.medium)
        }
    }

    private func status(_ item: Shortlist.Choice) -> String {
        let state = switch item.report.availability {
        case "available": "Available"
        case "unavailable": "Unavailable"
        default: "Availability unknown"
        }
        let note = item.current ? state : "Missing from latest check"
        return note + " · " + item.observed.dayAndTime
    }

    private func change(_ option: Shortlist.Choice, previous: Shortlist.Point) -> String {
        guard option.current else { return "Earlier checks" }
        if previous.currency == option.report.currency, let raw = option.report.price,
           let current = Decimal(sent: raw),
           let old = Decimal(sent: previous.price), old != current {
            return "\(current < old ? "Down" : "Up") \(previous.currency) \(abs(old - current).formatted()) since last check"
        }
        if previous.availability != option.report.availability { return "Availability changed" }
        return "Earlier checks"
    }

    @ViewBuilder private func learningActions(_ item: Shortlist.Choice) -> some View {
        let reason = item.reason?.nonEmpty
        Button(reason == nil ? "Add feedback…" : "Edit feedback…") { feedback = item }
        if let reason, let memory = chat.memory(for: nil) {
            Button("Save as a general preference…") {
                preference = MemoryDraft(version: memory.version, text: reason, initialCategory: "decisions")
            }
        }
    }

    private func decide(_ action: String, _ option: Shortlist.Choice, _ list: Shortlist) {
        Task {
            error = await chat.perform(action, target: option.id, rev: list.rev) == nil
            if !error && action == "dismiss_option" { showDismissed = true }
        }
    }
}

private extension Shortlist.Choice {
    var feedbackLabel: String {
        switch outcome {
        case "worked": "Worked well"
        case "regret": "Would decide differently"
        default: "Why I decided"
        }
    }
}

private struct ChoiceFeedbackEditor: View {
    let chat: ServerChat
    let listID: String
    let choice: Shortlist.Choice
    @Environment(\.dismiss) private var dismiss
    @State private var outcome: String
    @State private var reason: String
    @State private var failed = false
    @State private var confirmRemoval = false

    init(chat: ServerChat, listID: String, choice: Shortlist.Choice) {
        self.chat = chat
        self.listID = listID
        self.choice = choice
        _reason = State(initialValue: choice.reason ?? "")
        _outcome = State(initialValue: choice.outcome ?? "reason")
    }

    private var stale: Bool {
        chat.workspace?.shortlists?.first(where: { $0.id == listID })?
            .options.first(where: { $0.id == choice.id })?.feedbackRev != choice.feedbackRev
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(verbatim: choice.report.name)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Picker("Outcome", selection: $outcome) {
                        Text("Why I decided").tag("reason")
                        Text("Worked well").tag("worked")
                        Text("Would decide differently").tag("regret")
                    }
                    #if os(iOS)
                    .pickerStyle(.inline)
                    #endif
                    .disabled(chat.changingWork)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("What mattered to you?")
                            .font(.subheadline.weight(.medium))
                            .accessibilityHidden(true)
                        TextField("What mattered to you?", text: $reason, prompt: Text("Up to 400 characters"), axis: .vertical)
                            .labelsHidden()
                            .lineLimit(2...6)
                            .disabled(chat.changingWork)
                        if reason.unicodeScalars.count > 400 {
                            Label("Shorten your note to 400 characters or fewer.", systemImage: "exclamationmark.circle")
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if chat.changingWork {
                        ProgressView("Updating…")
                            .controlSize(.small)
                    } else if stale || failed {
                        Label(stale ? "This changed. Copy your note and reopen it." : "Couldn’t update feedback. Try again.",
                              systemImage: "exclamationmark.circle")
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                } footer: {
                    Text("Only for this project. A new choice clears it.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                if choice.reason?.isEmpty == false {
                    Button("Remove Feedback…", role: .destructive) { confirmRemoval = true }
                        .disabled(stale || chat.changingWork)
                        .confirmationDialog("Remove this feedback?", isPresented: $confirmRemoval, titleVisibility: .visible) {
                            Button("Remove Feedback", role: .destructive) { save(remove: true) }
                                .disabled(stale || chat.changingWork)
                        } message: {
                            Text(verbatim: choice.report.name)
                        }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Choice feedback").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(chat.changingWork)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(stale || chat.changingWork || reason.trimmed.isEmpty || reason.unicodeScalars.count > 400)
                }
            }
        }
        .withinDisplayRegion()
        .interactiveDismissDisabled(chat.changingWork)
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 460, minHeight: 325, idealHeight: 370)
        #endif
    }

    private func save(remove: Bool = false) {
        Task {
            let text = reason.components(separatedBy: .controlCharacters).joined(separator: " ")
            if await chat.perform("choice_feedback", target: choice.id, rev: choice.feedbackRev,
                                  status: remove ? "" : outcome, answer: remove ? "" : text) != nil {
                dismiss()
            } else {
                failed = true
            }
        }
    }
}
