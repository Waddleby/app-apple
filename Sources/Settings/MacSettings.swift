#if os(macOS)
import SwiftUI

private extension View {
    /// The system draws a bar behind the settings tabs when the pointer is over them. Hide it, and start
    /// the page below a fixed line instead, so nothing scrolls under the tabs.
    func settingsPage() -> some View {
        VStack(spacing: 0) {
            Divider()
            self.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }
}

struct MacSettings: View {
    private enum Pane { case general, day, linked, connections, notifications, privacy, server }
    @State private var pane = Pane.general
    @Environment(Model.self) private var model

    var body: some View {
        TabView(selection: $pane) {
            Tab("General", systemImage: "gearshape", value: .general) { MacGeneral().settingsPage() }
            Tab("Your Day", systemImage: "sun.max", value: .day) {
                NavigationStack { YourDay().settingsPage() }
            }
            Tab("Linked", systemImage: "point.3.connected.trianglepath.dotted", value: .linked) {
                NavigationStack {
                    if let chat = model.server { LinkedOverview(chat: chat).settingsPage() }
                    else { ContentUnavailableView("Connect to your server", systemImage: "server.rack", description: Text("Open Server to connect.")) }
                }
            }
            Tab("Connections", systemImage: "link", value: .connections) {
                NavigationStack { Connections().settingsPage() }
            }
            Tab("Notifications", systemImage: "bell", value: .notifications) {
                NavigationStack { Alerts().settingsPage() }
            }
            Tab("Privacy", systemImage: "hand.raised", value: .privacy) {
                NavigationStack { Privacy().settingsPage() }
            }
            Tab("Server", systemImage: "server.rack", value: .server) {
                NavigationStack { Server().settingsPage() }
            }
        }
    }
}

// The layout Messages and Mail use on macOS 27: labels with colons on the left, controls on the right.
private struct MacGeneral: View {
    @AppStorage("messageDebug") private var messageDebug = false
    @State private var profile: OwnerProfile.Kind?
    @State private var sheet: Destination?
    @Environment(Model.self) private var model

    var body: some View {
        @Bindable var model = model
        ScrollView {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 12) {
                Companion(palette: model.plumage, custom: model.photo, state: model.displayedState, size: 84)
                    .frame(maxWidth: .infinity)
                    .gridCellUnsizedAxes(.horizontal)
                    .padding(.bottom, 4)
                GridRow(alignment: .firstTextBaseline) {
                    Text("Name:").gridColumnAlignment(.trailing)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(model.name).fontWeight(.semibold)
                        if model.readOnly {
                            Label(model.server == nil ? "Connect in Server settings to get started." : model.readOnlyNote,
                                  systemImage: "server.rack")
                                .foregroundStyle(.secondary)
                        }
                        Button("Edit Assistant…") { sheet = .personalize }
                            .disabled(model.readOnly)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                GridRow(alignment: .firstTextBaseline) {
                    Text("Personalize:")
                    AdaptiveRow { profileActions }
                        .disabled(model.readOnly)
                }
                GridRow(alignment: .top) {
                    Text("App icon:").accessibilityHidden(true)
                    AppIconPicker().frame(maxWidth: 300)
                }
                Divider().gridCellUnsizedAxes(.horizontal).padding(.vertical, 6)
                GridRow {
                    // The picker carries the same name for VoiceOver.
                    Text("Speech language:").multilineTextAlignment(.trailing).accessibilityHidden(true)
                    SpeechLanguage().labelsHidden().frame(maxWidth: 240, alignment: .leading)
                }
                GridRow(alignment: .firstTextBaseline) {
                    Text("Notifications:")
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Notify when I’m needed", isOn: $model.showAlerts)
                            .disabled(model.readOnly)
                        Toggle("Quiet hours (\(model.quietLabel))", isOn: $model.quiet)
                            .disabled(model.readOnly || !model.showAlerts)
                        ApprovalStatus()
                    }
                    .toggleStyle(.checkbox)
                }
                Divider().gridCellUnsizedAxes(.horizontal).padding(.vertical, 6)
                GridRow(alignment: .firstTextBaseline) {
                    Text("Developer:")
                    Toggle("Show Debug in message menus", isOn: $messageDebug)
                        .toggleStyle(.checkbox)
                }
                GridRow(alignment: .firstTextBaseline) {
                    Text("Background work:").multilineTextAlignment(.trailing)
                    AdaptiveRow { workActions }
                }
            }
            .frame(maxWidth: 460)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .sheet(item: $sheet) { SheetHost(destination: $0, fromSettings: true) }
        .sheet(item: $profile) { selected in
            if let chat = model.server {
                NavigationStack { OwnerPreferences(chat: chat, kind: selected) }
                    .frame(minWidth: 490, idealWidth: 540, minHeight: 440, idealHeight: 580)
            }
        }
    }

    @ViewBuilder private var profileActions: some View {
        Button("Account…") { profile = .account }
        Button("Reply Style & Voice…") { profile = .assistant }
    }

    @ViewBuilder private var workActions: some View {
        Button(model.paused ? "Resume Checks and Alerts…" : "Pause Checks and Alerts…") { sheet = .pause }
            .disabled(model.readOnly)
        Button("Activity History…") { sheet = .history }.disabled(model.server == nil)
    }
}
#endif
