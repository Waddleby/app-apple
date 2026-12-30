import SwiftUI

enum DeliveryMode: String, CaseIterable {
    case work, personal, anytime, workBriefs = "work_briefs"

    var title: String {
        switch self {
        case .workBriefs: "Morning and lunch briefs"
        case .work: "During work hours"
        case .personal: "After work"
        case .anytime: "No timing rule"
        }
    }

    var detail: String {
        switch self {
        case .workBriefs: "Routine updates come when work starts and at lunch. Important ones come right away."
        case .work: "Routine updates wait for work hours. Important ones come right away."
        case .personal: "Routine updates wait until after work. Important ones come right away."
        case .anytime: "No rule for this area."
        }
    }
}

extension AttentionProfile {
    static let week = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
}

struct WorkHoursEditor: View {
    let chat: ServerChat
    /// As they were when the form opened, so a change made elsewhere is a conflict.
    @State private var settings: AttentionProfile
    @State private var start: String
    @State private var end: String
    @State private var days: Set<String>
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    init(chat: ServerChat, settings: AttentionProfile) {
        self.chat = chat
        _settings = State(initialValue: settings)
        _start = State(initialValue: settings.start)
        _end = State(initialValue: settings.end)
        _days = State(initialValue: Set(settings.days))
    }

    private var timeIssue: String? {
        guard [start, end].allSatisfy({ $0.wholeMatch(of: /([01][0-9]|2[0-3]):[0-5][0-9]/) != nil }) else {
            return "Enter both times in 24-hour format, like 09:00."
        }
        return start < end ? nil : "End must be later than start on the same day."
    }

    var body: some View {
        NavigationStack {
            Form {
                if failed { SaveProblem(chat: chat, settings: settings) }
                Section {
                    timeField("Start", text: $start, example: "09:00")
                    timeField("End", text: $end, example: "17:00")
                    if let timeIssue { FormIssue(timeIssue) }
                } footer: { Text("In server time.") }
                Section("Workdays") {
                    if days.isEmpty { FormIssue("Choose at least one workday.") }
                    ForEach(AttentionProfile.week, id: \.self) { day in
                        Toggle(day.capitalized, isOn: Binding { days.contains(day) } set: { on in
                            if on { days.insert(day) } else { days.remove(day) }
                        })
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Work Hours")
            .inlineTitle()
            .toolbar {
                EditorToolbar(saving: chat.changingWork, canSave: !days.isEmpty && timeIssue == nil, dismiss: dismiss, save: save)
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, idealWidth: 480, minHeight: 340, idealHeight: 540)
        #endif
    }

    private func timeField(_ title: LocalizedStringKey, text: Binding<String>, example: String) -> some View {
        LabeledContent(title) {
            TextField(title, text: text, prompt: Text(example))
                .labelsHidden()
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                #if os(iOS)
                .keyboardType(.numbersAndPunctuation)
                #endif
        }
    }

    private func save() {
        let edit = AttentionEdit(mode: "hours", days: AttentionProfile.week.filter(days.contains), start: start, end: end)
        Task {
            if await chat.perform("set_attention", rev: settings.rev, attention: edit) != nil { dismiss() } else { failed = true }
        }
    }
}

/// When the updates of one area arrive. Without an area it makes a new rule.
struct NotificationRuleEditor: View {
    let chat: ServerChat
    let area: String?
    /// As they were when the form opened, so a change made elsewhere is a conflict.
    @State private var settings: AttentionProfile
    @State private var typedArea: String
    @State private var mode: DeliveryMode
    @State private var digest: String
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    init(chat: ServerChat, settings: AttentionProfile, area: String?) {
        self.chat = chat
        self.area = area
        let rule = area.flatMap { settings.areas[$0] }
        _settings = State(initialValue: settings)
        _typedArea = State(initialValue: area ?? "")
        _mode = State(initialValue: rule.flatMap { DeliveryMode(rawValue: $0.mode) } ?? .work)
        _digest = State(initialValue: rule?.digest ?? "")
    }

    private var name: String { typedArea.lowercased().trimmingCharacters(in: .whitespaces) }

    private var areaIssue: String? {
        if let issue = areaNameIssue(name) { return issue }
        if area == nil, let existing = settings.areas[name], existing.mode != "anytime" { return "Edit the existing rule for this area." }
        return nil
    }

    private var briefTooLong: Bool { digest.unicodeScalars.count > 80 }

    var body: some View {
        NavigationStack {
            Form {
                if failed { SaveProblem(chat: chat, settings: settings) }
                Section {
                    if area == nil {
                        areaChoice
                    } else {
                        Text(verbatim: areaTitle(name)).font(.headline).fixedSize(horizontal: false, vertical: true)
                    }
                    if let areaIssue, !typedArea.isEmpty { FormIssue(areaIssue) }
                }
                Section {
                    Picker("Notifications", selection: $mode) {
                        // A new rule can't start as no rule.
                        ForEach(DeliveryMode.allCases.filter { area != nil || $0 != .anytime }, id: \.self) {
                            Text($0.title).fixedSize(horizontal: false, vertical: true).tag($0)
                        }
                    }
                    #if os(iOS)
                    .pickerStyle(.inline)
                    #endif
                } footer: { Text(mode.detail) }
                if mode != .anytime {
                    Section {
                        nameField("Brief name (optional)", text: $digest, example: "Updates")
                        if briefTooLong { FormIssue("Shorten the brief name to 80 characters or fewer.") }
                    } footer: {
                        Text("Updates that waited arrive in this brief.")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(area == nil ? "New Rule" : "Edit Rule")
            .inlineTitle()
            .toolbar {
                EditorToolbar(title: mode == .anytime ? "Remove Rule" : "Save", saving: chat.changingWork,
                              canSave: areaIssue == nil && (mode == .anytime || !briefTooLong), dismiss: dismiss, save: save)
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, idealWidth: 480, minHeight: 340, idealHeight: 380)
        #endif
    }

    @ViewBuilder private var areaChoice: some View {
        let available = settings.areas.filter { $0.value.mode == "anytime" }.keys.sorted()
        if !available.isEmpty {
            Menu("Choose an existing area") {
                ForEach(available, id: \.self) { key in
                    Button(areaTitle(key)) { typedArea = key }
                }
            }
        }
        nameField("Area", text: $typedArea, example: "Volunteering")
    }

    private func nameField(_ title: LocalizedStringKey, text: Binding<String>, example: String) -> some View {
        let field = TextField(title, text: text, prompt: Text(example))
        #if os(iOS)
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.medium)).accessibilityHidden(true)
            field.labelsHidden().frame(minHeight: 44)
        }
        #else
        return field
        #endif
    }

    private func save() {
        let edit = AttentionEdit(mode: mode.rawValue, area: name, digest: mode == .anytime ? nil : digest.trimmingCharacters(in: .whitespaces))
        Task {
            if await chat.perform("set_attention", rev: settings.rev, attention: edit) != nil { dismiss() } else { failed = true }
        }
    }
}

private struct SaveProblem: View {
    let chat: ServerChat
    let settings: AttentionProfile

    private var text: String {
        if chat.readProblem != nil { return "Not sure this was saved. Check your connection." }
        return chat.workspace?.attention?.rev != settings.rev ? "Settings changed. Reopen this form."
            : "Couldn’t save changes. Check the values and try again."
    }

    var body: some View {
        if !chat.changingWork { FormIssue(text) }
    }
}
