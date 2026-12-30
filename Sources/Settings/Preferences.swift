import SwiftUI

/// A row that opens a page.
private struct PageLink<Page: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    @ViewBuilder let page: () -> Page

    init(_ title: LocalizedStringKey, systemImage symbol: String, @ViewBuilder page: @escaping () -> Page) {
        self.title = title
        self.symbol = symbol
        self.page = page
    }

    var body: some View {
        NavigationLink(destination: page) { Label(title, systemImage: symbol) }
    }
}

struct Profile: View {
    @Environment(Model.self) private var model

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    Personalize()
                } label: {
                    AssistantRow(size: 66, spacing: 4, font: .title2)
                }
                .accessibilityValue(model.readOnly ? "" : model.stateName)
            }
            Section("What \(model.name) knows") {
                PageLink("Memory & Skills", systemImage: "brain") { Memory() }
            }
            Section("What \(model.name) does") {
                PageLink("Connections", systemImage: "link") { Connections() }
                PageLink("Schedules", systemImage: "calendar") { Schedule() }
                NavigationLink(value: ActivityRoute()) {
                    Label("Activity history", systemImage: "clock.arrow.circlepath")
                }
            }
            Section {
                PageLink("Advanced inspector", systemImage: "sidebar.right") { Inspector() }
            }
        }.formStyle(.grouped)
        .navigationDestination(for: ActivityRoute.self) { _ in History() }
    }
}

/// The assistant's picture and name, side by side or below each other with large text.
private struct AssistantRow: View {
    let size, spacing: CGFloat
    let font: Font
    @Environment(Model.self) private var model

    var body: some View {
        let portrait = Companion(palette: model.plumage, custom: model.photo,
                                 state: model.displayedState, size: size, frozen: model.readOnly)
        let details = VStack(alignment: .leading, spacing: spacing) {
            Text(model.name).font(font.bold())
            Text(model.readOnly ? "View only until connected" : "Edit assistant")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                portrait
                details
            }
            VStack(alignment: .leading, spacing: 8) {
                portrait
                details.fixedSize(horizontal: false, vertical: true)
            }
        }
        .lineLimit(nil)
        .multilineTextAlignment(.leading)
    }
}

struct SpeechLanguage: View {
    @AppStorage("speech.locale") private var language = ""

    var body: some View {
        Picker("Speech language", selection: $language) {
            Text("System language").tag("")
            Text("English (US)").tag("en-US")
            Text("Deutsch (DE)").tag("de-DE")
        }
    }
}

#if os(iOS)
struct Preferences: View {
    @Environment(Model.self) private var model

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    Personalize()
                } label: {
                    AssistantRow(size: 54, spacing: 3, font: .title3)
                }
                .accessibilityValue(model.readOnly ? "" : model.stateName)
            } footer: {
                if let chat = model.server, chat.readProblem != nil {
                    Text(chat.waiting("No connection. Open Server to try again."))
                } else if model.readOnly {
                    Text(model.readOnlyNote)
                }
            }
            Section {
                if let chat = model.server {
                    PageLink("Account", systemImage: "person") { OwnerPreferences(chat: chat, kind: .account) }
                    PageLink("Reply Style & Voice", systemImage: "waveform") { OwnerPreferences(chat: chat, kind: .assistant) }
                }
                PageLink("Connections", systemImage: "link") { Connections() }
            }
            Section {
                PageLink("Your Day", systemImage: "sun.max") { YourDay() }
                if let chat = model.server {
                    PageLink("Linked", systemImage: "point.3.connected.trianglepath.dotted") { LinkedOverview(chat: chat) }
                    PageLink("Places & Travel", systemImage: "map") { PlacesAndTravel(chat: chat) }
                }
                NavigationLink(value: ActivityRoute()) { Label("Activity History", systemImage: "clock.arrow.circlepath") }
            }
            Section {
                PageLink("Notifications", systemImage: "bell") { Alerts() }
                PageLink("General", systemImage: "gearshape") { General() }
                PageLink("Privacy & Data", systemImage: "hand.raised") { Privacy() }
                NavigationLink { Server() } label: {
                    Label {
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                Text("Server")
                                Spacer(minLength: 12)
                                Text(serverValue).foregroundStyle(.secondary)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Server")
                                Text(serverValue).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: "server.rack")
                    }
                }
                .accessibilityLabel("Server")
                .accessibilityValue(serverValue)
            }
            Section {
                Button { model.sheet = .pause } label: {
                    Label(model.paused ? "Resume Checks and Alerts" : "Pause Checks and Alerts",
                          systemImage: model.paused ? "play.fill" : "pause.fill")
                        .fixedSize(horizontal: false, vertical: true)
                }.disabled(model.readOnly)
            }
        }
        .formStyle(.grouped)
        .lineLimit(nil)
        .multilineTextAlignment(.leading)
        .navigationTitle("Settings")
        .navigationDestination(for: ActivityRoute.self) { _ in History().inlineTitle() }
    }

    /// Surfaces a server problem on the root row, the way Settings shows a Wi-Fi network.
    private var serverValue: String {
        if let server = model.server { return server.readProblem == nil ? server.status : server.waiting("Check connection") }
        return "Not connected"
    }
}

struct General: View {
    @AppStorage("messageDebug") private var messageDebug = false
    var body: some View {
        Form {
            if UIApplication.shared.supportsAlternateIcons {
                Section("App icon") { AppIconPicker().padding(.vertical, 4) }
            }
            Section {
                SpeechLanguage()
                    .labelsHidden()
                    .pickerStyle(.inline)
                    .lineLimit(nil)
            } header: {
                Text("Speech language")
            }
            Section("Developer") {
                Toggle("Show Debug in message menus", isOn: $messageDebug)
            }
        }.formStyle(.grouped).navigationTitle("General").inlineTitle()
    }
}
#endif

struct Alerts: View {
    @Environment(Model.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var focusAlertsOff = false
    var body: some View {
        @Bindable var model = model
        SettingsForm {
            Section {
                Toggle("Notify when I’m needed", isOn: $model.showAlerts)
                    .fixedSize(horizontal: false, vertical: true)
                    .disabled(model.readOnly)
                ApprovalStatus()
                if model.showAlerts && focusAlertsOff { FocusAlerts() }
            } header: {
                #if os(macOS)
                Text("Alerts")
                #endif
            } footer: {
                if model.readOnly {
                    Text(model.server == nil ? "Connect in Server settings to manage notifications." : model.readOnlyNote)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            #if os(macOS)
            HuddlePreferences()
            #endif
            if let context = model.deviceContext {
                DeviceContextSettings(context: context)
            }
            Section {
                #if os(macOS)
                Toggle(model.quietLabel, isOn: $model.quiet)
                    .accessibilityLabel("Quiet hours, \(model.quietLabel)")
                    .disabled(model.readOnly || (!model.showAlerts && !model.huddles.enabled))
                #else
                Toggle(isOn: $model.quiet) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Quiet hours")
                        Text(verbatim: model.quietLabel)
                            .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(model.readOnly || !model.showAlerts)
                #endif
            } header: {
                #if os(macOS)
                Text("Quiet hours")
                #endif
            } footer: {
                Text("Only for this device. Change the times in Your Day.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let chat = model.server {
                UpdatePreferences(chat: chat).disabled(model.readOnly)
            }
        }.navigationTitle("Notifications").inlineTitle()
        // Again after a visit to the system's settings.
        .task(id: phase) { focusAlertsOff = await FocusAlerts.areOff() }
    }
}
struct Privacy: View {
    var body: some View {
        SettingsForm {
            Section("Voice") {
                Text("**Dictation** turns speech into text on this device.")
                Text("**Calls** send your microphone audio and the latest messages of the chat to OpenAI. Your server keeps the text, not the audio.")
            }
        }
        .lineLimit(nil)
        .multilineTextAlignment(.leading)
        .navigationTitle("Privacy & Data").inlineTitle()
    }
}

struct Server: View {
    var body: some View {
        SettingsForm {
            ChatConnection()
                #if os(macOS)
                .labeledContentStyle(SettingsColumn())
                #endif
        }
        .scrollBounceBehavior(.basedOnSize)
        .withinDisplayRegion()
        .navigationTitle("Server")
        .inlineTitle()
    }
}
