import SwiftUI

@main
struct WaddlebyApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(ApprovalDelegate.self) private var notifications
    @Environment(\.openWindow) private var openWindow
    #else
    @UIApplicationDelegateAdaptor(ApprovalDelegate.self) private var notifications
    #endif
    @State private var model = Model()

    var body: some Scene {
        #if os(macOS)
        Window("Waddleby", id: "waddleby") {
            Workspace().environment(model)
                .onOpenURL { url in
                    guard let reference = MeetReference(url), model.server != nil else { return }
                    let notes = model.meetingNotes
                    if notes.canOfferHuddle {
                        notes.meetCode = reference.code
                        notes.meetTime = reference.time
                        notes.googleMeet = true
                    }
                    openWindow(id: "meeting-notes")
                }
                .toggleStyle(AppSwitchStyle()).buttonBorderShape(.capsule).disclosureGroupStyle(RowDisclosure())
        }
        .defaultSize(width: 1040, height: 790)
        .defaultLaunchBehavior(.presented)
        .onChange(of: model.server?.account.id, initial: true) {
            notifications.meetingNotes = model.meetingNotes
            notifications.callHistory = model.callHistory
            model.huddles.connect(model)
        }
        .onChange(of: ApprovalInbox.shared.huddle) { _, action in
            guard let action else { return }
            ApprovalInbox.shared.huddle = nil
            Task {
                if await model.huddles.respond(to: action.token, review: action.review, model: model) {
                    openWindow(id: "meeting-notes")
                    NSApp.activate()
                }
            }
        }
        .onChange(of: ApprovalInbox.shared.route) { _, route in
            if route != nil { openWindow(id: "waddleby") }
        }
        .commands { WorkspaceCommands(model: model); TaskCommands() }
        Window("Meeting notes", id: "meeting-notes") {
            if let chat = model.server {
                MeetingWindow(chat: chat, notes: model.meetingNotes).id(chat.account.id).buttonBorderShape(.capsule).disclosureGroupStyle(RowDisclosure())
            }
        }.defaultSize(width: 530, height: 610).defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled)
        WindowGroup("Document", for: DocumentWindowID.self) { $key in
            if let key, let chat = model.server, chat.account.id == key.account {
                DocumentReader(chat: chat, item: key.item, standalone: true)
                    .environment(model)
                    .toggleStyle(AppSwitchStyle()).buttonBorderShape(.capsule).disclosureGroupStyle(RowDisclosure())
            } else {
                ContentUnavailableView("Document unavailable", systemImage: "doc",
                                       description: Text("Reopen this document from its original workspace."))
            }
        }
        .defaultSize(width: 880, height: 720)
        .restorationBehavior(.disabled)
        Settings {
            MacSettings().id(model.server?.account.id)
                .frame(width: 584, height: 514)
                .environment(model)
                .toggleStyle(AppSwitchStyle())
        }
        MenuBarExtra("Waddleby", systemImage: menuBarSymbol) {
            QuickMenu().environment(model)
        }.menuBarExtraStyle(.window)
        #else
        WindowGroup {
            Workspace().environment(model)
        }
        #endif
    }

    #if os(macOS)
    /// A call goes on without a window, so its microphone shows in the menu bar.
    private var menuBarSymbol: String {
        if model.call.live?.closed == false { return model.call.micOn ? "microphone.fill" : "microphone.slash.fill" }
        return model.paused ? "pause.circle" : "bird"
    }
    #endif
}

#if os(macOS)
private struct AppSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(.green)
    }
}

private struct WorkspaceCommands: Commands {
    let model: Model
    @FocusedValue(\.waddlebyWorkspace) private var active
    @FocusedBinding(\.waddlebyTimes) private var showingTimes
    private var unavailable: Bool { active != true || model.sheet != nil }

    var body: some Commands {
        SidebarCommands()
        // Pip starts topics from the conversation. Without this the system adds New Window.
        CommandGroup(replacing: .newItem) {}
        CommandMenu("Conversation") {
            Group {
                Button("Main Chat") { model.select(.chat) }.keyboardShortcut("1")
                Button("For You") { model.select(.forYou) }.keyboardShortcut("0")
                Button("Tasks") { model.select(.tasks) }.keyboardShortcut("2")
                Button("Activity") { model.select(.activity) }.keyboardShortcut("3")
                Button("Artifacts") { model.select(.artifacts) }.keyboardShortcut("4")
                Button("Linked Apps") { model.select(.apps) }.keyboardShortcut("5")
                Divider()
                Button("Next Chat") { model.step(1) }.keyboardShortcut(.tab, modifiers: .control)
                Button("Previous Chat") { model.step(-1) }.keyboardShortcut(.tab, modifiers: [.control, .shift])
                Divider()
                Button("Search") { model.startSearch() }.keyboardShortcut("f")
                Button("Go to Message Field") { model.composerRequest += 1 }
                    .keyboardShortcut("l")
                    .disabled(!model.canCompose)
                Button(showingTimes == true ? "Hide Message Times" : "Show Message Times") {
                    showingTimes?.toggle()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(showingTimes == nil)
                Button("Advanced Inspector") { model.openAdvancedInspector() }
                Button("Show Topic Details") { model.openOverview() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                    .disabled(model.selectedTopic == nil)
                Button(model.pane == .details && model.inspector
                       ? "Hide Conversation Details" : "Show Conversation Details") {
                    model.toggleDetails()
                }
                .keyboardShortcut("i")
                Button("Close Side Pane") { model.closePane() }
                    .keyboardShortcut(".").disabled(model.pane == nil)
            }.disabled(unavailable)
        }
    }
}

/// The same actions as in the open task’s options.
private struct TaskCommands: Commands {
    @FocusedValue(\.waddlebyTask) private var task

    var body: some Commands {
        CommandMenu("Task") {
            WorkActions(chat: task?.chat, item: task?.item, inMenuBar: true, choose: { task?.choose($0) })
        }
    }
}

extension FocusedValues {
    @Entry var waddlebyTask: OpenTask?
    @Entry var waddlebyWorkspace: Bool?
    @Entry var waddlebyTimes: Binding<Bool>?
}
#endif
