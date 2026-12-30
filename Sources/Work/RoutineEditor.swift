import SwiftUI

struct RoutineEditor: View {
    let chat: ServerChat
    let original: BriefPlan?
    @Environment(\.dismiss) private var dismiss
    @State private var area: String
    @State private var topic: String
    @State private var title: String
    @State private var trigger: String
    @State private var focus: String
    @State private var condition: String
    @State private var window: String
    @State private var delivery: String
    @State private var days: Set<String>
    @State private var sections: [String]
    @State private var hour: Int
    @State private var minute: Int
    @State private var result: String?
    @ScaledMetric(relativeTo: .callout) private var dayWidth: CGFloat = 60

    private static let week = ["mon","tue","wed","thu","fri","sat","sun"]
    private static let dayNames = ["mon": "Monday", "tue": "Tuesday", "wed": "Wednesday",
        "thu": "Thursday", "fri": "Friday", "sat": "Saturday", "sun": "Sunday"]
    private static let labels = ["tasks":"Next steps","decisions":"Waiting for you","completed":"Completed work",
        "calendar":"Calendar","reminders":"Reminders","deadlines":"Deadlines","updates":"Recent updates","follow_up":"Follow-through","conflicts":"Across projects"]

    init(chat: ServerChat, plan: BriefPlan? = nil) {
        self.chat = chat
        original = plan
        _area = State(initialValue: plan?.area ?? "")
        _topic = State(initialValue: plan?.topicId ?? chat.account.chatId)
        _title = State(initialValue: plan?.title ?? "")
        _trigger = State(initialValue: plan?.trigger ?? "schedule")
        _focus = State(initialValue: plan?.focus ?? "")
        _condition = State(initialValue: plan?.condition ?? "")
        _window = State(initialValue: plan?.window ?? "today")
        _delivery = State(initialValue: plan?.delivery ?? "changes")
        _days = State(initialValue: Set(plan?.days ?? Array(Self.week.prefix(5))))
        _sections = State(initialValue: plan?.sections ?? ["decisions","tasks"])
        _hour = State(initialValue: Int(plan?.at.prefix(2) ?? "08") ?? 8)
        _minute = State(initialValue: Int(plan?.at.suffix(2) ?? "30") ?? 30)
    }

    private var global: Bool { topic == chat.account.chatId }
    private var scheduled: Bool { trigger == "schedule" }
    private var valid: Bool {
        !title.trimmed.isEmpty && title.unicodeScalars.count <= 80 &&
            focus.unicodeScalars.count <= 240 && !sections.isEmpty && (!scheduled || !days.isEmpty) && !chat.changingWork
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $title, prompt: Text("Routine name (required)"))
                    if title.unicodeScalars.count > 80 {
                        warning("Shorten the name to 80 characters or fewer.")
                    } else if !title.isEmpty && title.trimmed.isEmpty {
                        warning("Enter a routine name.")
                    }
                    if original != nil {
                        LabeledContent("Conversation") {
                            Text(verbatim: chat.topicTitle(topic)).fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Picker("Conversation", selection: $topic) {
                            Text("Main Chat").tag(chat.account.chatId)
                            ForEach(chat.workspace?.topics.filter { !$0.archived } ?? []) { Text(verbatim: $0.title).tag($0.id) }
                        }
                    }
                    if global {
                        Picker("Area", selection: $area) {
                            Text("All areas").tag("")
                            ForEach(chat.areaKeys, id: \.self) { Text(areaTitle($0)).tag($0) }
                        }
                        if !area.isEmpty {
                            Text("Only confirmed projects and calendar events that belong to them.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    if let original, original.nextAt == nil {
                        Label("This routine will stay paused after you save.", systemImage: "pause.circle")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Picker("Run", selection: $trigger) {
                        Text("On a schedule").tag("schedule")
                        Text("When items change").tag("change")
                        if global { Text("\(chat.workspace?.attention?.meetingLead ?? 15) minutes before meetings").tag("meeting") }
                    }
                    if scheduled { timing }
                    Picker("Only if", selection: $condition) {
                        Text("Any matching item").tag("")
                        Text("A decision is pending").tag("decision")
                        Text("A task is available").tag("task")
                        Text("A deadline is due").tag("deadline")
                        if global { Text("Calendar has events").tag("calendar") }
                    }
                }
                Section("Include") {
                    if sections.isEmpty { warning("Choose at least one item to include.") }
                    ForEach(["decisions","tasks","calendar","deadlines","reminders","completed","follow_up","conflicts","updates"].filter {
                        global || !["calendar","conflicts"].contains($0)
                    }, id:\.self) { key in
                        let required = key == "calendar" && trigger == "meeting"
                        Toggle(required ? "Calendar (required)" : (Self.labels[key] ?? key), isOn: Binding(get: { sections.contains(key) },set: { on in
                            if on { sections.append(key) } else { sections.removeAll { $0 == key } }
                        })).disabled(required)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if trigger != "meeting" {
                        Picker("Dated items", selection: $window) {
                            Text("Today").tag("today")
                            Text("Tomorrow").tag("tomorrow")
                        }
                    }
                    if scheduled {
                        Picker("Show", selection: $delivery) {
                            Text("Changes only").tag("changes")
                            Text("Full recap").tag("always")
                        }
                    }
                }
                Section {
                    TextField("What should Pip focus on?", text: $focus, axis:.vertical).lineLimit(2...4)
                    if focus.unicodeScalars.count > 240 {
                        warning("Shorten the focus to 240 characters or fewer.")
                    }
                    Button("Post Preview in \(chat.topicTitle(topic))") { submit(preview:true) }
                        .buttonStyle(.textRow).disabled(!valid)
                    if let result {
                        Text(verbatim: result).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: { Text("Recommendation") } footer: {
                    Text("The preview sends no notification.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(original == nil ? "New Routine" : "Edit Routine")
            .inlineTitle()
            .toolbar {
                EditorToolbar(saving: chat.changingWork, canSave: valid, dismiss: dismiss) { submit(preview: false) }
            }
            .onChange(of: topic) {
                if !global {
                    area = ""
                    sections.removeAll { ["calendar","conflicts"].contains($0) }
                    if trigger == "meeting" { trigger = "schedule" }
                    if condition == "calendar" { condition = "" }
                }
            }
            .onChange(of: trigger) {
                if trigger == "meeting" && !sections.contains("calendar") { sections.insert("calendar",at:0) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, idealWidth: 486, minHeight: 400, idealHeight: 640)
        #endif
    }

    @ViewBuilder private var timing: some View {
        AdaptivePair(stacked: 4) { Text("Server time") } trailing: { timePickers }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { dayButtons }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: dayWidth), spacing: 4)], spacing: 8) {
                dayButtons
            }
        }
        if days.isEmpty { warning("Choose at least one day.") }
    }

    private var timePickers: some View {
        HStack(spacing: 4) {
            Picker("Hour", selection: $hour) { ForEach(0..<24, id: \.self) { Text($0, format: .number.precision(.integerLength(2))).tag($0) } }
            Text(":").accessibilityHidden(true)
            Picker("Minute", selection: $minute) { ForEach(0..<60, id: \.self) { Text($0, format: .number.precision(.integerLength(2))).tag($0) } }
        }
        .pickerStyle(.menu).labelsHidden().monospacedDigit()
    }

    private var dayButtons: some View {
        ForEach(Self.week, id: \.self) { day in
            let selected = days.contains(day)
            Button {
                if !days.insert(day).inserted { days.remove(day) }
            } label: {
                VStack(spacing: 4) {
                    Text(day.capitalized).font(.callout.weight(.medium))
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                }
                .frame(minWidth: ProjectRow.minimumHeight, maxWidth: .infinity, minHeight: ProjectRow.minimumHeight)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Self.dayNames[day] ?? day)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private func warning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(.callout).fixedSize(horizontal: false, vertical: true)
    }

    private func submit(preview: Bool) {
        let edit = RoutineEdit(area: area.isEmpty ? nil : area, action: original == nil ? "create" : "update", id: original?.id, rev: original?.rev,
            title: title.trimmed, trigger: trigger,
            at: scheduled ? String(format:"%02d:%02d",hour,minute) : nil,
            days: scheduled ? Self.week.filter(days.contains) : nil, window: trigger == "meeting" ? "today" : window,
            sections: sections, condition: condition, delivery: scheduled ? delivery : "changes",
            focus: focus.split(whereSeparator: \.isNewline).joined(separator:" ").trimmingCharacters(in:.whitespaces))
        result = nil
        Task {
            let destination = chat.topicTitle(topic)
            if await chat.perform(preview ? "preview_brief":"save_brief", target:topic, brief:edit) == nil {
                let action = preview ? "Couldn’t post the preview." : "Couldn’t save the routine."
                result = action + " " + (chat.workProblem?.localizedDescription ?? "Check your connection and try again.")
            } else if preview { result = "Preview posted to \(destination)." }
            else { dismiss() }
        }
    }
}
