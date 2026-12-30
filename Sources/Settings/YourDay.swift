import SwiftUI

/// How much Pip does without being asked. The web settings use the same names and words.
enum Pace: String, CaseIterable {
    case quiet = "Quiet", balanced = "Balanced", proactive = "Proactive"

    var detail: String {
        switch self {
        case .quiet: "Answers when you ask. Reminders and app alerts still arrive."
        case .balanced: "Writes briefs, does research and checks projects every six hours."
        case .proactive: "Checks projects every hour and follows up on decisions."
        }
    }
}

/// The owner's day on the server, in the order the web settings show it.
struct YourDay: View {
    @Environment(Model.self) private var model

    var body: some View {
        SettingsForm {
            if let chat = model.server, let workspace = chat.workspace {
                PaceSettings(chat: chat, level: workspace.initiative, paused: workspace.paused == true)
                    .disabled(model.readOnly || chat.changingWork)
                if let settings = workspace.attention {
                    AttentionSettings(chat: chat, settings: settings)
                        .disabled(model.readOnly || chat.changingWork)
                }
            } else {
                Section { Text("Connect in Server settings to manage your day.").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Your Day").inlineTitle()
    }
}

private struct PaceSettings: View {
    let chat: ServerChat
    let level: String?
    let paused: Bool
    @Environment(Model.self) private var model

    var body: some View {
        Section {
            // While paused the server reports the lowest level, not the saved one.
            if paused {
                Text("Paused. Resume background work to change this.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if let current = level.flatMap(Pace.init) {
                Picker("What \(model.name) does by itself", selection: Binding(get: { current }, set: { value in
                    guard value != current else { return }
                    Task { await chat.perform("initiative", title: value.rawValue) }
                })) {
                    ForEach(Pace.allCases, id: \.self) { pace in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pace.rawValue)
                            Text(pace.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .tag(pace)
                    }
                }
                .labelsHidden()
                #if os(macOS)
                .pickerStyle(.radioGroup)
                #else
                .pickerStyle(.inline)
                #endif
            }
        } header: {
            Text("What \(model.name) does by itself")
        } footer: {
            Text("Changes in your accounts always need your approval.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
