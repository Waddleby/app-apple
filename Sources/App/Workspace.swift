import SwiftUI

struct Workspace: View {
    @Environment(Model.self) private var model

    var body: some View {
        if let server = model.server {
            ConnectedWorkspace(server: server).id(server.account.id)
        } else {
            ServerSetup()
        }
    }
}

/// The columns of the platform, and what applies to all of them.
private struct ConnectedWorkspace: View {
    let server: ServerChat
    @Environment(\.scenePhase) private var phase
    @Environment(Model.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            #if os(macOS)
            MacColumns(server: server)
            #else
            MobileColumns(server: server)
            #endif
        }
        .modifier(ApprovalNotifications(chat: server))
        .modifier(DeviceContextRefresh())
        .onChange(of: phase) {
            guard phase == .background else { return }
            server.remember(leaving: true)
            DraftStore.flush()
        }
        .onChange(of: phase, initial: true) { server.inFront = phase == .active }
        // One live subscription also keeps Memory up to date outside Main Chat.
        .task(id: phase == .background) {
            if phase != .background { await server.synchronize() }
        }
        .alert("Couldn’t update your workspace", isPresented: Binding(
            get: { model.server?.workProblem != nil && model.sheet == nil },
            set: { if !$0 { model.server?.workProblem = nil } }
        )) { Button("OK") { model.server?.workProblem = nil } } message: {
            Text(model.server?.workProblem?.localizedDescription ?? "")
        }
        .modifier(Steps())
        .onChange(of: model.stateName) {
            AccessibilityNotification.Announcement(model.stateName).post()
        }
        .sheet(item: $model.sheet) { destination in
            SheetHost(destination: destination)
        }
    }
}

struct SheetHost: View {
    let destination: Destination
    var fromSettings = false
    @Environment(\.dismiss) private var dismiss
    @Environment(Model.self) private var model
    @ViewBuilder var body: some View {
        #if os(macOS)
        if destination == .pause {
            scene.frame(width: 504).presentationSizing(.fitted)
        } else if destination == .personalize {
            navigation.frame(width: 412, height: 422)
        } else {
            navigation.frame(width: fromSettings ? 500 : 526, height: fromSettings ? 450 : 520)
        }
        #else
        navigation.presentationDetents(destination == .pause || destination == .topic ? [.medium, .large] : [.large])
            .presentationPlacement(.center)
        #endif
    }

    private var title: String {
        switch destination {
        case .topic: model.topic?.title ?? destination.rawValue
        case .pause: model.paused ? "Resume" : "Pause"
        default: destination.rawValue
        }
    }

    private var navigation: some View {
        NavigationStack {
            scene
                .navigationTitle(title)
                .inlineTitle()
                .toolbar {
                    if destination != .personalize {
                        ToolbarItem(placement: .cancellationAction) {
                            #if os(macOS)
                            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                            #else
                            Button("Close", systemImage: "xmark") { dismiss() }
                            #endif
                        }
                    }
                }
        }
    }

    @ViewBuilder var scene: some View {
        switch destination {
        case .profile: Profile()
        case .personalize: Personalize()
        case .topic: TopicDetails()
        case .pause: Pause()
        case .history: History()
        }
    }
}
