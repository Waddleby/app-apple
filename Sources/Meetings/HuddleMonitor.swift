#if os(macOS)
import SwiftUI
import UserNotifications

@Observable final class HuddleMonitor {
    nonisolated static let category = "slack-huddle-notes"
    nonisolated static let review = "review-huddle"
    private var account: UUID?
    private var preference: String { "huddle.prompts." + (account?.uuidString ?? "") }
    private(set) var enabled = false
    private(set) var access = false
    private(set) var notificationProblem = false
    private var watcher: Task<Void, Never>?
    isolated deinit { watcher?.cancel() }
    private var session = HuddleSession()
    private var outstanding: UUID?

    static func register() {
        let reviewAction = UNNotificationAction(identifier: review, title: "Review", options: [.foreground])
        let skip = UNNotificationAction(identifier: "skip-huddle", title: "Skip")
        let category = UNNotificationCategory(identifier: Self.category, actions: [reviewAction, skip],
                                              intentIdentifiers: [], options: [.customDismissAction])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    func connect(_ model: Model) {
        let next = model.server?.account.id
        if account != next {
            model.meetingNotes.close()
            account = next
            start(account != nil && UserDefaults.standard.bool(forKey: preference), model)
        }
    }

    func setEnabled(_ value: Bool, model: Model) {
        guard account != nil else { return }
        UserDefaults.standard.set(value, forKey: preference)
        if value { _ = SlackSignals.allowed(prompt: true) }
        start(value, model, request: value)
    }

    private func start(_ value: Bool, _ model: Model, request: Bool = false) {
        watcher?.cancel()
        withdraw()
        session = HuddleSession()
        enabled = value
        notificationProblem = false
        guard value else {
            watcher = nil
            model.meetingNotes.huddleSignal(confirmed: false, ended: true)
            return
        }
        watcher = Task { [weak self, weak model] in
            let center = UNUserNotificationCenter.current()
            if request { _ = try? await center.requestAuthorization(options: [.alert]) }
            var nextCheck: TimeInterval = 0
            while !Task.isCancelled {
                do {
                    guard let self, let model else { return }
                    let now = ProcessInfo.processInfo.systemUptime
                    if now >= nextCheck {
                        let settings = await center.notificationSettings()
                        guard !Task.isCancelled else { return }
                        notificationProblem = settings.authorizationStatus != .authorized
                        nextCheck = now + 15
                    }
                    access = SlackSignals.allowed()
                    let tracking = model.meetingNotes.huddlePID != nil
                    let active = access && (tracking || (!notificationProblem && !model.paused))
                    let signal: HuddleSession.Signal = active ? await SlackSignals.read() : .unknown
                    guard !Task.isCancelled else { return }
                    await handle(signal, model)
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func mayOffer(_ model: Model) -> Bool {
        let time = Calendar.current.dateComponents([.hour, .minute], from: .now)
        let minute = (time.hour ?? 0)*60 + (time.minute ?? 0)
        return account == model.server?.account.id && !model.paused && !notificationProblem &&
            !model.inQuietHours(minute) && model.call.started == nil &&
            model.meetingNotes.canOfferHuddle
    }

    private func handle(_ signal: HuddleSession.Signal, _ model: Model) async {
        let now = ProcessInfo.processInfo.systemUptime
        session.update(signal, at: now)
        let notes = model.meetingNotes
        if let pid = notes.huddlePID {
            notes.huddleSignal(confirmed: session.confirmed, ended: session.id == nil || session.process != pid)
        }
        let eligible = mayOffer(model)
        if let outstanding, !eligible || !session.accepts(outstanding, at: now) { withdraw() }
        // Consume even a suppressed invitation to avoid a late or repeated prompt.
        guard let token = session.offer(at: now), eligible else { return }
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = Self.category
        content.title = "Take notes for this Slack Huddle?"
        content.body = "Check the audio sources. Does everyone agree to this?"
        outstanding = token
        do {
            try await UNUserNotificationCenter.current().add(.init(identifier: token.uuidString, content: content, trigger: nil))
            if outstanding != token { remove(token) }
        } catch {
            if outstanding == token { withdraw(); notificationProblem = true }
        }
    }

    func respond(to token: UUID, review: Bool, model: Model) async -> Bool {
        guard outstanding == token else { return false }
        withdraw()
        guard review, let pid = session.process, mayOffer(model),
              await SlackSignals.read() == .joined(pid), enabled, mayOffer(model),
              session.accepts(token, at: ProcessInfo.processInfo.systemUptime) else { return false }
        model.meetingNotes.prepareHuddle(pid)
        return true
    }

    private func withdraw() {
        if let outstanding { remove(outstanding) }
        outstanding = nil
    }

    private func remove(_ token: UUID) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [token.uuidString])
        center.removeDeliveredNotifications(withIdentifiers: [token.uuidString])
    }
}

struct HuddlePreferences: View {
    @Environment(Model.self) private var model

    var body: some View {
        if #available(macOS 27.3, *), model.server != nil {
            let monitor = model.huddles
            Section {
                Toggle("Offer to take notes in Slack Huddles", isOn: Binding(
                    get: { monitor.enabled },
                    set: { monitor.setEnabled($0, model: model) }
                ))
                if monitor.enabled && !monitor.access {
                    Text("In System Settings, open Privacy & Security, then System & App Protection Override. Add Waddleby and choose only Slack.").fixedSize(horizontal: false, vertical: true)
                    Button("Open System Settings…") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
                    }
                }
                if monitor.enabled && monitor.notificationProblem {
                    Text("Allow notifications for Waddleby in System Settings.")
                }
            } header: {
                Text("Meeting notes")
            } footer: {
                Text("Waddleby looks for Slack’s Huddle buttons and audio on this Mac. macOS access also lets it control Slack. With name suggestions on, it reads the names in a Huddle while transcribing.")
            }
        }
    }
}
#endif
