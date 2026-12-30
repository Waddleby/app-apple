import SwiftUI

func moneyText(_ value: String, _ currency: String) -> String {
    currency + " " + (Decimal(sent: value)?.formatted() ?? value)
}

extension Decimal {
    /// A number as the server writes it, whatever the region of this device.
    init?(sent value: String) { self.init(string: value, locale: Locale(identifier: "en_US_POSIX")) }
}

extension Expense {
    var paymentNote: String? {
        guard let p = payment else { return nil }
        var notes = ["Paid " + moneyText(p.paid, currency)]
        if p.refunded != "0" { notes.append("Refunded " + moneyText(p.refunded, currency)) }
        if p.outstanding != "0" { notes.append("Outstanding " + moneyText(p.outstanding, currency)) }
        return notes.joined(separator: " · ")
    }
}

struct BudgetDetail: View {
    let chat: ServerChat
    let topicID: String
    @State private var editing: Edit?
    @State private var changingParty: WorkTopic?
    @State private var changingLimit: WorkTopic?
    @State private var party = ""
    @State private var failed = false
    private var topic: WorkTopic? { chat.workspace?.topics.first { $0.id == topicID } }

    private struct Edit: Identifiable {
        let id = UUID()
        let topic: WorkTopic
        let cost: Expense
    }

    var body: some View {
        ProjectSheet(title: "Project Budget", preferredHeight: 395) { _ in
            if let topic, let plan = topic.budget {
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: topic.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    AdaptiveRow(spacing: 20, stacked: 4) { controls(topic, people: plan.people) }
                        .disabled(readOnly)
                        .buttonStyle(.borderless)
                    if chat.readProblem != nil {
                        Text("Amounts may be out of date. Refresh to edit.")
                            .foregroundStyle(.secondary)
                    } else if topic.archived {
                        Text("This project is archived. Its budget is read-only.").foregroundStyle(.secondary)
                    } else if failed && !chat.changingWork {
                        Text("Couldn’t save the group size. Try again.").foregroundStyle(.secondary)
                    }
                    if let choice = chat.workspace?.choices?.first(where: { $0.topicId == topic.id }) {
                        ChoiceNotice(chat: chat, choice: choice)
                    }
                    if let first = ProjectLimits.decodeDay(plan.start), let last = ProjectLimits.decodeDay(plan.end), last >= first {
                        ProjectField("Planned dates", (first..<last).formatted(date: .abbreviated, time: .omitted))
                    }
                    ForEach(plan.totals ?? []) { summary in
                        if summary.id != plan.totals?.first?.id { Divider() }
                        summaryView(summary, people: plan.people)
                    }
                    if plan.items.isEmpty {
                        ContentUnavailableView("No expenses yet", systemImage: "creditcard")
                    } else {
                        Divider()
                        Text("Expenses").font(.headline).accessibilityAddTraits(.isHeader)
                        ForEach(plan.items) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Button { editing = Edit(topic: topic, cost: item) } label: {
                                    let split = item.scope == "person" ? "per person × \(item.chargedFor ?? plan.people)" : "shared"
                                    ProjectRow(title: item.title, note: item.paymentNote ?? "\(item.stage.capitalized) · \(item.quantity) × \(moneyText(item.amount, item.currency)) · \(split)",
                                               icon: item.stage == "actual" ? "checkmark.circle" : "circle",
                                               value: moneyText(item.total ?? item.amount, item.currency), showsDisclosure: !readOnly)
                                }.buttonStyle(.plain).disabled(readOnly)
                                if let payment = item.payment {
                                    RecordButton(chat: chat, link: RecordLink(id: payment.recordId, title: item.title), compact: true)
                                        .accessibilityHint("Opens the record for \(item.title).")
                                }
                            }
                        }
                    }
                    Text("Includes deposits and refunds.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView("Budget unavailable", systemImage: "creditcard")
            }
        } actions: {
            Button("Add Expense", systemImage: "plus") {
                guard let topic else { return }
                editing = Edit(topic: topic, cost: Expense(title: "", amount: "", currency: topic.currency, quantity: 1, scope: "shared", stage: "estimated"))
            }.disabled(readOnly)
        }
        .sheet(item: $editing) { edit in ExpenseEditor(chat: chat, topic: edit.topic, original: edit.cost) }
        .sheet(item: $changingLimit) { original in ProjectLimitsEditor(chat: chat, topic: original) }
        .alert("Group Size", isPresented: $changingParty.isPresent(), presenting: changingParty) { original in
            TextField("People", text: $party)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                guard let value = Int(party) else { return }
                Task { failed = await chat.perform("set_people", target: topicID, rev: original.budget?.rev,
                                                   expense: CostEdit(people: value)) == nil }
            }.disabled(readOnly || !(1...10000).contains(Int(party) ?? 0))
        } message: { _ in Text("Changes per-person forecasts. Booked and paid amounts stay.") }
    }

    private var readOnly: Bool {
        topic?.budget == nil || topic?.archived != false || chat.locked
    }

    @ViewBuilder private func controls(_ topic: WorkTopic, people: Int) -> some View {
        Button {
            party = String(people)
            changingParty = topic
        } label: {
            Label(people == 1 ? "1 person" : "\(people) people", systemImage: "person.2")
                .rowTapTarget()
        }
        .accessibilityHint("Edit group size.")
        Button { changingLimit = topic } label: {
            Text("Edit Limit").rowTapTarget()
        }
    }

    private func summaryView(_ row: ProjectBudget.Summary, people: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ProjectField("Forecast", moneyText(row.forecast, row.currency))
                .font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if let cap = row.ceiling, let remaining = row.remaining {
                let formatted = moneyText(String(remaining.drop(while: { $0 == "-" })), row.currency)
                let over = remaining.hasPrefix("-")
                ProjectField("Limit", moneyText(cap, row.currency))
                if let limit = Double(cap), limit > 0, let forecast = Double(row.forecast) {
                    let share = forecast / limit
                    ProgressView(value: min(1, share))
                        .tint(over ? .orange : .accentColor)
                        .accessibilityLabel("Forecast as a share of the limit")
                        .accessibilityValue(Text(share, format: .percent))
                }
                ProjectField(over ? "Over budget" : "Remaining", formatted)
                    .fontWeight(over ? .bold : .medium)
            }
            if people > 1 { ProjectField("Per person", moneyText(row.perPerson, row.currency)) }
            ForEach([("Estimated", row.estimated), ("Selected", row.selected), ("Committed", row.committed), ("Actual", row.actual)], id: \.0) { title, value in
                if value != "0" { ProjectField(title, moneyText(value, row.currency)).font(.callout) }
            }
        }.monospacedDigit()
    }
}

struct ExpenseFields: View {
    @Binding var cost: Expense
    var stage = true

    var body: some View {
        ProjectTextField("Expense", text: $cost.title, prompt: "Train tickets")
        ProjectTextField("Price per unit", text: $cost.amount, prompt: "0.00")
            .monospacedDigit()
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
        CurrencyField(text: $cost.currency)
        QuantityStepper(quantity: $cost.quantity)
        Picker("Applies to", selection: $cost.scope) {
            Text("Shared by group").tag("shared")
            Text("Each person").tag("person")
        }
        if stage {
            Picker("Stage", selection: $cost.stage) {
                Text("Estimated").tag("estimated")
                Text("Selected").tag("selected")
                Text("Committed").tag("committed")
                Text("Actual").tag("actual")
            }
        }
    }
}

extension Expense {
    var cleaned: Expense {
        var line = input
        line.title = title.trimmed
        line.amount = amount.trimmed.replacing(",", with: ".")
        line.currency = currency.trimmed.uppercased()
        return line
    }
    var valid: Bool {
        !title.isEmpty && title.unicodeScalars.count <= 100 && !title.contains(where: \.isNewline) &&
            currency.wholeMatch(of: /[A-Z]{3}/) != nil &&
            amount.wholeMatch(of: /(?:0|[1-9][0-9]{0,10})(?:\.[0-9]{1,4})?/) != nil
    }
}

private struct ExpenseEditor: View {
    let chat: ServerChat
    let topic: WorkTopic
    let original: Expense
    @Environment(\.dismiss) private var dismiss
    @State private var cost: Expense
    @State private var removing = false
    @State private var failed = false

    init(chat: ServerChat, topic: WorkTopic, original: Expense) {
        self.chat = chat
        self.topic = topic
        self.original = original
        _cost = State(initialValue: original.input)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ExpenseFields(cost: $cost)
                } footer: {
                    Text("Quantity means rooms or nights, for example. “Each person” multiplies by the group size.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                ChangeStatus(chat: chat, failure: failed ? "Is there already an expense with this name?" : nil, size: .regular)
                if original.id != nil {
                    Section {
                        Button("Remove Expense…", role: .destructive) { removing = true }
                            .disabled(chat.locked)
                            .confirmationDialog("Remove “\(original.title)” from the budget?", isPresented: $removing, titleVisibility: .visible) {
                                Button("Remove Expense", role: .destructive) { submit(remove: true) }
                                    .disabled(chat.locked)
                            }
                    }
                }
            }.formStyle(.grouped)
            .navigationTitle(original.id == nil ? "New Expense" : "Edit Expense")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .toolbar {
                EditorToolbar(canSave: cost.cleaned.valid && !chat.locked, dismiss: dismiss) { submit(remove: false) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 340, idealWidth: 465, minHeight: 320, idealHeight: 445)
        #endif
    }

    private func submit(remove: Bool) {
        let edit = CostEdit(id: original.id, cost: remove ? nil : cost.cleaned)
        Task {
            if await chat.perform(remove ? "remove_cost" : "save_cost", target: topic.id, rev: topic.budget?.rev, expense: edit) != nil {
                dismiss()
            } else { failed = true }
        }
    }
}
