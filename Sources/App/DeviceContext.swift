import SwiftUI
import AppIntents
import CoreLocation
import EventKit

// Read only the filter the owner added to a Focus. Waddleby never receives
// a list of system Focus modes or asks for the communications entitlement.
struct WaddlebyFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource { "Hold routine alerts" }
    @Parameter(title: "Mark this device busy", default: false)
    var busy: Bool
    var displayRepresentation: DisplayRepresentation {
        busy ? "Hold routine alerts" : "Regular delivery"
    }
    static let changed = Notification.Name("Waddleby.FocusFilter.changed")
    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: Self.changed, object: nil, userInfo: ["busy": busy])
        }
        return .result()
    }
}

@Observable
final class DeviceContext: NSObject, @preconcurrency CLLocationManagerDelegate {
    let account: UUID
    private var key: String { "context.\(account.uuidString)." }
    private let store = EKEventStore()
    @ObservationIgnored private var tracker: CLLocationManager?
    private var here: CLLocation?
    private var checking = false
    private var foreground = false
    private var revision = 0
    private var forgotten = false

    var calendar: Bool { didSet { save(calendar, "calendar") } }
    var reminders: Bool { didSet { save(reminders, "reminders") } }
    var nearby: Bool { didSet { save(nearby, "nearby") } }
    #if os(macOS)
    var appCheck: Bool {
        didSet {
            save(appCheck, "appCheck")
            if !appCheck { appName = nil; cancelSample() }
        }
    }
    private var sample: Task<Void, Never>?
    var sampling: Bool { sample != nil }
    #endif
    var routing: Bool { didSet { save(routing, "routing") } }
    var travelMinutes: Int { didSet { UserDefaults.standard.set(travelMinutes, forKey: key + "travel") } }
    private(set) var focus = false
    private(set) var occupied = false
    private(set) var next: Event?
    private(set) var items: [Item] = []
    private(set) var permissionIssue: String?
    private(set) var locationIssue: String?
    private(set) var requests = Set<String>()
    private(set) var transferring = false
    var note: String?
    var appName: String?
    private(set) var imports: [String: String] {
        didSet { if !forgotten { UserDefaults.standard.set(imports, forKey: key + "imports") } }
    }
    private(set) var links: [String: String] {
        didSet { if !forgotten { UserDefaults.standard.set(links, forKey: key + "links") } }
    }

    struct Event {
        let title: String
        let start: Date
        let place: CLLocation?
        let hasVenue: Bool
    }
    nonisolated struct Item: Identifiable, Sendable {
        let id, title: String
        let due: Date?
        let arrivals: [(CLLocation, Double)]
    }

    init(account: UUID) {
        self.account = account
        let prefix = "context.\(account.uuidString)."
        let defaults = UserDefaults.standard
        calendar = defaults.bool(forKey: prefix + "calendar")
        reminders = defaults.bool(forKey: prefix + "reminders")
        nearby = defaults.bool(forKey: prefix + "nearby")
        #if os(macOS)
        appCheck = defaults.bool(forKey: prefix + "appCheck")
        #endif
        routing = defaults.bool(forKey: prefix + "routing")
        travelMinutes = defaults.object(forKey: prefix + "travel") as? Int ?? 20
        imports = defaults.dictionary(forKey: prefix + "imports") as? [String: String] ?? [:]
        links = defaults.dictionary(forKey: prefix + "links") as? [String: String] ?? [:]
        super.init()
    }

    var showing: Bool {
        #if os(macOS)
        if appCheck { return true }
        #endif
        return calendar || reminders || routing
    }
    private func save(_ value: Bool, _ option: String) {
        guard !forgotten else { return }
        UserDefaults.standard.set(value, forKey: key + option)
        revision += 1
        if !calendar { next = nil; occupied = false }
        if !reminders { items = [] }
        if !nearby || !(calendar || reminders) { clearLocation() }
        if !routing { focus = false }
        permissionIssue = nil
        note = nil
    }

    func request(_ type: EKEntityType) async {
        let name = type == .event ? "Calendar" : "Reminders"
        guard requests.insert(name).inserted else { return }
        defer { requests.remove(name) }
        do {
            let granted = type == .event ? try await store.requestFullAccessToEvents() : try await store.requestFullAccessToReminders()
            if granted {
                if type == .event { calendar = true } else { reminders = true }
                return
            }
        } catch {}
        #if os(macOS)
        permissionIssue = "Allow full access to \(name) in System Settings, Privacy & Security."
        #else
        permissionIssue = "Allow full access to \(name) in Settings, Privacy & Security."
        #endif
    }

    func forget() {
        forgotten = true
        suspend()
        #if os(macOS)
        cancelSample()
        #endif
        for name in UserDefaults.standard.dictionaryRepresentation().keys where name.hasPrefix(key) {
            UserDefaults.standard.removeObject(forKey: name)
        }
    }

    func focusChanged(_ held: Bool) {
        guard routing, !forgotten else { return }
        focus = held
    }

    func suspend() {
        revision += 1
        foreground = false
        next = nil
        occupied = false
        focus = false
        items = []
        clearLocation()
    }

    // UI foreground only. No background tracking, coordinates in defaults,
    // or location calls in the registration path.
    func refresh() async {
        guard !forgotten else { return }
        foreground = true
        revision += 1
        let current = revision
        let now = Date.now
        if calendar {
            if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
                let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(86400), calendars: nil)
                let events = store.events(matching: predicate).filter {
                    !$0.isAllDay && $0.status != .canceled && $0.availability != .free &&
                    $0.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) != true
                }
                occupied = events.contains { $0.startDate <= now && now < $0.endDate }
                next = events.filter { $0.startDate > now }.min { $0.startDate < $1.startDate }.map {
                    Event(title: $0.title ?? "Upcoming event", start: $0.startDate,
                          place: $0.structuredLocation?.geoLocation,
                          hasVenue: $0.structuredLocation?.geoLocation != nil)
                }
            } else {
                calendar = false
                permissionIssue = "Calendar access is no longer available."
                return
            }
        }
        if routing {
            let held = (try? await WaddlebyFocusFilter.current.busy) ?? false
            guard revision == current, !Task.isCancelled else { return }
            focus = held
        }
        if nearby && (calendar || reminders) { checkLocation() }
        if reminders {
            guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
                reminders = false
                permissionIssue = "Reminders access is no longer available."
                return
            }
            let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
            let fetched: [Item] = await withCheckedContinuation { continuation in
                store.fetchReminders(matching: predicate) { @Sendable rows in
                    continuation.resume(returning: (rows ?? []).compactMap(Self.snapshot))
                }
            }
            guard revision == current, !Task.isCancelled, reminders, foreground else { return }
            // A completed reminder is still a valid link. Prune only deleted
            // items. In-flight imports have separate idempotency keys.
            if EKEventStore.authorizationStatus(for: .reminder) == .fullAccess {
                let live = Set(fetched.map(\.id))
                let remaining = links.filter { live.contains($0.key) || store.calendarItem(withIdentifier: $0.key) != nil }
                if remaining != links { links = remaining }
            }
            items = fetched.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
        }
    }

    private nonisolated static func snapshot(_ row: EKReminder) -> Item? {
        guard !row.isCompleted, let title = row.title, !title.isEmpty else { return nil }
        let arrivals: [(CLLocation, Double)] = (row.alarms ?? []).compactMap {
            guard $0.proximity == .enter, let place = $0.structuredLocation, let point = place.geoLocation else { return nil }
            return (point, max(100, place.radius))
        }
        return Item(id: row.calendarItemIdentifier, title: title, due: row.dueDateComponents.flatMap { Calendar.current.date(from: $0) }, arrivals: arrivals)
    }

    // A local identifier can disappear after a calendar reset. Never fall
    // back to a title match, and never modify a different reminder.
    struct Copy: Identifiable {
        let id: String
        let title: String
        let source: String
        let target: String
        let list: String?
    }

    static func validTitle(_ title: String) -> Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        title.unicodeScalars.count <= 240 &&
        !title.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }

    func discardRetry(_ id: String) {
        guard !transferring else { return }
        imports.removeValue(forKey: id)
        note = nil
    }

    func export(_ task: WorkTask, from chat: ServerChat) -> Copy? {
        guard reminders, let list = store.defaultCalendarForNewReminders(), list.allowsContentModifications else {
            note = "Choose a writable default list in Reminders."
            return nil
        }
        return Copy(id: task.id, title: task.title, source: chat.topicTitle(task.topicId),
                    target: list.title, list: list.calendarIdentifier)
    }

    func copy(_ choice: Copy, chat: ServerChat) async {
        guard !forgotten, !transferring, Self.validTitle(choice.title), account == chat.account.id, reminders,
              EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return }
        transferring = true
        defer { transferring = false }
        note = "This item changed. Refresh and review it again."
        do {
            if let id = choice.list {
                guard let list = store.defaultCalendarForNewReminders(), list.allowsContentModifications,
                      list.calendarIdentifier == id, list.title == choice.target,
                      !links.values.contains(choice.id),
                      chat.workspace?.tasks.contains(where: { $0.id == choice.id && $0.title == choice.title && $0.state == "open" }) == true else { return }
                let reminder = EKReminder(eventStore: store)
                reminder.title = choice.title
                reminder.calendar = list
                try store.save(reminder, commit: true)
                links[reminder.calendarItemIdentifier] = choice.id
                note = "Copied to Reminders."
            } else {
                guard let row = store.calendarItem(withIdentifier: choice.id) as? EKReminder,
                      !row.isCompleted, row.title == choice.title else { return }
                // Reuse an import command after a lost acknowledgement.
                guard links[choice.id] == nil else { return }
                let task = imports[choice.id] ?? UUID().uuidString.lowercased()
                imports[choice.id] = task
                let change = WorkChange(chatId: chat.account.chatId, mode: .codex, commandId: task,
                                        action: "create_task", title: choice.title)
                _ = try await chat.api.changeWork(change)
                guard !forgotten else { return }
                links[choice.id] = task
                imports.removeValue(forKey: choice.id)
                await chat.refresh()
                note = "Copied to Tasks."
            }
            if foreground { await refresh() }
        } catch {
            note = "This may have worked. Check the destination first."
        }
    }

    private var recentLocation: CLLocation? {
        guard let here, abs(here.timestamp.timeIntervalSinceNow) < 300 else { return nil }
        return here
    }

    var distance: Double? {
        guard nearby, let here = recentLocation, let point = next?.place else { return nil }
        return here.distance(from: point)
    }
    func atPlace(_ item: Item) -> Bool {
        guard nearby, let here = recentLocation else { return false }
        return item.arrivals.contains { target, radius in
            here.horizontalAccuracy <= radius && here.distance(from: target) <= radius
        }
    }

    #if os(macOS)
    // One sample requested from For You. Never enumerate windows, send input
    // events, or inspect the app's documents or screen.
    func sampleApp() {
        guard appCheck else { return }
        cancelSample()
        appName = nil
        sample = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, appCheck else { return }
            sample = nil
            guard let app = NSWorkspace.shared.frontmostApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                note = "Choose another app during the countdown."
                return
            }
            appName = app.localizedName
        }
    }
    func cancelSample() {
        sample?.cancel()
        sample = nil
    }
    #endif

    func enableLocation() {
        let manager = locationManager()
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        else { updateLocationConsent(manager) }
    }

    private func locationManager() -> CLLocationManager {
        if let tracker { return tracker }
        let manager = CLLocationManager()
        tracker = manager
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.delegate = self
        return manager
    }
    private func clearLocation() {
        tracker?.stopUpdatingLocation()
        tracker?.delegate = nil
        tracker = nil
        checking = false
        locationIssue = nil
        here = nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard tracker === manager else { return }
        updateLocationConsent(manager)
    }

    private func updateLocationConsent(_ manager: CLLocationManager) {
        if authorized(manager) {
            if !nearby { nearby = true }
            checkLocation()
        } else if manager.authorizationStatus != .notDetermined {
            nearby = false
            locationIssue = "Location is unavailable. Check Privacy & Security."
        }
    }
    private func authorized(_ manager: CLLocationManager) -> Bool {
        #if os(macOS)
        manager.authorizationStatus == .authorizedAlways
        #else
        manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse
        #endif
    }
    private func checkLocation() {
        guard !checking, foreground, nearby, calendar || reminders else { return }
        let manager = locationManager()
        guard authorized(manager) else { updateLocationConsent(manager); return }
        if recentLocation == nil { here = nil }
        manager.desiredAccuracy = reminders && items.contains(where: { !$0.arrivals.isEmpty }) ? kCLLocationAccuracyNearestTenMeters : kCLLocationAccuracyHundredMeters
        checking = true
        manager.requestLocation()
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard tracker === manager, foreground, nearby else { return }
        checking = false
        here = locations.last { $0.horizontalAccuracy >= 0 && abs($0.timestamp.timeIntervalSinceNow) < 120 } ?? recentLocation
        locationIssue = here == nil ? "Waiting for a current location." : nil
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        guard tracker === manager else { return }
        checking = false
        here = recentLocation
        locationIssue = here == nil ? "Location unavailable. Waddleby will check again while open." : nil
    }
}
