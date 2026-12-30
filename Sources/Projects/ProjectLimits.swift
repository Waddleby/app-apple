import SwiftUI

extension ProjectLimits {
    private static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func encodeDay(_ date: Date) -> String { day.string(from: date) }
    static func decodeDay(_ text: String?) -> Date? { text.flatMap(day.date(from:)) }
}

struct ProjectLimitsEditor: View {
    let chat: ServerChat
    /// As it was when the form opened. Only requirements changed elsewhere are a conflict, because Pip often changes the rest.
    @State private var topic: WorkTopic
    @Environment(\.dismiss) private var dismiss
    @State private var budget: String
    @State private var basis: String
    @State private var currency: String
    @State private var dates: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var airlines: String
    @State private var lodging: String
    @State private var required: String
    @State private var preferences: String
    @State private var share: Bool
    @State private var problem: String?
    @State private var clear = false

    init(chat: ServerChat, topic: WorkTopic) {
        self.chat = chat
        _topic = State(initialValue: topic)
        let values = topic.limits
        _budget = State(initialValue: values?.budget ?? "")
        _currency = State(initialValue: topic.currency)
        _basis = State(initialValue: values?.basis ?? "total")
        _dates = State(initialValue: values?.start != nil)
        _start = State(initialValue: ProjectLimits.decodeDay(values?.start) ?? .now)
        _end = State(initialValue: ProjectLimits.decodeDay(values?.end) ?? .now.addingTimeInterval(604800))
        _airlines = State(initialValue: values?.airlines ?? "")
        _lodging = State(initialValue: values?.lodging ?? "")
        _required = State(initialValue: values?.required ?? "")
        _preferences = State(initialValue: values?.preferences ?? "")
        _share = State(initialValue: values?.search == true)
    }

    private var filters: Bool { dates || !airlines.isBlank || !lodging.isBlank }
    private var amount: String? { budget.trimmed.nonEmpty?.replacing(",", with: ".") }
    private var value: ProjectLimits {
        ProjectLimits(budget: amount, currency: amount == nil ? nil : currency.trimmed.nonEmpty?.uppercased(),
                      basis: amount == nil ? nil : basis, start: dates ? ProjectLimits.encodeDay(start) : nil,
                      end: dates ? ProjectLimits.encodeDay(end) : nil, airlines: airlines.trimmed.nonEmpty,
                      lodging: lodging.trimmed.nonEmpty, required: required.trimmed.nonEmpty, preferences: preferences.trimmed.nonEmpty,
                      search: filters && share ? true : nil)
    }

    private enum Field { case budget, currency, dates, airlines, lodging, required, preferences, sharing }

    private var warning: (field: Field, message: String)? {
        if let amount {
            guard amount.wholeMatch(of: /(?:0|[1-9][0-9]{0,10})(?:\.[0-9]{1,4})?/) != nil,
                  let number = Decimal(sent: amount), number > 0 else {
                return (.budget, "Enter a positive amount without thousands separators.")
            }
            if value.currency?.wholeMatch(of: /[A-Z]{3}/) == nil { return (.currency, "Enter a three-letter currency code.") }
        }
        if dates && ProjectLimits.encodeDay(end) < ProjectLimits.encodeDay(start) { return (.dates, "Choose an end date on or after the start.") }
        let requirements: [(Field, String)] = [
            (.airlines, airlines), (.lodging, lodging), (.required, required), (.preferences, preferences)
        ]
        for (field, text) in requirements where text.unicodeScalars.count > 160 || text.contains(where: \.isNewline) {
            return (field, "Use up to 160 characters without line breaks.")
        }
        if share && [airlines, lodging].contains(where: { $0.contains("://") || $0.contains(where: { "@{}".contains($0) }) }) {
            return (.sharing, "Remove addresses, URLs and placeholders from shared filters.")
        }
        return nil
    }

    @ViewBuilder private func issue(_ field: Field) -> some View {
        if let warning, warning.field == field { FormIssue(warning.message) }
    }

    private func field(_ label: LocalizedStringKey, text: Binding<String>) -> some View {
        ProjectTextField(label, text: text, lines: 1...4)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem = chat.readProblem?.localizedDescription ?? problem { FormIssue(problem) }
                Section {
                    ProjectTextField("Maximum", text: $budget, prompt: "No limit")
                        .monospacedDigit()
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                    issue(.budget)
                    if amount != nil {
                        CurrencyField(text: $currency)
                        issue(.currency)
                        Picker("Applies to", selection: $basis) {
                            Text("Total").tag("total")
                            Text("Each person").tag("person")
                            Text("Each night").tag("night")
                            Text("Each item").tag("item")
                            Text("Each month").tag("month")
                            Text("Each year").tag("year")
                        }
                    }
                } header: {
                    Text("Budget")
                } footer: {
                    if amount != nil {
                        Text("The budget uses the total and per-person limits. Other units apply to offers in a shortlist.")
                    }
                }
                Section {
                    Toggle("Date range", isOn: $dates)
                    if dates {
                        DatePicker("From", selection: $start, displayedComponents: .date)
                        DatePicker("Through", selection: $end, displayedComponents: .date)
                        issue(.dates)
                    }
                    field("Preferred airlines", text: $airlines)
                    issue(.airlines)
                    field("Accommodation", text: $lodging)
                    issue(.lodging)
                    Toggle("Use travel filters in web searches", isOn: $share)
                        .fixedSize(horizontal: false, vertical: true)
                        .disabled(!filters)
                    issue(.sharing)
                } header: {
                    Text("Dates & Travel")
                } footer: {
                    Text(filters ? "Your budget stays private." : "Add dates, airlines or accommodation first.")
                }
                Section("Other Requirements") {
                    field("Must have", text: $required)
                    issue(.required)
                    field("Preferences", text: $preferences)
                    issue(.preferences)
                }
                if topic.limits != nil {
                    Button("Clear Requirements…", role: .destructive) { clear = true }
                        .disabled(chat.locked)
                        .confirmationDialog("Clear this project’s requirements?", isPresented: $clear, titleVisibility: .visible) {
                            Button("Clear Requirements", role: .destructive) { save(ProjectLimits()) }
                        }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Project Requirements")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .toolbar {
                EditorToolbar(canSave: !chat.locked && warning == nil && value != (topic.limits ?? ProjectLimits()), dismiss: dismiss) {
                    save(value)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, idealWidth: 510, minHeight: 360, idealHeight: 560)
        #endif
    }

    private func save(_ edited: ProjectLimits) {
        guard let current = chat.workspace?.topics.first(where: { $0.id == topic.id }), current.limits == topic.limits else {
            problem = "The requirements changed elsewhere. Copy your edits and reopen this form."
            return
        }
        Task {
            if await chat.perform("set_constraints", target: current.id, rev: current.rev, limits: edited) != nil {
                dismiss()
            } else {
                problem = chat.workProblem == .workConflict ? "This project just changed. Try again." : "Couldn’t save this. Check your changes."
            }
        }
    }
}
