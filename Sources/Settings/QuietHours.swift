import SwiftUI

struct QuietHoursEditor: View {
    let chat: ServerChat
    /// As they were when the form opened, so a change made elsewhere is a conflict.
    @State private var settings: AttentionProfile
    @Environment(\.dismiss) private var dismiss
    @State private var on: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var failed = false

    init(chat: ServerChat, settings: AttentionProfile) {
        self.chat = chat
        _settings = State(initialValue: settings)
        let hours = settings.quietHours
        _on = State(initialValue: hours != nil)
        _start = State(initialValue: Self.date(hours?.start ?? 22 * 60))
        _end = State(initialValue: Self.date(hours?.end ?? 7 * 60))
    }

    // Only the clock matters. The server applies it in its own zone.
    private static func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
    }

    private static func clock(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    private var same: Bool { on && Self.clock(start) == Self.clock(end) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Quiet hours", isOn: $on)
                    if on {
                        DatePicker("From", selection: $start, displayedComponents: .hourAndMinute)
                        DatePicker("To", selection: $end, displayedComponents: .hourAndMinute)
                    }
                    if same { FormIssue("Choose two different times.") }
                    if failed && !chat.changingWork {
                        FormIssue("Couldn’t save the hours. Reopen this form and try again.")
                    }
                } footer: {
                    Text("Only urgent alerts come through. The rest waits for your next brief.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Quiet Hours")
            .inlineTitle()
            .toolbar {
                EditorToolbar(saving: chat.changingWork, canSave: !same, dismiss: dismiss, save: save)
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, idealWidth: 440, minHeight: 260, idealHeight: 300)
        #endif
    }

    private func save() {
        // Equal ends mean no quiet hours.
        let edit = AttentionEdit(mode: "quiet", start: on ? Self.clock(start) : "00:00", end: on ? Self.clock(end) : "00:00")
        Task {
            if await chat.perform("set_attention", rev: settings.rev, attention: edit) != nil { dismiss() } else { failed = true }
        }
    }
}

extension AttentionProfile {
    /// Minutes after midnight, or nothing when quiet hours are off.
    var quietHours: (start: Int, end: Int)? {
        func minutes(_ clock: String) -> Int? {
            let parts = clock.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return nil }
            return parts[0] * 60 + parts[1]
        }
        guard let start = minutes(quietStart), let end = minutes(quietEnd), start != end else { return nil }
        return (start, end)
    }

    var quietLabel: String { quietStart == quietEnd ? "Off" : "\(quietStart)–\(quietEnd)" }
}

extension Model {
    /// The quiet hours this device follows. Until the server has sent them, it stays quiet at night.
    var quietLabel: String { server?.workspace?.attention?.quietLabel ?? "21:00–07:30" }

    func inQuietHours(_ minute: Int) -> Bool {
        guard quiet else { return false }
        guard let attention = server?.workspace?.attention else { return !(450..<1260).contains(minute) }
        guard let hours = attention.quietHours else { return false }
        return hours.start > hours.end ? minute >= hours.start || minute < hours.end : (hours.start..<hours.end).contains(minute)
    }
}
