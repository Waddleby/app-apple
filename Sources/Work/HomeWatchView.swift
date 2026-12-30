import SwiftUI

struct RoutineSection: View {
    let chat: ServerChat
    @Environment(Model.self) private var model
    @State private var describing = false
    @State private var request = ""
    @State private var occupied = false

    var body: some View {
        Section("Home Routines") {
            ForEach(chat.workspace?.watches ?? []) { WatchButton(chat: chat, item: $0) }
            Button("Describe a routine…", systemImage: "plus") { describing = true }
                .disabled(chat.readProblem != nil)
        }
        .sheet(isPresented: $describing) {
            NavigationStack {
                Form {
                    if occupied {
                        Label("Finish your draft in Main Chat first.", systemImage: "exclamationmark.circle")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Section {
                        routineField("When should Pip let you know?", text: $request, prompt: Text("Describe a routine"), rows: 4...8)
                    } footer: {
                        Text("For example, “When I leave, tell me if a window has been open for ten minutes unless someone is still home.”")
                    }
                    Text("Routines can notify you, but can’t control devices.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .formStyle(.grouped)
                .navigationTitle("Home Routine").inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { describing = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Open in Chat") {
                            guard chat.prepareMainDraft("Set up a Home Assistant routine. " + request) else {
                                occupied = true
                                return
                            }
                            model.select(.chat)
                            request = ""
                            occupied = false
                            describing = false
                        }.disabled(request.trimmed.isEmpty)
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 340, idealWidth: 462, minHeight: 300, idealHeight: 380)
            #endif
        }
    }
}

struct WatchButton: View {
    let chat: ServerChat
    let item: HomeWatch
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.body.weight(.medium))
                        Group {
                            if item.paused { Text("Paused") }
                            else if let last = item.last { Text("Last matched \(last.formatted())") }
                            else { Text("Waiting for a match") }
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                        if let options = item.routine {
                            Text(options.assess == nil ? "Checked locally" : "Local match, then Pip reviews")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(nil).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: item.paused ? "pause.circle" : "house.and.flag")
                        .foregroundStyle(item.paused ? Color.secondary : Color.accentColor)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 5)
            #if os(iOS)
            .frame(minHeight: 44)
            #endif
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit home routine")
        .sheet(isPresented: $editing) { WatchEditor(chat: chat, item: item) }
    }
}

@MainActor
private func routineField(_ label: LocalizedStringKey, text: Binding<String>, prompt: Text,
                          rows: ClosedRange<Int> = 1...1, expression: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 5) {
        Text(label).font(.subheadline.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
        TextField(label, text: text, prompt: prompt, axis: rows.upperBound > 1 ? .vertical : .horizontal)
            .labelsHidden()
            .lineLimit(rows)
            .font(expression ? .body.monospaced() : .body)
            .autocorrectionDisabled(expression)
            #if os(iOS)
            .textInputAutocapitalization(expression ? .never : .sentences)
            .frame(minHeight: 44)
            #endif
    }
}

private struct WatchEditor: View {
    let chat: ServerChat
    /// As it was when the form opened, so a change made elsewhere is a conflict.
    @State private var item: HomeWatch
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var rules: String
    @State private var hold: String
    @State private var cooldown: String
    @State private var expires: Bool
    @State private var end: Date
    @State private var matchAny: Bool
    @State private var guards: String
    @State private var unless: String
    @State private var transition: String
    @State private var window: String
    @State private var days: String
    @State private var assess: String
    @State private var advanced: Bool
    @State private var deleting = false

    init(chat: ServerChat, item: HomeWatch) {
        self.chat = chat
        _item = State(initialValue: item)
        let routine = item.routine
        let exceptions = [routine?.guards, routine?.unless].compactMap { $0 }.joined()
        _title = State(initialValue: item.title)
        _rules = State(initialValue: item.conditions.joined(separator: "\n"))
        _hold = State(initialValue: item.hold == 0 ? "" : Self.duration(item.hold))
        _cooldown = State(initialValue: Self.duration(item.cooldown))
        _expires = State(initialValue: item.expires != nil)
        _end = State(initialValue: item.expires ?? Date.now.addingTimeInterval(86400))
        _matchAny = State(initialValue: routine?.match == "any")
        _guards = State(initialValue: routine?.guards?.joined(separator: "\n") ?? "")
        _unless = State(initialValue: routine?.unless?.joined(separator: "\n") ?? "")
        _transition = State(initialValue: routine?.transition ?? "")
        _window = State(initialValue: routine?.window ?? "")
        _days = State(initialValue: routine?.days ?? "daily")
        _assess = State(initialValue: routine?.assess ?? "")
        _advanced = State(initialValue: !exceptions.isEmpty || routine?.transition?.nonEmpty != nil || routine?.window?.nonEmpty != nil
                          || (routine?.days ?? "daily") != "daily")
    }

    private func lines(_ text: String) -> [String]? {
        let list = text.components(separatedBy: .newlines).compactMap(\.trimmed.nonEmpty)
        return list.isEmpty ? nil : list
    }

    private var options: RoutineOptions {
        RoutineOptions(match: matchAny ? "any" : nil, guards: lines(guards), unless: lines(unless),
                       transition: transition.trimmed.nonEmpty, window: window.trimmed.nonEmpty,
                       days: days == "daily" ? nil : days, assess: assess.trimmed.nonEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let error = chat.readProblem ?? chat.workProblem {
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                }
                fields.disabled(chat.locked)
            }
            .formStyle(.grouped)
            .navigationTitle("Edit Home Routine")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(chat.changingWork)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if chat.changingWork {
                        ProgressView().accessibilityLabel("Updating")
                    } else {
                        Button("Save") { apply("edit_watch") }
                            .disabled(chat.readProblem != nil || title.isBlank || rules.isBlank)
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, idealWidth: 500, minHeight: 360, idealHeight: 560)
        #endif
    }

    @ViewBuilder private var fields: some View {
        Section {
            routineField("Alert title", text: $title, prompt: Text("Required"))
            Picker("Match", selection: $matchAny) {
                Text("All conditions").tag(false)
                Text("Any condition").tag(true)
            }
            routineField("Conditions", text: $rules, prompt: Text("sensor.office > 24"), rows: 2...8, expression: true)
        } footer: {
            Text("One condition per line, like sensor.office > 24. For a silent sensor, use only sensor.office stale 20m.")
        }
        Section {
            routineField("Hold time", text: $hold, prompt: Text("None"), expression: true)
            routineField("Minimum time between alerts", text: $cooldown, prompt: Text("1h"), expression: true)
            Toggle("End automatically", isOn: $expires)
            if expires {
                #if os(iOS)
                DatePicker("End date", selection: $end, in: Date.now..., displayedComponents: .date)
                DatePicker("End time", selection: $end, in: Date.now..., displayedComponents: .hourAndMinute)
                #else
                DatePicker("End", selection: $end, in: Date.now...)
                #endif
            }
        } footer: {
            Text("How long the conditions must stay true, like 30s, 10m or 1h.")
        }
        Section {
            DisclosureGroup("Timing and exceptions", isExpanded: $advanced) {
                routineField("Only when this becomes true", text: $transition, prompt: Text("Optional"), expression: true)
                routineField("Require all", text: $guards, prompt: Text("One condition per line"), rows: 1...8, expression: true)
                routineField("Unless any", text: $unless, prompt: Text("One condition per line"), rows: 1...8, expression: true)
                Picker("Days", selection: $days) {
                    Text("Every day").tag("daily")
                    Text("Weekdays").tag("weekdays")
                    Text("Weekends").tag("weekends")
                }
                routineField("Local hours", text: $window, prompt: Text("07:00-21:00"), expression: true)
                Text("Checked after the hold time, in server time.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        Section {
            routineField("Question for Pip", text: $assess, prompt: Text("Optional"), rows: 1...4)
        } footer: {
            Text("Leave blank to always get the alert. With a question, Pip checks each match first.")
        }
        Section {
            Button(item.paused ? "Resume Routine" : "Pause Routine") { apply(item.paused ? "resume_watch" : "pause_watch") }
            Button("Delete Routine", role: .destructive) { deleting = true }
                .confirmationDialog("Delete “\(item.title)”?", isPresented: $deleting, titleVisibility: .visible) {
                    Button("Delete Routine", role: .destructive) { apply("delete_watch") }
                }
        }
    }

    private static func duration(_ seconds: Int) -> String {
        if seconds > 0 && seconds.isMultiple(of: 3600) { return "\(seconds / 3600)h" }
        if seconds > 0 && seconds.isMultiple(of: 60) { return "\(seconds / 60)m" }
        return "\(seconds)s"
    }

    private func apply(_ action: String) {
        Task {
            let edit = action == "edit_watch"
            if await chat.perform(action, target: item.id, rev: item.rev, title: edit ? title : nil,
                                  status: edit ? hold : nil, answer: edit ? lines(rules)?.joined(separator: "\n") : nil,
                                  at: edit && expires ? end : nil, cooldown: edit ? cooldown : nil, routine: edit ? options : nil) != nil { dismiss() }
        }
    }
}
