import Observation
import SwiftUI

enum AppTab: Hashable {
    case chat, forYou, tasks, activity, artifacts, settings
    /// Linked accounts, a page inside Artifacts.
    case apps
}

struct TaskRoute: Hashable { let id: String }
struct ActivityRoute: Hashable {}
struct AppsRoute: Hashable {}
struct TravelRoute: Hashable {}
struct DocumentRoute: Hashable { let id, topic: String }

enum Destination: String, Identifiable, Hashable {
    case profile = "Profile"
    case topic = "Topic details"
    case history = "Activity"
    case personalize = "Edit Assistant"
    case pause = "Pause all"
    var id: String { rawValue }
}

struct Topic: Identifiable, Hashable {
    var title: String
    var note: String
    var pinned = false
    var done = false
    var flag = ""
    var openWork = false
    var id = UUID()
    var revision = 0
}

@Observable final class Model {
    #if os(macOS)
    let meetingNotes = MeetingNotes()
    let huddles = HuddleMonitor()
    #endif
    @ObservationIgnored lazy var callHistory = CallHistory()
    let call = VoiceSession()
    private(set) var deviceContext: DeviceContext?
    var server: ServerChat? {
        didSet {
            if oldValue !== server {
                deviceContext?.suspend()
                deviceContext = server.map { DeviceContext(account: $0.account.id) }
                if call.started != nil { call.end(self) }
            }
            call.dictation.cancel()
            sheet = nil
            searchRequest = nil
            selectedTopic = nil
            showingAdvanced = false
            showingDetails = false
            #if os(macOS)
            paneWaits = false
            sidebarForSearch = false
            #endif
            hubPath = NavigationPath()
            besideItems.removeAll()
            hub = nil
            compactColumn = .detail
        }
    }
    var restoreProblem: ChatError?
    let steps = SteadyStep()

    init() { restoreConnection() }

    func restoreConnection() {
        guard server == nil else { return }
        do {
            server = try ServerChat.restore()
            restoreProblem = nil
        } catch { restoreProblem = error as? ChatError ?? .keychain }
    }

    var readOnly: Bool { server?.mode == nil || server?.readProblem != nil }

    // MARK: - Assistant

    var givenName = UserDefaults.standard.string(forKey: "assistant.givenName") ?? "Pip" {
        didSet { UserDefaults.standard.set(givenName, forKey: "assistant.givenName") }
    }
    var name: String {
        if let identity = server?.workspace?.identity, identity.rev > 0 { return identity.name }
        return String(givenName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48)).nonEmpty ?? "Pip"
    }
    var plumage: Plumage {
        if let identity = server?.workspace?.identity, identity.rev > 0 {
            return Plumage(rawValue: identity.color) ?? .lake
        }
        return localPlumage
    }
    var localPlumage = Plumage(rawValue: UserDefaults.standard.string(forKey: "assistant.palette") ?? "") ?? .lake {
        didSet { UserDefaults.standard.set(localPlumage.rawValue, forKey: "assistant.palette") }
    }
    var photoData = UserDefaults.standard.data(forKey: "assistant.avatar") {
        didSet {
            UserDefaults.standard.set(photoData, forKey: "assistant.avatar")
            photo = Self.decodePhoto(photoData)
        }
    }
    private(set) var photo = Model.decodePhoto(UserDefaults.standard.data(forKey: "assistant.avatar"))

    static func decodePhoto(_ data: Data?) -> Image? {
        guard let data else { return nil }
        #if os(macOS)
        return NSImage(data: data).map { Image(nsImage: $0) }
        #else
        return UIImage(data: data).map { Image(uiImage: $0) }
        #endif
    }

    // MARK: - Conversations

    var visibleTopics: [Topic] {
        guard let server, let workspace = server.workspace else { return [] }
        return workspace.topics.compactMap { row -> Topic? in
            guard let id = UUID(uuidString: row.id) else { return nil }
            let tasks = workspace.tasks.filter { $0.topicId == row.id && !$0.closed }
            let waiting = server.openPrompts.contains { $0.topicId == row.id }
            let progress = tasks.first { ["running", "queued", "waiting"].contains($0.state) }
            let fallback = tasks.isEmpty ? "No open tasks" : "\(tasks.count) open " + (tasks.count == 1 ? "task" : "tasks")
            let note = waiting ? "Waiting for you" : progress?.state.capitalized ?? row.status.nonEmpty ?? fallback
            return Topic(title: row.title, note: note,
                         pinned: row.pinned, done: row.archived, flag: waiting ? "Needs you" : (server.hasUnread(row) ? "Unread" : ""),
                         openWork: !tasks.isEmpty, id: id, revision: row.rev)
        }
    }

    var selectedTopic: UUID? {
        didSet { server?.selectedTopicID = selectedTopic?.uuidString.lowercased() }
    }
    var topic: Topic? { visibleTopics.first { $0.id == selectedTopic } }

    // MARK: - Pages and panes

    var hubPath = NavigationPath()
    var sheet: Destination?
    var showingAdvanced = false
    #if os(macOS)
    /// What is beside the conversation. For You and the other pages cover every chat, so they come
    /// first and stay while the person moves between chats. Closing them shows what was there before.
    enum Pane: Hashable {
        case hub, item(String), details, advanced
    }
    var pane: Pane? {
        hub != nil ? .hub : coveredPane
    }
    /// What closing For You and the other pages brings back.
    var coveredPane: Pane? {
        if let beside { return .item(beside.id) }
        return showingDetails ? .details : showingAdvanced ? .advanced : nil
    }
    /// In a small window the sidebar takes the pane's place. What was open waits.
    var paneWaits = false
    /// The sidebar only came out for a search and goes away after it.
    var sidebarForSearch = false

    /// The next or previous conversation in the order of the list.
    func step(_ by: Int) {
        let open = visibleTopics.filter { !$0.done }
        let order: [UUID?] = [nil] + (open.filter(\.pinned) + open.filter { !$0.pinned }).map(\.id)
        let current = order.firstIndex(of: selectedTopic) ?? 0
        select(.chat, topic: order[(current + by + order.count) % order.count])
    }

    func startSearch() {
        sidebarForSearch = sidebarForSearch || columns == .detailOnly
        showColumns(.all)
        searchRequest = UUID()
    }
    func endSearch() {
        guard sidebarForSearch else { return }
        sidebarForSearch = false
        showColumns(.detailOnly)
    }

    /// The split view can also collapse the pane, which closes everything in it.
    var inspector: Bool {
        get { pane != nil && !paneWaits }
        set {
            guard !newValue else { return }
            hub = nil
            besideItems[key] = nil
            showingDetails = false
            showingAdvanced = false
            paneWaits = false
        }
    }
    func closePane() {
        withAnimation(.snappy) {
            switch pane {
            case .hub: hub = nil
            case .item:
                closeBeside()
                showingDetails = false
                showingAdvanced = false
            default: inspector = false
            }
        }
    }
    #endif

    // MARK: - State

    var displayedState: GestureStateName {
        if call.live != nil { return call.indicator }
        switch server?.activity {
        case .thinking: return .thinking
        case .working: return .working
        case .needs: return .needs
        default: return paused ? .sleeping : .idle
        }
    }
    var stateName: String {
        guard let server else { return "Not connected" }
        return server.readProblem == nil ? displayedState.rawValue : "Status unavailable"
    }
    var paused: Bool { server?.workspace?.paused ?? false }
    /// A call or a meeting on this device. The server only learns that its owner is busy.
    var localMeeting: Bool {
        #if os(macOS)
        if meetingNotes.phase == .listening || meetingNotes.phase == .paused || meetingNotes.huddlePID != nil { return true }
        #endif
        return call.started != nil
    }
    var quiet = UserDefaults.standard.object(forKey: "alerts.quiet") as? Bool ?? true {
        didSet { UserDefaults.standard.set(quiet, forKey: "alerts.quiet") }
    }
    var showAlerts = UserDefaults.standard.object(forKey: "alerts.showAlerts") as? Bool ?? false {
        didSet { UserDefaults.standard.set(showAlerts, forKey: "alerts.showAlerts") }
    }
    var showingDetails = false
    var searchRequest: UUID?
    var composerRequest = 0
    #if os(macOS)
    /// Three columns need room. In a narrow window the sidebar steps aside for the pane and returns
    /// after it. If someone asks for the sidebar, the pane waits instead.
    var columns = NavigationSplitViewVisibility.all
    var narrow = false {
        didSet { if !narrow { paneWaits = false } }
    }
    /// Whether the pane is on screen. It follows `inspector`, once there is room.
    private(set) var showsPane = false
    private var sidebarWaits = false
    private var sidebarLeft = Date.distantPast

    private func hideSidebar() {
        guard columns != .detailOnly else { return }
        columns = .detailOnly
        sidebarLeft = .now
    }

    func showColumns(_ wanted: NavigationSplitViewVisibility) {
        if wanted == .detailOnly {
            if paneWaits { sidebarWaits = true }
            hideSidebar()
            paneWaits = false
        } else if narrow && inspector {
            paneWaits = true
            sidebarWaits = true
        } else {
            columns = wanted
        }
    }

    /// One side leaves before the other arrives. Three columns at once make the window grow.
    func fitColumns() {
        if inspector {
            if narrow && columns != .detailOnly {
                sidebarWaits = true
                hideSidebar()
            } else if !narrow && sidebarWaits {
                sidebarWaits = false
                columns = .all
            }
            let wait = narrow && !showsPane ? 0.35 + sidebarLeft.timeIntervalSinceNow : 0
            guard wait > 0 else { showsPane = true; return }
            Task {
                try? await Task.sleep(for: .seconds(wait))
                if inspector { showsPane = true }
            }
        } else {
            showsPane = false
            guard sidebarWaits else { return }
            Task {
                if narrow { try? await Task.sleep(for: .seconds(0.6)) }
                guard sidebarWaits, !inspector else { return }
                sidebarWaits = false
                columns = .all
            }
        }
    }
    #else
    var columns = NavigationSplitViewVisibility.all
    #endif
    var canCompose: Bool { server != nil && topic?.done != true }

    func openOverview() {
        guard selectedTopic != nil else { return }
        #if os(macOS)
        if pane != .details { toggleDetails() }
        #else
        showingAdvanced = false
        sheet = .topic
        #endif
    }

    #if os(macOS)
    func toggleDetails() {
        let showing = pane == .details && !paneWaits
        withAnimation(.snappy) {
            inspector = false
            showingDetails = !showing
        }
    }

    func openAdvancedInspector() {
        withAnimation(.snappy) {
            inspector = false
            showingAdvanced = true
        }
    }
    #endif

    private var mainKey: String { server?.account.id.uuidString ?? "setup" }
    var key: String { selectedTopic?.uuidString ?? mainKey }

    private(set) var besideItems: [String: BesideItem] = [:]
    /// The shared browser while the owner has it open in full.
    var browser: BrowserSeat?
    /// The form the owner fills in. Only memory holds it, and closing it forgets everything.
    var secureForm: FormSeat?
    /// What the owner started to write to a job.
    var jobDrafts: [String: String] = [:]
    var beside: BesideItem? { besideItems[key] }
    /// An iPhone opens in the main conversation. The list is one step back.
    var compactColumn = NavigationSplitViewColumn.detail
    var compactWidth = true
    /// Settings and For You stand at the side of the conversation instead of above the list.
    var sideControls = false
    /// An open display can show a call next to the item it is about. Otherwise the call covers the app.
    var callSharesDisplay: Bool { !compactWidth && beside != nil }

    /// For You, Tasks, Activity or Artifacts. Over the conversation on iPhone and iPad, beside it on Mac.
    var hub: AppTab? {
        didSet {
            #if os(macOS)
            if hub == nil { hubPath = NavigationPath() }
            #endif
        }
    }

    func openBeside(_ item: BesideItem) {
        withAnimation(.snappy) {
            besideItems[key] = item
            #if os(macOS)
            hub = nil
            showingDetails = false
            showingAdvanced = false
            paneWaits = false
            #else
            compactColumn = .detail
            columns = .detailOnly
            #endif
        }
    }

    func closeBeside() {
        guard beside != nil else { return }
        withAnimation(.snappy) {
            besideItems[key] = nil
            #if os(iOS)
            columns = .all
            #endif
        }
    }

    /// By the ID the server uses. Main Chat has one too, but it isn't a topic.
    func open(conversation id: String) {
        select(.chat, topic: id == server?.account.chatId ? nil : UUID(uuidString: id))
    }

    func select(_ target: AppTab, topic: UUID? = nil) {
        sheet = nil
        #if os(iOS)
        // Going somewhere else leaves the call running in its bar.
        call.expanded = false
        #endif
        guard target == .chat else {
            #if os(macOS)
            paneWaits = false
            #endif
            hubPath = NavigationPath()
            if target == .apps { hubPath.append(AppsRoute()) }
            withAnimation(.snappy) { hub = target == .apps ? .artifacts : target }
            return
        }
        #if os(iOS)
        // The conversation is underneath everything else.
        hub = nil
        compactColumn = .detail
        #endif
        selectedTopic = topic
        #if os(macOS)
        endSearch()
        #else
        columns = beside == nil ? .all : .detailOnly
        #endif
    }

    /// Why a topic can't be archived yet.
    func archiveBlock(_ topic: Topic) -> String? {
        if topic.done { return nil }
        let id = topic.id.uuidString.lowercased(), workspace = server?.workspace
        if call.started != nil && call.topicID == topic.id { return "End the call before archiving." }
        if server?.openPrompts.contains(where: { $0.topicId == id }) == true {
            return "Answer what waits for you in this topic first."
        }
        if workspace?.records?.contains(where: { $0.topicId == id && $0.waiting > 0 }) == true {
            return "Resolve the pending updates in Timeline & Changes first."
        }
        if workspace?.commitments?.contains(where: { $0.active && $0.topicId == id }) == true {
            return "Finish or stop tracking the commitments in this topic first."
        }
        if workspace?.monitors?.contains(where: { $0.topicId == id && $0.status == "active" }) == true {
            return "Stop or pause active monitors before archiving."
        }
        if workspace?.schedules?.contains(where: { $0.topicId == id }) == true {
            return "Cancel the schedules in this topic before archiving."
        }
        if topic.openWork { return "Finish or cancel the open tasks first." }
        return nil
    }

    func done(_ id: UUID, _ complete: Bool) {
        guard !readOnly, let server, let current = visibleTopics.first(where: { $0.id == id }),
              !complete || archiveBlock(current) == nil else { return }
        Task {
            let saved = await server.perform(complete ? "archive" : "restore", target: id.uuidString.lowercased(), rev: current.revision)
            if saved != nil, complete, self.server === server, selectedTopic == id { select(.chat) }
        }
    }
}

extension String { var nonEmpty: String? { isEmpty ? nil : self } }

extension View {
    @ViewBuilder func inlineTitle() -> some View {
        #if os(iOS)
            self.navigationBarTitleDisplayMode(.inline)
        #else
            self
        #endif
    }
}
