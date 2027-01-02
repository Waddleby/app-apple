import Foundation
import Observation

/// Whatever changes the state is in this file, so that the state can stay private. The extensions in other files only read it.
@Observable final class ServerChat {
    private(set) var account: ChatAccount
    let api: ChatAPI
    private let outbox: ChatOutbox

    private(set) var messages: [ServerMessage] = []
    private(set) var workspace: ChatWorkspace?
    /// Belongs to exactly this workspace. Nil if it came from a server or an answer without a tag.
    private var workspaceTag: String?
    private(set) var mode: ChatPage.Mode?
    private var cursor: Int?
    private(set) var readProblem: ChatError?
    private(set) var live = false
    private var reading = false
    private var initialPageHasMore = false
    private var reachedStart: Set<String> = []
    private(set) var loadingEarlier = false
    private(set) var earlierProblem: ChatError?
    /// Prompts whose message was read again. Once is enough, also if they still look open.
    private var lookedUp = Set<String>()
    /// By the message they answer.
    private(set) var partials: [String: ChatPreview] = [:]
    /// The server notifies this device about an answer that arrives after the owner left.
    var inFront = false { didSet { tellPresence() } }

    // MARK: Saved copy

    /// What this device kept from last time. It has a view of its own and never mixes with the conversation. Gone with the
    /// first answer of the server.
    private(set) var saved: RecentMessages.Saved?
    private let recent: RecentMessages?
    private var forgotten = false
    private var remembered: (rows: [RecentMessages.Saved.Row], date: Date)?
    /// When the server last answered. Only that counts as contact, never the time of saving.
    private var confirmed: Date?
    /// The newest page of Main Chat as the server last sent it, up to the last message known by then. Only this and what
    /// came later may be kept. Nil after any time without the server, because nothing tells what it deleted meanwhile.
    private var newest: (rows: [ServerMessage], last: Int)?
    /// The last list of prompts had every approval. Without it nobody knows which messages wait for one.
    private var knowsApprovals = true
    @ObservationIgnored var clock: () -> Date = { .now }

    // MARK: Prompts

    /// Everything open and what was settled recently, as the last complete answer had it.
    private(set) var prompts: [Prompt] = []
    /// Approvals from before the gateway stopped answering. They stay readable, without actions.
    private(set) var stalePrompts = Set<String>()
    /// What was entered and not sent. It outlives a refresh and a failed send, and goes once the prompt is settled.
    var promptDrafts: [String: PromptDraft] = [:]
    private(set) var deciding = Set<String>()
    /// Why the last try to decide did not work, by prompt.
    private(set) var promptProblems: [String: ChatError] = [:]
    /// Why the server made no new request, in its words.
    private(set) var againRefusals: [String: String] = [:]
    /// Commands whose reply got lost. The same decision is sent again under the same ID.
    private var lostCommands: [PromptCommand] = []

    // MARK: Sending

    private(set) var pending: ChatCommand?
    private(set) var sending = false
    private(set) var sendProblem: ChatError?
    private(set) var uploadProgress: Double?
    private var drafts: [String: String] = [:]
    private let draftStore: DraftStore
    private(set) var fileDrafts: [Upload] = []
    private var replies: [String: Reply] = [:]
    private var tellCommands: [String: ChatCommand] = [:]

    // MARK: Work, memory and calls

    private(set) var changingWork = false
    var workProblem: ChatError?
    private(set) var memory: ChatMemory?
    private var topicMemories: [String: ChatMemory] = [:]
    private(set) var savingMemory = false
    private(set) var pushEnabled = false
    var pushStatus: String?
    /// The running call, until its record is stored or could not be.
    var openCall: String?
    /// The call is on screen and can show what Pip asks in it.
    private(set) var callAsks = false
    /// What already waited when the call started. It stays in For You, so a call is only about itself.
    private var beforeCall = Set<String>()
    private let thumbnails: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = 12 << 20
        return cache
    }()

    // MARK: On screen

    var selectedTopicID: String? {
        didSet {
            guard oldValue != selectedTopicID else { return }
            messageTarget = nil
            if sendProblem == .tooLong { sendProblem = nil }
            restoreFileDrafts()
        }
    }
    var messageTarget: MessageAnchor?
    /// A chip in the text asks the image below it to open.
    var imageToOpen: String?
    /// What For You has shown since it opened.
    var inbox = InboxSession()
    let cardsInView = CardsInView()
    private var seen: [String: Int]
    private let seenKey: String

    init(account: ChatAccount, api: ChatAPI, outbox: ChatOutbox, first: ChatPage? = nil, recent: RecentMessages? = nil) throws {
        self.recent = recent
        self.account = account
        self.api = api
        api.chatId = account.chatId
        self.outbox = outbox
        seenKey = "waddleby.lastSeen." + account.id.uuidString
        seen = UserDefaults.standard.dictionary(forKey: seenKey) as? [String: Int] ?? [:]
        draftStore = DraftStore(account.id)
        drafts = draftStore.load(earlier: "waddleby.drafts." + account.id.uuidString)
        pending = try outbox.load()
        restoreFileDrafts()
        if let first { try accept(first, initial: true); confirmed = .now } else { saved = recent?.load() }
        api.onPreview = { [weak self] preview in
            guard let preview else { self?.partials.removeAll(); return }
            guard let self else { return }
            var next = preview
            next.writes = preview.phase == "writing" || preview.phase == "finishing" && partials[preview.replyTo]?.writes == true
            partials[preview.replyTo] = preview.phase == nil || !preview.text.isEmpty ? nil : next
        }
    }

    static func restore() throws -> ServerChat? {
        guard let account = try ChatAccount.load() else {
            RecentMessages.wipe()
            return nil
        }
        let api = try ChatAPI(address: account.origin.absoluteString, token: account.token, access: account.access)
        return try ServerChat(account: account, api: api, outbox: ChatOutbox(account.id), recent: RecentMessages(account))
    }

    static func connect(code: String, platform: String, name: String, access: AccessHeader? = nil) async throws -> ServerChat {
        let api = try await ChatAPI.pair(code: code, platform: platform, name: name, access: access)
        defer { api.disconnect() }
        let (chatId, first) = try await api.firstPage()
        try Task.checkCancellation()
        let id = ChatAccount.connectionID(origin: api.origin, chatID: chatId)
        let account = ChatAccount(id: id, origin: api.origin, token: api.token, chatId: chatId, access: access)
        RecentMessages.wipe()
        let chat = try ServerChat(account: account, api: api, outbox: ChatOutbox(account.id), first: first, recent: RecentMessages(account))
        try account.save()
        account.rememberConnection()
        // Only a connection that lasts keeps anything.
        chat.remember()
        return chat
    }

    /// Connects again with another key for the proxy, or without one.
    func use(_ access: AccessHeader?) async throws {
        var changed = account
        changed.access = access
        try changed.update()
        account = changed
        api.access = access
        api.disconnect()
        await refresh()
    }

    /// Main Chat has the ID of the whole chat.
    var conversationID: String { selectedTopicID ?? account.chatId }
    var visibleMessages: [ServerMessage] { messages.filter { $0.topicId == selectedTopicID } }
}

// MARK: - Reading

extension ServerChat {
    private func tellPresence() {
        if mode != nil { api.present(inFront) }
    }

    /// A window reads the chat, and so does a call, which goes on without one. One of them reads at a time. The other
    /// waits and takes over.
    func synchronize() async {
        while reading {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
        }
        guard !Task.isCancelled else { return }
        reading = true
        defer {
            api.disconnect()
            live = false
            reading = false
        }
        expire()
        newest = nil
        while !Task.isCancelled {
            // The socket subscribes before serving the initial page. Changes that arrive
            // during pagination stay buffered until the cursor has caught up.
            await catchUp()
            if readProblem == nil, let updates = api.updates {
                tellPresence()
                live = true
                for await _ in updates {
                    if Task.isCancelled { return }
                    await catchUp()
                    if readProblem != nil { break }
                }
                live = false
                newest = nil
            } else {
                let interval = readProblem != nil ? 10 : (replyActivity == nil ? 3 : 1)
                do { try await Task.sleep(for: .seconds(interval)) }
                catch { return }
            }
        }
    }

    /// Reads what is new. After a time without the server also the newest page, for the saved copy alone. If that fails, the
    /// copy goes and the next update tries again. Leaving the app in between says nothing about the copy, so it stays.
    func catchUp() async {
        await refresh()
        guard !Task.isCancelled, recent != nil, readProblem == nil, newest == nil else { return }
        let last = messages.last?.seq ?? 0
        do {
            let page = try await page(scope: account.chatId)
            try Task.checkCancellation()
            guard page.messages.allSatisfy({ $0.topicId == nil }) else { throw ChatError.response }
            // One that arrived in the meantime comes with the next update, together with what it asks.
            newest = (page.messages.filter { $0.seq <= last }, last)
            remember()
        } catch { if !Task.isCancelled { dropSaved() } }
    }

    func refresh() async {
        var answered = false
        do {
            if cursor == nil {
                try accept(await page(), initial: true)
                answered = true
            } else {
                var after = cursor ?? 0
                while !Task.isCancelled {
                    let page = try await page(after: after)
                    if let first = page.messages.first, first.seq <= after { throw ChatError.response }
                    try accept(page, initial: false)
                    answered = true
                    guard page.more, let last = page.messages.last else { break }
                    after = last.seq
                }
            }
            try await refreshMissingPrompts()
            try Task.checkCancellation()
            readProblem = nil
            confirmed = clock()
            remember()
        } catch {
            // Half an answer, also for someone who leaves. The old copy may have what the server just took back.
            if answered { dropSaved() }
            if !Task.isCancelled {
                readProblem = error as? ChatError ?? .unavailable
                newest = nil
                expire()
            }
            // The owner removed this device.
            if error as? ChatError == .unauthorized {
                saved = nil
                remembered = nil
                recent?.wipe()
            }
        }
    }

    /// Everything open is in the list, but only what was settled recently. After a long disconnect, reload the affected
    /// history windows without moving the catch-up cursor or inferring an answer from absence.
    private func refreshMissingPrompts() async throws {
        let known = Set(prompts.map(\.id))
        var before = Int.max
        for row in messages.reversed() where row.seq < before {
            guard asked(by: row).contains(where: { !$0.isApproval && $0.state == "pending" && !known.contains($0.id) && !lookedUp.contains($0.id) }) else { continue }
            lookedUp.formUnion(asked(by: row).map(\.id))
            try Task.checkCancellation()
            let window = try await page(before: row.seq + 1)
            guard window.messages.last?.id == row.id else { throw ChatError.response }
            try merge(window)
            before = window.messages.first?.seq ?? row.seq
        }
    }

    private func page(before: Int? = nil, after: Int? = nil, scope: String? = nil) async throws -> ChatPage {
        let page = try await api.page(before: before, after: after, scope: scope, tag: workspaceTag)
        // An answer to a command can replace the workspace in the meantime. Then what was left out is missing.
        if page.workspaceUpdate == nil || page.workspaceTag == workspaceTag { return page }
        return try await api.page(before: before, after: after, scope: scope)
    }

    private func accept(_ page: ChatPage, initial: Bool) throws {
        try Task.checkCancellation()
        try merge(page)
        let version = page.workspace?.version ?? page.workspaceUpdate?.version
        if let update = page.prompts { receive(update) }
        pushEnabled = page.pushEnabled == true
        if initial {
            initialPageHasMore = page.more
            newest = (page.messages, page.messages.last?.seq ?? 0)
        }
        // Only a complete history snapshot covers the workspace clock. An
        // optimistic send, work command or partial page must never skip a message.
        let covered = !page.more ? version : nil
        cursor = max(cursor ?? 0, page.messages.last?.seq ?? 0, covered ?? 0)
        if let pending, !sending, confirmed(pending, in: page.messages) { clearPending() }
    }

    private func merge(_ page: ChatPage) throws {
        guard page.chatId == account.chatId else { throw ChatError.response }
        let replaced = mergeWorkspace(page)
        mode = page.mode
        if saved != nil { saved = nil }
        mergeMemory(page)
        guard !page.messages.isEmpty || page.replyChanges?.isEmpty == false || replaced else { return }
        mergeMessages(page)
        settlePrompts()
    }

    /// Returns whether the page brought another workspace, and not only news about the one the app has.
    private func mergeWorkspace(_ page: ChatPage) -> Bool {
        let previous = workspace?.version
        var replaced = false
        // With a tag, other content at the same version is news too. Something expired or quiet hours began.
        if let snapshot = page.workspace, snapshot.version > (previous ?? -1)
            || snapshot.version == previous && page.workspaceTag != nil && page.workspaceTag != workspaceTag {
            workspace = snapshot
            workspaceTag = page.workspaceTag
            replaced = true
        } else if let update = page.workspaceUpdate, page.workspaceTag == workspaceTag, update.version >= previous ?? 0 {
            if update.version != previous { workspace?.version = update.version }
            if update.connections != workspace?.connections { workspace?.connections = update.connections }
        } else if let next = page.workspace, next.version == previous, next.connections != workspace?.connections {
            // Provider heartbeats have no message cursor. Only the status
            // projection may change within an existing workspace revision.
            workspace?.connections = next.connections
        }
        return replaced
    }

    private func mergeMessages(_ page: ChatPage) {
        var rows = Dictionary(uniqueKeysWithValues: messages.map { ($0.seq, $0) })
        for update in page.replyChanges ?? [] { rows[update.seq]?.apply(update) }
        for row in page.messages where rows[row.seq].map(row.replaces) != false { rows[row.seq] = row }
        var sorted = rows.values.sorted { $0.seq < $1.seq }
        for index in sorted.indices {
            if let links = sorted[index].scheduleLinks {
                sorted[index].scheduleLinks = links.map { $0.resolved(in: workspace) }
            }
        }
        if messages != sorted { messages = sorted }
    }

    var hasEarlier: Bool { initialPageHasMore && !reachedStart.contains(conversationID) }

    func earlier() async {
        guard hasEarlier, !loadingEarlier else { return }
        let selected = selectedTopicID
        let scope = selected ?? account.chatId
        let before = visibleMessages.first?.seq
        loadingEarlier = true
        defer { loadingEarlier = false }
        do {
            let page = try await page(before: before, scope: workspace == nil ? nil : scope)
            try Task.checkCancellation()
            guard page.messages.allSatisfy({ $0.topicId == selected }) else { throw ChatError.response }
            try merge(page)
            if !page.more { reachedStart.insert(scope) }
            earlierProblem = nil
        } catch {
            if !Task.isCancelled { earlierProblem = error as? ChatError ?? .unavailable }
        }
    }

    /// Keep history contiguous so an exact jump cannot skip intervening pages.
    func locate(_ target: MessageAnchor) async -> Bool {
        let topic = selectedTopicID
        if target.seq > (cursor ?? 0) { await refresh() }
        while selectedTopicID == topic && !Task.isCancelled {
            let rows = visibleMessages
            if let found = rows.first(where: { $0.seq == target.seq }) { return found.id == target.id }
            guard hasEarlier, !loadingEarlier, target.seq < (rows.first?.seq ?? Int.max) else { return false }
            await earlier()
            guard earlierProblem == nil, visibleMessages.first?.seq != rows.first?.seq else { return false }
        }
        return false
    }
}

private extension ServerMessage {
    mutating func apply(_ change: ChatPage.ReplyChange) {
        guard author == .owner, id == change.id, change.rev > rev else { return }
        rev = change.rev
        if let record = change.call { call = record }
        state = change.state
        steeredInto = change.steeredInto
        canRetry = change.canRetry
        retrying = change.retrying
        movedAt = change.movedAt
    }

    /// A delayed send response can arrive after the live update that saw its reply.
    func replaces(_ known: ServerMessage) -> Bool { rev >= known.rev }
}

// MARK: - Saved copy

extension ServerChat {
    /// Keeps the newest messages of Main Chat for the next start, as the server last confirmed them. If its answer leaves
    /// something open, nothing is kept. Without news it saves only when the app leaves the screen or after some
    /// hours. An older time of contact only makes it go earlier.
    func remember(leaving: Bool = false) {
        guard let recent, !forgotten, mode != nil, let confirmed else { return }
        guard knowsApprovals else { return dropSaved() }
        // Whatever asks or waits for an approval, in any conversation. The list has open ones and those settled recently.
        let asking = Set(prompts.compactMap { message(of: $0)?.id })
        guard let newest else {
            // The comparison comes next. Whoever leaves before its answer must not keep what waits for an approval now.
            if remembered?.rows.contains(where: { asking.contains($0.id) }) == true { dropSaved() }
            return
        }
        let later = messages.reversed().prefix { $0.seq > newest.last }.reversed()
        let rows = Array((newest.rows + later).filter { $0.topicId == nil && !asking.contains($0.id) }
            .compactMap(RecentMessages.Saved.Row.init).suffix(RecentMessages.limit))
        if let remembered, rows == remembered.rows, !recent.failed {
            guard confirmed != remembered.date, leaving || confirmed.timeIntervalSince(remembered.date) > 6 * 3600 else { return }
        }
        remembered = (rows, confirmed)
        recent.save(rows, date: confirmed)
    }

    private func dropSaved() {
        remembered = nil
        recent?.remove()
    }

    /// This connection ends. An answer that is still on its way saves nothing anymore.
    func forgetSaved() {
        forgotten = true
        saved = nil
        recent?.wipe()
    }

    /// Without contact for too long this device may have been removed. Then nothing stays, on screen or on the device.
    private func expire() {
        guard let recent, let last = confirmed ?? saved?.date, !RecentMessages.isCurrent(last, at: clock()) else { return }
        recent.wipe()
        (saved, remembered, confirmed, newest, cursor, mode, workspace, workspaceTag, memory) = (nil, nil, nil, nil, nil, nil, nil, nil, nil)
        messages = []
        prompts = []
        topicMemories = [:]
        reachedStart = []
        initialPageHasMore = false
    }
}

// MARK: - Deciding

extension ServerChat {
    /// One question, one coding agent, or approvals of one group. A second tap while it is on its way sends nothing.
    @discardableResult func decide(_ decisions: [PromptDecision]) async -> Bool {
        let ids = Set(decisions.map(\.id))
        guard !decisions.isEmpty, ids.count == decisions.count, deciding.isDisjoint(with: ids),
              ids.allSatisfy({ id in prompts.contains { $0.id == id && canDecide($0) } }) else { return false }
        return await send(lostCommands.last { $0.decisions == decisions } ?? PromptCommand(decisions: decisions))
    }

    /// Has the server make a new request of one that ended. It decides nothing, and two taps lead to the same request.
    func askAgain(_ prompt: Prompt) async -> Prompt? {
        let next = await change(prompt, "again")?.next
        return next.flatMap { id in prompts.first { $0.id == id } }
    }
    /// Forgets a request that ended before its day is over.
    func remove(_ prompt: Prompt) async { _ = await change(prompt, "dismiss") }

    /// For a request that ended. Nothing can run, so a missing reply is only a reason to try again.
    private func change(_ prompt: Prompt, _ action: String) async -> PromptOutcome? {
        guard canAskAgain(prompt), deciding.insert(prompt.id).inserted else { return nil }
        promptProblems[prompt.id] = nil
        againRefusals[prompt.id] = nil
        var outcome: PromptOutcome?
        do {
            outcome = try await api.decide(PromptCommand(decisions: [.init(id: prompt.id, action: action)])).first
            if action == "again", outcome?.next == nil { againRefusals[prompt.id] = outcome?.result?.nonBlank ?? "This can’t be asked again." }
        } catch {
            let problem = error as? ChatError ?? .unavailable
            promptProblems[prompt.id] = problem == .promptLost ? .unavailable : problem
        }
        deciding.remove(prompt.id)
        await refresh()
        return outcome
    }

    /// Whether a reply is missing. The decision may have worked, whatever the clock or the list says.
    func isLost(_ prompt: Prompt) -> Bool { lostCommand(prompt) != nil }

    private func lostCommand(_ prompt: Prompt) -> PromptCommand? { lostCommands.last { $0.decisions.contains { $0.id == prompt.id } } }

    /// Asks what became of a decision by repeating its command. The server answers, and runs nothing twice.
    @discardableResult func checkAgain(_ prompt: Prompt) async -> Bool {
        guard let command = lostCommand(prompt), deciding.isDisjoint(with: command.decisions.map(\.id)) else { return false }
        return await send(command)
    }

    private func send(_ command: PromptCommand) async -> Bool {
        let ids = Set(command.decisions.map(\.id))
        deciding.formUnion(ids)
        for id in ids { promptProblems[id] = nil }
        lostCommands.removeAll { $0.commandId == command.commandId }
        var done = false
        do {
            for outcome in try await api.decide(command) {
                guard let index = prompts.firstIndex(where: { $0.id == outcome.id }) else { continue }
                prompts[index].state = outcome.state
                prompts[index].result = outcome.result
            }
            done = true
        } catch {
            let problem = error as? ChatError ?? .promptLost
            if problem == .promptLost { lostCommands.append(command) }
            for id in ids { promptProblems[id] = problem }
        }
        settlePrompts()
        await refresh()
        deciding.subtract(ids)
        return done
    }

    private func receive(_ update: Prompts) {
        knowsApprovals = !update.partial
        // A prompt whose reply is missing stays too, until the server says what became of it.
        let kept = prompts.filter { old in (update.partial && old.isApproval || isLost(old) || deciding.contains(old.id)) && !update.items.contains { $0.id == old.id } }
        let items = update.items + kept
        // Nothing redraws while everything is the same.
        if prompts != items { prompts = items }
        let stale = Set(kept.filter { $0.state == "pending" }.map(\.id))
        if stalePrompts != stale { stalePrompts = stale }
        settlePrompts()
    }

    /// Keeps what a message asked up to date, because a settled prompt leaves the list. Then clears what is over.
    private func settlePrompts() {
        for prompt in prompts {
            guard !prompt.isApproval, let index = messages.firstIndex(where: { $0.id == prompt.messageId }) else { continue }
            var asked = messages[index].prompts?.items ?? []
            if let old = asked.firstIndex(where: { $0.id == prompt.id }) {
                guard asked[old] != prompt else { continue }
                asked[old] = prompt
            } else { asked.append(prompt) }
            messages[index].prompts = Prompts(asked)
        }
        // What was entered stays until the prompt is settled. Recording a decision can still fail.
        for id in promptDrafts.keys where !prompts.contains(where: { $0.id == id && ["pending", "running"].contains($0.state) }) { promptDrafts[id] = nil }
        // Only the server's word ends a missing reply. A refusal still explains why this tap did nothing.
        func told(_ id: String) -> Bool { prompts.contains { $0.id == id && $0.state != "pending" } }
        lostCommands.removeAll { $0.decisions.allSatisfy { told($0.id) } }
        for (id, problem) in promptProblems where problem == .promptLost && told(id) { promptProblems[id] = nil }
    }
}

// MARK: - Drafts

extension ServerChat {
    var draft: String {
        get { drafts[conversationID] ?? "" }
        set {
            if sendProblem == .tooLong && newValue.utf8.count <= ChatCommand.limit { sendProblem = nil }
            setDraft(newValue, for: conversationID)
        }
    }

    private func setDraft(_ text: String, for key: String) {
        drafts[key] = text.isEmpty ? nil : text
        draftStore.save(drafts[key], for: key)
    }

    func prepareMainDraft(_ text: String) -> Bool { prepareDraft(text, for: account.chatId) }

    func prepareDraft(_ text: String, for topicID: String) -> Bool {
        guard pending == nil, drafts[topicID]?.isEmpty != false else { return false }
        do {
            guard try outbox.loadDraft(topicID).isEmpty else { return false }
        } catch { return false }
        setDraft(text, for: topicID)
        return true
    }

    struct Reply: Equatable {
        let message: String
        let text: String
        var answer, correction: String?
    }

    var reply: Reply? {
        get { replies[conversationID] }
        set { replies[conversationID] = newValue }
    }

    private func restoreFileDrafts() {
        do { fileDrafts = try outbox.loadDraft(conversationID) }
        catch { fileDrafts = []; sendProblem = .attachment }
    }

    func setFileDrafts(_ files: [Upload]) throws {
        try outbox.saveDraft(files, scope: conversationID)
        fileDrafts = files
    }

    enum AttachmentProblem: String, LocalizedError {
        case mixed = "Only images can be sent together."
        case full = "You can send up to 6 images at once."
        nonisolated var errorDescription: String? { rawValue }
    }

    /// Images collect up to the limit. A file chosen by itself replaces a single other one.
    func addFileDraft(_ file: Upload, alone: Bool) throws {
        if (fileDrafts + [file]).allSatisfy({ $0.kind == "image" }) {
            guard fileDrafts.count < Upload.imageLimit else { throw AttachmentProblem.full }
            try setFileDrafts(fileDrafts + [file])
        } else {
            guard fileDrafts.isEmpty || alone && fileDrafts.count == 1 else { throw AttachmentProblem.mixed }
            try setFileDrafts([file])
        }
    }

    /// The draft follows its images. A marker without one would point at nothing.
    func dropMarker(_ number: Int) {
        draft = ImageMarker.removing(number, from: draft, count: Upload.imageLimit)
    }

    func dropMarkers(after last: Int, topic: String?) {
        let key = topic ?? account.chatId
        guard var text = drafts[key], last < Upload.imageLimit else { return }
        for number in stride(from: Upload.imageLimit, to: last, by: -1) {
            text = ImageMarker.removing(number, from: text, count: Upload.imageLimit)
        }
        guard text != drafts[key] else { return }
        setDraft(text, for: key)
    }

    func workDraft(_ id: String) -> String { drafts["work." + id] ?? "" }

    func saveWorkDraft(_ text: String, id: String) {
        setDraft(text, for: "work." + id)
    }
}

// MARK: - Sending

extension ServerChat {
    func sendFromComposer(address: Reply?) async {
        guard address == reply, !sending, !changingWork, pending == nil else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // Two labels can look the same. Then the words stay the owner's own.
        func choice(_ question: Prompt) -> String? { question.question?.choices.filter { $0.label == text }.only?.id }
        let match = suggestedAnswer.flatMap { suggestion -> Reply? in
            prompt(suggestion.answer).flatMap(choice) == nil ? nil : suggestion
        }
        if let id = (address ?? match)?.answer {
            let key = conversationID
            let saved = draft
            guard !text.isEmpty, fileDrafts.isEmpty, text.utf8.count <= 4096,
                  let question = prompts.first(where: { $0.id == id && $0.topicId == key }), question.isQuestion, canDecide(question) else {
                workProblem = .invalidWork
                return
            }
            let picked = choice(question)
            if await decide([PromptDecision(id: id, action: "answer", selections: picked.map { [$0] }, text: picked == nil ? text : nil)]) {
                if drafts[key] == saved {
                    setDraft("", for: key)
                }
                if replies[key] == address { replies[key] = nil }
            } else { workProblem = promptProblems[id] }
            return
        }
        await send()
    }

    func send(retry: ChatCommand? = nil) async {
        guard !sending, pending == retry else { return }
        sending = true
        defer { sending = false; uploadProgress = nil }
        sendProblem = nil
        do {
            if pending == nil { try stageDraft() }
            guard let pending else { return }
            guard pending.chatId == account.chatId, pending.mode == mode?.rawValue else { throw ChatError.changed }
            if pending.upload != nil { uploadProgress = 0 }
            try merge(await api.send(pending) { self.uploadProgress = $0 })
            clearPending()
        } catch {
            // A live update can confirm a commit before a lost send response times out.
            if let pending, confirmed(pending, in: messages) {
                clearPending()
            } else {
                sendProblem = error as? ChatError ?? .unavailable
            }
        }
    }

    /// An empty field leaves nothing waiting.
    private func stageDraft() throws {
        guard let mode else { throw ChatError.unavailable }
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !fileDrafts.isEmpty, !ImageMarker.hasWords(text, count: fileDrafts.count) { text = fileDrafts.count > 1 ? "What’s in these images?" : "What’s in this file?" }
        guard !text.isEmpty else { return }
        guard text.utf8.count <= ChatCommand.limit else { throw ChatError.tooLong }
        var command = ChatCommand(commandId: UUID().uuidString.lowercased(), body: text,
                                  chatId: account.chatId, mode: mode, topicId: selectedTopicID)
        if let reply {
            guard reply.answer == nil else { throw ChatError.changed }
            command.quoteId = reply.message
            command.correctionFor = reply.correction
        }
        command.attach(fileDrafts)
        try stage(command)
        reply = nil
        if !fileDrafts.isEmpty {
            do { try setFileDrafts([]) }
            catch { throw ChatError.attachment }
        }
        draft = ""
    }

    private func stage(_ command: ChatCommand) throws {
        try outbox.save(command)
        pending = command
    }

    private func confirmed(_ command: ChatCommand, in rows: [ServerMessage]) -> Bool {
        command.chatId == account.chatId && rows.contains {
            $0.id == command.commandId && $0.quote?.id == command.quoteId && $0.quote?.correctionFor == command.correctionFor && $0.topicId == command.topicId && $0.author == .owner && $0.body == command.body && command.matches($0)
        }
    }

    func discard() {
        guard !sending else { return }
        clearPending()
    }

    private func clearPending() {
        do {
            try outbox.clear()
            pending = nil
            sendProblem = nil
        } catch {
            sendProblem = .pending
        }
    }

    /// Sends an ordinary message to the item’s own conversation. It doesn’t touch the draft or the outbox
    /// of the open one. A retry repeats the same command, so a lost answer never sends twice.
    func tell(_ item: WorkItem, _ text: String) async throws {
        guard let mode else { throw ChatError.unavailable }
        let topic = item.topicId == account.chatId ? nil : item.topicId
        try validateTopic(topic)
        // A quote has to be in the same conversation. Without one, the title says what this is about.
        let quote = messages.first { $0.id == item.messageId && $0.topicId == topic }?.id
        let body = quote == nil ? "About “\(item.title)”: \(text)" : text
        guard body.utf8.count <= ChatCommand.limit else { throw ChatError.tooLong }
        var command = ChatCommand(commandId: UUID().uuidString.lowercased(), body: body, chatId: account.chatId, mode: mode, topicId: topic)
        if let last = tellCommands[item.id], last.body == body, last.topicId == topic { command = last } else { command.quoteId = quote }
        tellCommands[item.id] = command
        try merge(await api.send(command))
        tellCommands[item.id] = nil
    }

    /// Persist the reviewed request before dismissing voice UI. Its retry
    /// cannot pick up the current composer, attachment or a later selection.
    func enqueueVoice(_ body: String, id: UUID, topic: String?, call: String? = nil) throws -> ChatCommand {
        guard let mode, !sending, pending == nil else { throw ChatError.unavailable }
        try validateTopic(topic)
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ChatError.rejected }
        guard text.utf8.count <= ChatCommand.limit else { throw ChatError.tooLong }
        var command = ChatCommand(commandId: id.uuidString.lowercased(), body: text,
                                  chatId: account.chatId, mode: mode, topicId: topic)
        command.voiceRequest = true
        command.callId = call
        try stage(command)
        sendProblem = nil
        return command
    }

    #if os(macOS)
    /// The outbox owns the stable command ID once the owner chooses Share.
    func shareMeeting(_ text: String, topic: String?, title: String) async throws -> Bool {
        guard let mode, !sending, pending == nil else { throw ChatError.pending }
        try validateTopic(topic)
        let data = Data(text.utf8)
        guard !text.isEmpty, data.count <= Upload.meetingLimit else { throw ChatError.tooLong }
        var command = ChatCommand(commandId: UUID().uuidString.lowercased(), body: title, chatId: account.chatId, mode: mode, topicId: topic)
        command.upload = Upload(name: "Meeting transcript.txt", kind: "meeting", original: data)
        try stage(command)
        await send(retry: command)
        return pending == nil
    }
    #endif

    private func validateTopic(_ topic: String?) throws {
        if let topic, workspace?.topics.contains(where: { $0.id == topic && !$0.archived }) != true {
            throw ChatError.changed
        }
    }
}

// MARK: - Work and memory

extension ServerChat {
    @discardableResult
    func perform(_ action: String, target: String? = nil, rev: Int? = nil, restore: Int? = nil, title: String? = nil,
                 status: String? = nil, answer: String? = nil, at: Date? = nil, day: String? = nil, cooldown: String? = nil, link: LinkEdit? = nil, routine: RoutineOptions? = nil,
                 plan: PlanEdit? = nil, limits: ProjectLimits? = nil, expense: CostEdit? = nil, scenario: ScenarioEdit? = nil,
                 brief: RoutineEdit? = nil, area: String? = nil, responsibility: String? = nil, attention: AttentionEdit? = nil) async -> String? {
        guard !changingWork, let mode else { return nil }
        let change = WorkChange(attention: attention, area: area, responsibility: responsibility, brief: brief, scenario: scenario, expense: expense, limits: limits, plan: plan, routine: routine, link: link, restore: restore, cooldown: cooldown, at: day ?? at?.ISO8601Format(), chatId: account.chatId, mode: mode, action: action,
                                target: target, rev: rev, title: title, status: status, answer: answer)
        changingWork = true
        defer { changingWork = false }
        do {
            try merge(await api.changeWork(change))
            return change.commandId
        } catch {
            workProblem = error as? ChatError ?? .unavailable
            await refresh()
            return nil
        }
    }

    func memory(for topic: String?) -> ChatMemory? {
        guard let topic else { return memory }
        return topicMemories[topic]
    }

    /// Loads only while the owner is looking at memory. The
    /// history window ends before the first message and never changes chat.
    func loadMemory(for topic: String?) async throws {
        guard mode == .codex else { throw ChatError.unavailable }
        let page = try await page(before: 1, scope: topic)
        try Task.checkCancellation()
        guard page.chatId == account.chatId, page.memory?.book == account.chatId,
              page.topicMemory?.book == topic, page.messages.isEmpty, mode == .codex else { throw ChatError.response }
        mergeMemory(page)
    }

    private func mergeMemory(_ page: ChatPage) {
        if let update = page.memory, update.version >= (memory?.version ?? 0) { memory = update }
        if let update = page.topicMemory, let id = update.book,
           update.version >= (topicMemories[id]?.version ?? 0) { topicMemories[id] = update }
    }

    func changeMemory(_ change: MemoryChange) async throws {
        guard mode == .codex, change.chatId == account.chatId, !savingMemory else { throw ChatError.unavailable }
        savingMemory = true
        defer { savingMemory = false }
        do {
            try merge(await api.changeMemory(change))
        } catch {
            if error as? ChatError == .memoryChanged {
                if let topic = change.topicId { try? await loadMemory(for: topic) }
                await refresh()
            }
            throw error
        }
    }

    func thumbnail(_ item: SharedFile) async throws -> Data {
        let key = item.id as NSString
        if let data = thumbnails.object(forKey: key) { return data as Data }
        let bytes = try await api.thumbnail(item)
        try Task.checkCancellation()
        thumbnails.setObject(bytes as NSData, forKey: key, cost: bytes.count)
        return bytes
    }

    func hasUnread(_ topic: WorkTopic) -> Bool {
        (topic.lastReply ?? 0) > (seen[topic.id] ?? 0)
    }

    func markVisibleReplyRead() {
        guard let id = selectedTopicID,
              let last = visibleMessages.last(where: { $0.author == .assistant }),
              last.seq > (seen[id] ?? 0) else { return }
        seen[id] = last.seq
        UserDefaults.standard.set(seen, forKey: seenKey)
    }
}

// MARK: - Calls

extension ServerChat {
    func beginCall(_ id: String) {
        beforeCall = Set(prompts.map(\.id))
        openCall = id
        callAsks = true
    }

    /// An open question moves to the conversation. What was said stays with the call until its record is stored.
    func hangUp() { callAsks = false }

    /// What Pip asked since the call started. The call shows it, so the conversation does not repeat it.
    var callQuestions: [Prompt] {
        guard callAsks else { return [] }
        return openPrompts.filter { $0.isQuestion && !beforeCall.contains($0.id) && workspace?.snoozed("decision", $0.id) != true }
    }

    /// What Pip showed in this call, oldest first. A new answer about the same thing takes the place of the old one.
    var callCards: [ShownCard] {
        guard callAsks, let openCall else { return [] }
        let spoken = Set(messages.filter { $0.callId == openCall }.map(\.id))
        var cards: [ShownCard] = []
        for row in messages where row.author == .assistant && row.replyTo.map(spoken.contains) == true {
            guard let widget = row.widget, widget.valid else { continue }
            cards.removeAll { $0.widget.key == widget.key }
            cards.append(ShownCard(id: row.id, widget: widget, said: row.body))
        }
        return cards
    }

    /// An approval from this call. It is decided in its conversation, next to its exact content.
    var callReview: Prompt? { callAsks ? approvalGroups.first { !beforeCall.contains($0.id) } : nil }
}
