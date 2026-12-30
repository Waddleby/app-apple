#if os(macOS)
import SwiftUI

/// The bird in the menu bar.
struct QuickMenu: View {
    @Environment(Model.self) private var model
    @Environment(\.openWindow) private var open

    private var status: String {
        if let chat = model.server, chat.mode == nil, chat.readProblem == nil { return chat.status }
        return model.stateName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Companion(palette: model.plumage, custom: model.photo, state: model.displayedState, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.name).font(.headline)
                    Text(status).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .padding(.horizontal, 4)
            if let live = model.call.live, !live.closed {
                Divider().padding(.vertical, 4)
                Text("Call · \(model.call.doing)").font(.callout.weight(.medium)).padding(.horizontal, 8)
                Button(live.micOn ? "Mute" : "Unmute", systemImage: live.micOn ? "microphone.slash" : "microphone") { live.toggleMic() }
                Button("End Call", systemImage: "phone.down") { model.call.end(model) }
            }
            Divider().padding(.vertical, 4)
            if let chat = model.server {
                Button("Main Chat", systemImage: "bubble.left") { show(.chat) }
                Button(chat.inboxCount > 0 ? "For You (\(chat.inboxCount) waiting)" : "For You", systemImage: "tray") { show(.forYou) }
                Button("Tasks", systemImage: "checklist") { show(.tasks) }
                Button("Artifacts", systemImage: "square.stack.3d.up") { show(.artifacts) }
                Button("Linked Apps", systemImage: "square.grid.2x2") { show(.apps) }
                Button("Activity", systemImage: "waveform.path.ecg") { show(.activity) }
                Divider().padding(.vertical, 4)
                Button(model.paused ? "Resume Checks and Alerts…" : "Pause Checks and Alerts…",
                       systemImage: model.paused ? "play.circle" : "pause.circle") {
                    show(.chat)
                    model.sheet = .pause
                }.disabled(model.readOnly)
            } else {
                Button("Connect to Server…", systemImage: "server.rack") { show(.chat) }
            }
            SettingsLink { Label("Settings…", systemImage: "gearshape") }
        }
        .padding(10)
        .frame(width: 260, alignment: .leading)
        .labelStyle(MenuRowLabel())
        .buttonStyle(.plain)
    }

    private struct MenuRowLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 8) {
                configuration.icon.frame(width: 20).accessibilityHidden(true)
                configuration.title.fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .contentShape(.rect)
        }
    }

    func show(_ screen: AppTab) {
        model.select(screen)
        open(id: "waddleby")
        NSApp.activate(ignoringOtherApps: true)
    }
}
#endif
