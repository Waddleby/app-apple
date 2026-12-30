import SwiftUI

extension ProjectImpact {
    var summary: String {
        if blocked == true { return "Needs review" }
        if direction == "unknown" { return "One price missing" }
        let changes = (currencies ?? []).filter { $0.delta != "0" }
        if changes.count == 1, let change = changes.first {
            return change.label
        }
        switch direction {
        case "mixed": return "Mixed currencies"
        case "less", "more": return "\(changes.count) currencies · \(direction)"
        default: return "No change in known costs"
        }
    }
}

extension ProjectImpact.Change {
    var label: String {
        let amount = moneyText(String(delta.drop(while: { $0 == "-" })), currency)
        if delta == "0" { return "Unchanged" }
        return amount + (delta.hasPrefix("-") ? " less" : " more")
    }
}

struct ChoiceNotice: View {
    let chat: ServerChat
    let choice: ProjectChoice
    @State private var failedChoiceID: String?

    private var effects: String {
        [(choice.tasks, "task", ""), (choice.documents, "document", ""), (choice.monitors, "monitor", " paused")].compactMap { count, name, state in
            count > 0 ? "\(count) \(name)\(count == 1 ? "" : "s")\(state)" : nil
        }.joined(separator: " · ")
    }

    private var undo: some View {
        Button("Undo", systemImage: "arrow.uturn.backward") {
            Task { failedChoiceID = await chat.perform("undo_choice", target: choice.id, rev: choice.rev) == nil ? choice.id : nil }
        }
        .buttonStyle(.textRow)
        .disabled(chat.locked)
    }

    var body: some View {
        let heading = Label("Latest decision", systemImage: "checkmark.circle")
            .font(.headline).accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 6) {
            if choice.canUndo {
                AdaptivePair(alignment: .firstTextBaseline, stacked: 2, gap: 8) { heading } trailing: { undo }
            } else {
                heading
            }
            Text(verbatim: choice.label).fixedSize(horizontal: false, vertical: true)
            if !effects.isEmpty { Text(effects).font(.callout).foregroundStyle(.secondary) }
            if !choice.canUndo {
                Text("The project changed, so you can’t undo this anymore.").font(.callout).foregroundStyle(.secondary)
            } else if failedChoiceID == choice.id && !chat.changingWork {
                Text("Couldn’t undo this. Refresh and try again.").font(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .padding(12).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16, style: .continuous))
    }
}

struct ScenarioButton: View {
    let chat: ServerChat
    let item: ProjectScenario
    var inChat = false
    @Environment(Model.self) private var model
    @State private var presenting = false

    var body: some View {
        let decision = chat.workspace?.choices?.first { $0.subject == item.id }
        let comparison = item.changed ? "Review updated costs" : item.impact.summary
        Button { if inChat { model.openBeside(.scenario(item.id)) } else { presenting = true } } label: {
            ProjectRow(title: item.plan.title, note: decision?.canUndo == true ? "Latest decision" : comparison,
                       icon: decision == nil ? "arrow.left.arrow.right" : "checkmark.circle", warning: item.impact.blocked == true)
                .lineLimit(nil)
                .padding(inChat ? 12 : 0)
                .background(.quaternary.opacity(inChat ? 0.5 : 0), in: .rect(cornerRadius: 14))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(BesideOutline(id: item.id, enabled: inChat))
        .sheet(isPresented: $presenting) { ScenarioDetail(chat: chat, id: item.id) }
    }
}

struct ImpactSummary: View {
    let impact: ProjectImpact

    var body: some View {
        let partial = impact.direction == "unknown"
        VStack(alignment: .leading, spacing: 12) {
            if impact.direction == "same", impact.currencies?.isEmpty != false {
                Text(impact.summary).foregroundStyle(.secondary)
            }
            ForEach(impact.currencies ?? []) { change in
                let lines = (impact.lines ?? []).filter { $0.currency == change.currency }
                if change.id != impact.currencies?.first?.id { Divider() }
                VStack(alignment: .leading, spacing: 6) {
                    ProjectField(partial ? "Known costs" : "Net change", partial ? "Partial estimate" : change.label)
                        .font(.headline).accessibilityAddTraits(.isHeader)
                    ProjectField("Current", moneyText(change.before, change.currency))
                    ProjectField(partial ? "Before missing cost" : "Alternative", moneyText(change.after, change.currency))
                    if let left = change.remaining, !left.hasPrefix("-") {
                        ProjectField(partial ? "Remaining before missing cost" : "Remaining", moneyText(left, change.currency))
                    }
                    if !lines.isEmpty { Divider() }
                    ForEach(lines) { line in
                        let lower = line.delta.hasPrefix("-")
                        let price = moneyText(String(line.delta.drop(while: { $0 == "-" })), line.currency)
                        ProjectField(line.title, (lower ? "− " : "+ ") + price)
                            .font(.callout)
                    }
                }
            }
            if let days = impact.startDays { ProjectField("Start", shift(days)) }
            if let days = impact.endDays { ProjectField("End", shift(days)) }
            ForEach(impact.warnings ?? [], id: \.self) { text in
                Label(text, systemImage: "exclamationmark.circle").font(.callout)
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .monospacedDigit()
        .lineLimit(nil)
    }

    private func shift(_ days: Int) -> String {
        "\(abs(days)) \(abs(days) == 1 ? "day" : "days") \(days < 0 ? "earlier" : "later")"
    }
}

struct ScenarioDetail: View {
    let chat: ServerChat
    let id: String
    var place = DetailPlace.sheet
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var edit: ProjectScenario?
    @State private var removing: ProjectScenario?
    @State private var failed = false

    private var selection: ProjectChoice? { chat.workspace?.choices?.first { $0.subject == id } }
    private var item: ProjectScenario? { chat.workspace?.scenarios?.first { $0.id == id } }
    private var topic: WorkTopic? { chat.workspace?.topics.first { $0.id == item?.topicId } }
    private var readOnly: Bool { topic?.archived != false || chat.locked }

    @ViewBuilder private func applyButton(_ item: ProjectScenario) -> some View {
        if selection == nil {
            Button("Use This Plan") {
                Task { failed = await chat.perform("use_scenario", target: item.id, rev: item.rev) == nil }
            }.buttonStyle(.borderedProminent)
            #if os(iOS)
            .controlSize(.large)
            #endif
            .disabled(readOnly || item.changed || item.impact.blocked == true || item.impact.direction == "unknown")
        }
    }

    private func priceStatus(_ q: PriceQuestion, item: ProjectScenario) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(q.title, systemImage: "magnifyingglass").font(.headline).accessibilityAddTraits(.isHeader)
            Text(verbatim: q.brief).font(.callout).foregroundStyle(.secondary)
            ProjectField("Quantity", "\(q.quantity) · \(q.scope == "shared" ? "shared" : "per person")")
            if let threshold = item.impact.breakEven {
                Text("The extra cost must be below \(moneyText(threshold, q.currency)) in total to save money in \(q.currency).")
            }
            if let quote = item.quote {
                switch quote.status {
                case "verified" where !item.changed:
                    if let rate = quote.rate {
                        ProjectField("Per unit", moneyText(rate, q.currency))
                    }
                    if let summary = quote.summary { Text(verbatim: summary).font(.callout) }
                    SourceLink(quote.source)
                    if let checked = quote.checked { Text("Checked \(checked.formatted())").font(.caption).foregroundStyle(.secondary) }
                case "scheduled", "running": Text(quote.status == "running" ? "Checking now" : "Waiting for a scheduled check")
                case "deferred": Text("Result held for the next brief")
                default: Text("No price yet. Edit and save this to compare again.")
                }
            } else if !item.changed {
                if chat.reviewsPaused {
                    Text("Background checks are off.")
                } else if item.impact.worthChecking == true {
                    Text("Pip will look up the missing price.")
                } else {
                    Text("A higher price wouldn’t change the result.")
                    Button("Check Price") {
                        Task { failed = await chat.perform("check_price", target: item.id, rev: item.rev) == nil }
                    }
                    .buttonStyle(.textRow).disabled(readOnly)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        ProjectSheet(title: "Compare Plans", preferredHeight: 337, place: place) { _ in
            if let item {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: item.plan.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        if let start = ProjectLimits.decodeDay(item.plan.start), let end = ProjectLimits.decodeDay(item.plan.end), end >= start {
                            Text((start..<end).formatted(date: .abbreviated, time: .omitted))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if chat.readProblem != nil {
                        Label("This may be out of date. Refresh to edit.", systemImage: "exclamationmark.triangle")
                            .font(.callout)
                    } else if topic == nil {
                        Text("The project is unavailable. This comparison is read-only.").font(.callout).foregroundStyle(.secondary)
                    } else if topic?.archived == true {
                        Text("This project is archived. The comparison is read-only.").font(.callout).foregroundStyle(.secondary)
                    }
                    if let selection {
                        ChoiceNotice(chat: chat, choice: selection)
                    } else if item.changed {
                        Label("The budget changed. Check the comparison and save again.", systemImage: "arrow.triangle.2.circlepath")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let note = item.plan.note { Text(verbatim: note) }
                    if selection == nil {
                        ImpactSummary(impact: item.impact).itemCard(place)
                        if let question = item.plan.missing {
                            priceStatus(question, item: item).itemCard(place)
                        }
                    }
                    if item.plan.costs?.isEmpty == false || item.plan.drops?.isEmpty == false {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(selection == nil ? "Expense changes" : "Applied expense changes")
                                .font(.headline).accessibilityAddTraits(.isHeader)
                            ForEach(item.plan.costs ?? [], id: \.title) { line in
                                ProjectField(line.title, "\(line.quantity) × \(moneyText(line.amount, line.currency)) · \(line.scope == "shared" ? "shared" : "per person")")
                            }
                            ForEach(item.plan.drops ?? [], id: \.self) { title in
                                ProjectField(title, "Removed")
                            }
                        }.monospacedDigit().itemCard(place)
                    }
                    if selection == nil {
                        Text("Updates the budget and dates in Waddleby. Nothing is bought.")
                            .font(.callout).foregroundStyle(.secondary)
                        #if os(iOS)
                        applyButton(item)
                        #endif
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(nil)
            } else {
                ContentUnavailableView("Scenario unavailable", systemImage: "arrow.left.arrow.right")
            }
        } actions: {
            if let item {
                Button("Edit") { edit = item }.disabled(readOnly)
                Button(role: .destructive) { removing = item } label: {
                    Label("Delete", systemImage: "trash")
                        #if os(iOS)
                        .labelStyle(.iconOnly)
                        #else
                        .labelStyle(.titleOnly)
                        #endif
                }.disabled(readOnly)
                #if os(macOS)
                applyButton(item)
                #endif
            }
        }
        .sheet(item: $edit) { original in
            if let topic { ScenarioEditor(chat: chat, topic: topic, original: original) }
        }
        .alert("Couldn’t update this scenario", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Review the latest comparison and try again.")
        }
        .confirmationDialog("Delete this alternative?", isPresented: $removing.isPresent(),
                            titleVisibility: .visible, presenting: removing) { original in
            Button("Delete", role: .destructive) {
                Task {
                    if await chat.perform("delete_scenario", target: original.id, rev: original.rev) != nil {
                        if place == .sheet { dismiss() } else { model.closeBeside() }
                    } else { failed = true }
                }
            }
        } message: { original in
            Text(verbatim: original.plan.title)
        }
    }
}

struct ScenarioEditor: View {
    let chat: ServerChat
    let topic: WorkTopic
    let original: ProjectScenario?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var note: String
    @State private var changes: [Expense]
    @State private var drops: Set<String>
    @State private var lookUp: Bool
    @State private var question: PriceQuestion
    @State private var dates: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var failed = false

    init(chat: ServerChat, topic: WorkTopic, original: ProjectScenario? = nil) {
        self.chat = chat
        self.topic = topic
        self.original = original
        _lookUp = State(initialValue: original?.plan.missing != nil)
        _question = State(initialValue: original?.plan.missing ?? PriceQuestion(title: "", brief: "",
                             currency: topic.currency, scope: "shared", quantity: 1))
        _name = State(initialValue: original?.plan.title ?? "")
        _note = State(initialValue: original?.plan.note ?? "")
        _changes = State(initialValue: (original?.plan.costs ?? []).map { line in
            var local = line
            local.id = UUID().uuidString
            return local
        })
        _drops = State(initialValue: Set(original?.plan.drops ?? []))
        _dates = State(initialValue: original?.plan.start != nil)
        _start = State(initialValue: ProjectLimits.decodeDay(original?.plan.start ?? topic.limits?.start) ?? .now)
        _end = State(initialValue: ProjectLimits.decodeDay(original?.plan.end ?? topic.limits?.end) ?? .now.addingTimeInterval(604800))
    }

    private var options: [Expense] {
        (topic.budget?.items ?? []).filter { line in
            ["estimated", "selected"].contains(line.stage) && !drops.contains(line.title) &&
                !changes.contains { $0.title.caseInsensitiveCompare(line.title) == .orderedSame }
        }
    }

    private var missing: PriceQuestion? {
        guard lookUp else { return nil }
        var q = question
        q.title = q.title.trimmed
        q.brief = q.brief.trimmed
        q.currency = q.currency.trimmed.uppercased()
        return q
    }

    private var valid: Bool {
        var names = changes.map { $0.cleaned.title.lowercased() } + drops.map { $0.lowercased() }
        if lookUp {
            guard let q = missing, !q.title.isEmpty, q.title.unicodeScalars.count <= 100, !q.brief.isEmpty,
                  q.brief.unicodeScalars.count <= 240, !q.brief.contains(where: \.isNewline), !q.brief.contains("://"),
                  !q.brief.contains(where: { "@{}".contains($0) }), q.currency.wholeMatch(of: /[A-Z]{3}/) != nil else { return false }
            names.append(q.title.lowercased())
        }
        return Set(names).count == names.count && names.count <= 12 && (dates || !names.isEmpty) &&
            changes.allSatisfy { $0.cleaned.valid } && !name.trimmed.isEmpty &&
            name.unicodeScalars.count <= 100 && note.unicodeScalars.count <= 240 &&
            (!dates || ProjectLimits.encodeDay(start) <= ProjectLimits.encodeDay(end))
    }

    private func exclusion(_ name: String) -> some View {
        AdaptivePair(stacked: 4) {
            Text("Excluded “\(name)”").fixedSize(horizontal: false, vertical: true)
        } trailing: {
            Button { drops.remove(name) } label: {
                Text("Restore")
                    #if os(iOS)
                    .frame(minHeight: 44)
                    #endif
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Restore \(name)")
        }
    }

    private var priceLookup: some View {
        Section {
            Toggle("Look up a missing price", isOn: $lookUp)
            if lookUp {
                ProjectTextField("Expense", text: $question.title, prompt: "Extra hotel night")
                Text("Pip may search this on the web. Leave out private details.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ProjectTextField("Public price question", text: $question.brief, prompt: "Ask about one unit on a single line", lines: 2...4)
                CurrencyField(text: $question.currency)
                QuantityStepper(quantity: $question.quantity)
                Picker("Applies to", selection: $question.scope) {
                    Text("Whole group").tag("shared")
                    Text("Each person").tag("person")
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                ChangeStatus(chat: chat, failure: failed ? "Couldn’t save this. Check the expense names." : nil, size: .regular)
                Section {
                    ProjectTextField("Scenario", text: $name, prompt: "Leave one day earlier")
                    ProjectTextField("Trade-offs", text: $note)
                    Toggle("Different dates", isOn: $dates)
                    if dates {
                        DatePicker("From", selection: $start, displayedComponents: .date)
                        DatePicker("Through", selection: $end, displayedComponents: .date)
                    }
                } footer: {
                    if dates && ProjectLimits.encodeDay(start) > ProjectLimits.encodeDay(end) {
                        Text("Choose an end date on or after the start date.")
                    }
                }
                ForEach($changes) { $line in
                    Section {
                        ExpenseFields(cost: $line, stage: false)
                        Button("Remove Change") { let id = line.id; changes.removeAll { $0.id == id } }
                            .accessibilityLabel(line.title.isEmpty ? Text("Remove Change") : Text("Remove change for \(line.title)"))
                    }
                }
                Section {
                    ForEach(drops.sorted(), id: \.self) { name in
                        exclusion(name)
                    }
                    Menu("Add Change", systemImage: "plus") {
                        Button("New Expense") {
                            changes.append(Expense(id: UUID().uuidString, title: "", amount: "",
                                                   currency: topic.currency,
                                                   quantity: 1, scope: "shared", stage: "estimated"))
                        }
                        if !options.isEmpty {
                            Section("Replace") {
                                ForEach(options) { item in
                                    Button(item.title) {
                                        var line = item.input
                                        line.id = UUID().uuidString
                                        line.stage = "estimated"
                                        changes.append(line)
                                    }
                                }
                            }
                            Section("Exclude") {
                                ForEach(options) { item in Button(item.title) { drops.insert(item.title) } }
                            }
                        }
                    }.disabled(changes.count + drops.count >= 12)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if changes.count + drops.count + (lookUp ? 1 : 0) >= 12 {
                            Text("Up to 12 cost changes")
                        }
                        Text("The same name replaces an expense. Booked and paid costs always stay.")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                priceLookup
            }
            .formStyle(.grouped)
            .navigationTitle(original == nil ? "New Scenario" : "Edit Scenario").inlineTitle()
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .toolbar {
                EditorToolbar(canSave: valid && !chat.locked, dismiss: dismiss, save: save)
            }
        }
        #if os(macOS)
        .frame(minWidth: 340, idealWidth: 498, minHeight: 320, idealHeight: 512)
        #else
        .withinDisplayRegion()
        #endif
    }

    private func save() {
        let plan = ScenarioPlan(missing: missing, title: name.trimmed, note: note.trimmed.nonEmpty,
                                start: dates ? ProjectLimits.encodeDay(start) : nil, end: dates ? ProjectLimits.encodeDay(end) : nil,
                                costs: changes.isEmpty ? nil : changes.map(\.cleaned), drops: drops.isEmpty ? nil : drops.sorted())
        let edit = ScenarioEdit(id: original?.id, rev: original?.rev, plan: plan)
        Task {
            if await chat.perform("save_scenario", target: topic.id, rev: topic.budget?.rev, scenario: edit) != nil {
                dismiss()
            } else { failed = true }
        }
    }
}
