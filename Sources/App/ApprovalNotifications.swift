import SwiftUI
import UserNotifications
#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

// A notification carries routing IDs only. The authenticated chat supplies
// the prompt, its current state and every enabled action.
@Observable final class ApprovalInbox {
    static let shared = ApprovalInbox()
    var token: String?
    var unavailable = false
    var route: Route?
    #if os(macOS)
    struct HuddleAction: Equatable {
        let token: UUID
        let review: Bool
    }
    var huddle: HuddleAction?
    #endif

    struct Route: Equatable {
        let chatID: String
        var topicID, messageID, promptID: String?
    }

    func register(_ data: Data) {
        unavailable = false
        token = data.map { String(format: "%02x", $0) }.joined()
    }
}

final class ApprovalDelegate: NSObject, UNUserNotificationCenterDelegate {
    #if os(macOS)
    weak var meetingNotes: MeetingNotes?
    weak var callHistory: CallHistory?
    #endif

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completion: @escaping @Sendable () -> Void) {
        #if os(macOS)
        let notification = response.notification.request
        if notification.content.categoryIdentifier == HuddleMonitor.category,
           notification.trigger == nil, let token = UUID(uuidString: notification.identifier) {
            let review = response.actionIdentifier == UNNotificationDefaultActionIdentifier ||
                response.actionIdentifier == HuddleMonitor.review
            Task { @MainActor in
                ApprovalInbox.shared.huddle = .init(token: token, review: review)
                completion()
            }
            return
        }
        #endif
        let info = response.notification.request.content.userInfo
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let chat = info["chatId"] as? String {
            let topic = info["topicId"] as? String
            let message = info["messageId"] as? String
            let prompt = info["promptId"] as? String
            guard topic != nil || prompt != nil else { completion(); return }
            Task { @MainActor in
                ApprovalInbox.shared.route = .init(chatID: chat, topicID: topic, messageID: message, promptID: prompt)
                #if os(macOS)
                    NSApp.activate()
                #endif
            }
        }
        completion()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

#if os(macOS)
    extension ApprovalDelegate: NSApplicationDelegate {
        func applicationDidFinishLaunching(_ notification: Notification) {
            UNUserNotificationCenter.current().delegate = self
            HuddleMonitor.register()
            AppIcon.restore()
        }
        func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
            if let callHistory, callHistory.hasUnsavedCall, !savedOrUnwanted(callHistory, sender) { return .terminateCancel }
            guard let meetingNotes, meetingNotes.unsaved else { return .terminateNow }
            return meetingNotes.askToQuit(sender)
        }
        private func savedOrUnwanted(_ calls: CallHistory, _ app: NSApplication) -> Bool {
            app.activate()
            let answer = NSAlert.askToSave("Do you want to save the call transcript?",
                                           "If you don’t save the transcript, it’s lost when Waddleby quits.")
            guard answer == .alertFirstButtonReturn else { return answer == .alertThirdButtonReturn }
            calls.saveCalls()
            guard calls.hasUnsavedCall else { return true }
            let alert = NSAlert()
            alert.messageText = "Couldn’t save the call transcript."
            alert.informativeText = "Check that this Mac has free space, then try again. The transcript is kept while Waddleby is open."
            alert.runModal()
            return false
        }
        func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
            ApprovalInbox.shared.register(token)
        }
        func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
            ApprovalInbox.shared.unavailable = true
        }
    }

    extension NSAlert {
        /// Save is the first button, Cancel the second and Don’t Save the third.
        static func askToSave(_ title: String, _ text: String) -> NSApplication.ModalResponse {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Cancel")
            let discard = alert.addButton(withTitle: "Don’t Save")
            discard.hasDestructiveAction = true
            discard.keyEquivalent = "d"
            discard.keyEquivalentModifierMask = .command
            return alert.runModal()
        }
    }
#else
    extension ApprovalDelegate: UIApplicationDelegate {
        func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
            UNUserNotificationCenter.current().delegate = self
            return true
        }
        func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
            ApprovalInbox.shared.register(token)
        }
        func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
            ApprovalInbox.shared.unavailable = true
        }
    }
#endif

struct ApprovalStatus: View {
    @Environment(Model.self) private var model
    var body: some View {
        if let server = model.server {
            let status: String? = if server.mode == nil {
                server.readProblem?.localizedDescription
            } else if server.pushEnabled {
                server.pushStatus
            } else {
                "Set up Apple Push on your server to receive alerts."
            }
            if let status {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// An urgent alert can only get through a Focus while the owner lets it in the system's settings.
struct FocusAlerts: View {
    @Environment(\.openURL) private var openURL

    static func areOff() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        // Before the owner allows notifications, and in a build without the capability, there is nothing to turn on.
        return settings.authorizationStatus == .authorized && settings.timeSensitiveSetting == .disabled
    }

    var body: some View {
        Text("Urgent alerts can’t get through a Focus because Time Sensitive Notifications are off.")
            .fixedSize(horizontal: false, vertical: true)
        #if os(macOS)
        Button("Open System Settings…") {
            openURL(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=app.waddleby")!)
        }
        #else
        Button("Open Settings") { openURL(URL(string: UIApplication.openNotificationSettingsURLString)!) }
        #endif
    }
}

struct ApprovalNotifications: ViewModifier {
    let chat: ServerChat
    @Environment(Model.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var update: Highlight?
    private var inbox: ApprovalInbox { .shared }

    @State private var registeredToken: String?
    @State private var lastAvailability: String?
    private struct Registration: Equatable {
        let availability: String?
        let enabled, quiet, ready, failed: Bool
        let token: String?
    }

    private func send(_ token: String, _ registration: Registration) async throws {
        guard model.server === chat && model.showAlerts else { throw CancellationError() }
        try await chat.api.registerPush(device: chat.account.id,
                                        token: token, quiet: registration.quiet,
                                        availability: registration.availability)
        try Task.checkCancellation()
        registeredToken = token
        lastAvailability = registration.availability
    }

    private var registration: Registration {
        let context = model.deviceContext
        let busy = context?.occupied == true || context?.focus == true || model.localMeeting
        let routing = context?.routing == true
        #if os(macOS)
        let ongoingMeeting = routing && model.localMeeting && model.showAlerts && registeredToken == inbox.token && registeredToken != nil
        #else
        let ongoingMeeting = false
        #endif
        return Registration(availability: routing ? (busy ? "busy" : phase == .active ? "active" : "idle") : nil,
                            enabled: model.showAlerts, quiet: model.quiet,
                            ready: (phase == .active || ongoingMeeting) && chat.pushEnabled && chat.readProblem == nil,
                            failed: inbox.unavailable, token: inbox.token)
    }

    private var canOpen: Bool { phase == .active && chat.workspace != nil && chat.readProblem == nil }

    func body(content: Content) -> some View {
        let registration = self.registration, route = inbox.route
        content
            .task(id: registration) {
                if registration.ready { await register(registration) } else { await updateAvailability(registration) }
            }
            .task(id: canOpen ? route : nil) {
                if let route, canOpen { await open(route) }
            }
            .sheet(item: $update) { item in
                NavigationStack {
                    ScrollView { InboxUpdate(chat: chat, item: item, onOpen: { update = nil }).padding() }
                        .navigationTitle("For You")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Done") { update = nil } }
                        }
                }
                #if os(macOS)
                .frame(width: 500, height: 440)
                #endif
            }
    }

    // MARK: - Registration

    /// Also while the app is not in front, a registered device says whether its owner is busy.
    private func updateAvailability(_ registration: Registration) async {
        guard let token = registeredToken, token == registration.token, registration.enabled,
              chat.pushEnabled, chat.readProblem == nil else { return }
        // Suspending the local sensors must not cancel an existing
        // busy lease. It expires on the server if we stay away.
        if lastAvailability == "busy" && registration.availability == "idle" { return }
        // A failure is made good once the app is in front again.
        if lastAvailability != registration.availability { try? await send(token, registration) }
    }

    private func register(_ registration: Registration) async {
        do {
            guard registration.enabled else {
                try await unregister()
                chat.pushStatus = nil
                return
            }
            guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
                #if os(macOS)
                    chat.pushStatus = "Allow notifications for Waddleby in System Settings."
                #else
                    chat.pushStatus = "Allow notifications for Waddleby in Settings."
                #endif
                try await unregister()
                return
            }
            try Task.checkCancellation()
            if let token = registration.token {
                try await keepRegistered(token, registration)
            } else if registration.failed {
                chat.pushStatus = "This build can’t receive alerts. Requests still appear in chat."
            } else {
                chat.pushStatus = "Registering this device…"
                #if os(macOS)
                    NSApplication.shared.registerForRemoteNotifications()
                #else
                    UIApplication.shared.registerForRemoteNotifications()
                #endif
            }
        } catch {
            if !Task.isCancelled { chat.pushStatus = "Couldn’t update alerts. Requests are still available in chat." }
        }
    }

    private func unregister() async throws {
        registeredToken = nil
        try await chat.api.registerPush(device: chat.account.id, token: "", quiet: false)
    }

    /// The availability only holds for a while on the server, so it is sent again every minute.
    private func keepRegistered(_ token: String, _ registration: Registration) async throws {
        while true {
            try Task.checkCancellation()
            do {
                try await send(token, registration)
                chat.pushStatus = "Alerts are on for this device."
                if registration.availability == nil { return }
            } catch {
                guard !Task.isCancelled else { return }
                chat.pushStatus = "Couldn’t update alerts. Retrying in a minute."
            }
            try await Task.sleep(for: .seconds(60))
        }
    }

    // MARK: - Opening

    /// The push only says where to look. What is there now comes from the server.
    private func open(_ route: ApprovalInbox.Route) async {
        guard route.chatID == chat.account.chatId else { inbox.route = nil; return }
        await chat.refresh()
        guard !Task.isCancelled, chat.readProblem == nil else { return }
        inbox.route = nil
        let waiting = route.promptID.flatMap { UUID(uuidString: $0) == nil ? nil : $0 }
        guard waiting != nil || route.topicID != nil else { model.select(.activity); return }
        let prompt = chat.prompt(waiting)
        let topic = prompt?.topicId ?? route.topicID ?? chat.account.chatId
        model.showingAdvanced = false
        model.open(conversation: topic)
        if let waiting {
            // A question is answered in the conversation. An approval opens with everything about it.
            if let prompt, !prompt.isApproval, let message = chat.message(of: prompt) {
                chat.messageTarget = MessageAnchor(id: message.id, seq: message.seq)
            } else { model.openBeside(.prompt(waiting)) }
        } else if let id = route.messageID {
            if let message = chat.messages.first(where: { $0.id == id && ($0.topicId ?? chat.account.chatId) == topic }), waits(message) {
                chat.messageTarget = MessageAnchor(id: message.id, seq: message.seq)
            } else {
                update = chat.workspace?.highlights?.first { $0.id == id && $0.topicId == topic }
            }
        }
    }

    private func waits(_ message: ServerMessage) -> Bool {
        chat.asked(by: message).contains { $0.waits() } || message.jobs?.contains { chat.browserJob($0.id)?.state == "waiting" } == true
    }
}
