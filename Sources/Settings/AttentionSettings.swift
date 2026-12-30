import SwiftUI

struct AttentionSettings: View {
    let chat: ServerChat
    let settings: AttentionProfile

    private var schedule: String {
        let days = AttentionProfile.week.filter(settings.days.contains)
        let label = days == AttentionProfile.week ? "Every day" : days == Array(AttentionProfile.week.prefix(5)) ? "Weekdays"
            : days.map(\.capitalized).joined(separator: ", ")
        return "\(label) · \(settings.start)–\(settings.end)"
    }

    var body: some View {
        Section("Your hours") {
            EditorRow {
                ProjectRow(title: "Work hours", note: schedule, icon: "clock",
                           value: settings.hoursSet == false ? (settings.adaptive == true ? "Learning" : "Default") : nil)
            } editor: {
                WorkHoursEditor(chat: chat, settings: settings)
            }
            EditorRow {
                ProjectRow(title: "Quiet hours", note: settings.quietLabel, icon: "moon")
            } editor: {
                QuietHoursEditor(chat: chat, settings: settings)
            }
        }
        if let codes = LoginCodes(rawValue: settings.loginCodes) {
            Section("Privacy") {
                EditorRow {
                    ProjectRow(title: "Login codes", note: codes.title, icon: "key")
                } editor: {
                    LoginCodesEditor(chat: chat, settings: settings, choice: codes)
                }
            }
        }
        Section("Notification rules") {
            ForEach(settings.areas.keys.sorted(), id: \.self) { area in
                if let rule = settings.areas[area], let mode = DeliveryMode(rawValue: rule.mode), mode != .anytime {
                    EditorRow {
                        ProjectRow(title: areaTitle(area), note: [mode.title, rule.digest].compactMap { $0?.nonEmpty }.joined(separator: " · "),
                                   icon: LifeArea(rawValue: area)?.symbol ?? "tag")
                    } editor: {
                        NotificationRuleEditor(chat: chat, settings: settings, area: area)
                    }
                }
            }
            EditorRow {
                Label("Add Rule…", systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: ProjectRow.minimumHeight, alignment: .leading)
                    .contentShape(.rect)
            } editor: {
                NotificationRuleEditor(chat: chat, settings: settings, area: nil)
            }
            .foregroundStyle(.tint)
        }
        if let changes = settings.learned, !changes.isEmpty {
            Section("What I learned") {
                ForEach(changes) { change in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: change.text).fixedSize(horizontal: false, vertical: true)
                        Button("Undo") {
                            Task { await chat.perform("undo_adaptation", target: change.id) }
                        }
                        .buttonStyle(.borderless)
                        .disabled(chat.changingWork)
                        .accessibilityLabel("Undo this preference")
                    }
                }
            }
        }
    }
}

private struct EditorRow<Row: View, Editor: View>: View {
    @ViewBuilder let row: Row
    @ViewBuilder let editor: () -> Editor
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: { row }
            .buttonStyle(.plain)
            .sheet(isPresented: $editing, content: editor)
    }
}
