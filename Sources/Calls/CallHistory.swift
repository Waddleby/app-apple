import Foundation
import SwiftData

/// Private transcript. Conversation history contains only a reference and a short recap.
@Model
final class CallSession {
    @Attribute(.unique) var id: UUID
    var started: Date
    var seconds: Int
    var turns: [String]
    var summary: String

    init(id: UUID, started: Date, seconds: Int, turns: [String], summary: String) {
        self.id = id
        self.started = started
        self.seconds = seconds
        self.turns = turns
        self.summary = summary
    }
}

@Model
final class ChatEntry {
    #Unique<ChatEntry>([\.sequence])
    #Index<ChatEntry>([\.sequence])
    var sequence: Int
    var date: Date
    var kind: String
    var text: String
    var callSeconds: Int?
    var callID: UUID?
    var callDetails: Data?

    init(_ sequence: Int, _ date: Date, _ kind: String, _ text: String) {
        self.sequence = sequence
        self.date = date
        self.kind = kind
        self.text = text
    }
}

/// What was said in calls, on this device only. It is independent of the connected workspace.
@Observable final class CallHistory {
    private var store: ModelContext?
    private let folder: URL
    private var recoveryFolder: URL { folder.appending(path: "PendingCalls", directoryHint: .isDirectory) }
    private var pendingCalls: [CallDraft] = []
    /// The pending calls without a copy on this device yet.
    private var unwritten: Set<UUID> = []
    /// The names of copies that couldn't be read, without those the owner dismissed.
    private var unreadable: Set<String> = []
    private static let dismissedFiles = "calls.unreadable.dismissed"
    private var dismissed = false
    private(set) var entries: [ChatEntry] = []
    private(set) var latest = 0

    /// A transcript is only in memory.
    var hasUnsavedCall: Bool { !unwritten.isEmpty }

    var problem: String? {
        if hasUnsavedCall { return "Your call transcript isn’t saved yet. It’s lost if you close the app now." }
        if dismissed { return nil }
        if !pendingCalls.isEmpty { return "Couldn’t add your call transcript to the chat. A copy is kept on this device." }
        if store == nil { return "Couldn’t open your saved calls. Nothing was deleted." }
        return unreadable.isEmpty ? nil : "Couldn’t read the transcript of an earlier call. Its file is kept on this device."
    }

    init(directory: URL? = nil) {
        folder = directory ?? URL.applicationSupportDirectory
            .appending(path: Bundle.main.bundleIdentifier ?? "app.waddleby")
        retry()
    }

    /// Only between calls, because the copy of a running one isn't complete.
    func retry() {
        dismissed = false
        open()
        saveCalls()
    }

    /// A transcript that is only in memory is gone after this.
    func dismissProblem() {
        if pendingCalls.isEmpty && !unreadable.isEmpty {
            let earlier = UserDefaults.standard.stringArray(forKey: Self.dismissedFiles) ?? []
            UserDefaults.standard.set(Array(unreadable.union(earlier)), forKey: Self.dismissedFiles)
        }
        for id in unwritten { try? FileManager.default.removeItem(at: recoveryURL(id)) }
        pendingCalls.removeAll { unwritten.contains($0.id) }
        unwritten = []
        dismissed = true
    }

    private func open() {
        let query = FetchDescriptor<ChatEntry>(sortBy: [SortDescriptor(\.sequence, order: .reverse)])
        guard let context = try? store ?? newStore(), let saved = try? context.fetch(query) else { return }
        store = context
        entries = saved.reversed()
        latest = entries.last?.sequence ?? 0
        recoverCalls()
    }

    private func newStore() throws -> ModelContext {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The file keeps its earlier name, so the calls on people’s devices stay.
        let config = ModelConfiguration(url: folder.appending(path: "Conversation.store"), cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: ChatEntry.self, CallSession.self, configurations: config))
        context.autosaveEnabled = false
        return context
    }

    func updateCallDetails(_ entry: ChatEntry, data: Data) {
        guard let store else { return }
        let previous = entry.callDetails
        entry.callDetails = data
        do { try store.save() } catch { entry.callDetails = previous }
    }

    func session(_ id: UUID) -> CallSession? {
        guard let store else { return nil }
        let query = FetchDescriptor<CallSession>(predicate: #Predicate { $0.id == id })
        return try? store.fetch(query).first
    }

    // Keep a value copy independent of SwiftData. A rollback can invalidate
    // newly inserted models, so a retry always inserts a fresh instance.
    private struct CallDraft: Codable {
        let id: UUID
        let started: Date
        let seconds: Int
        let turns: [String]
        let summary: String
        let details: Data?

        init(_ session: CallSession, _ details: Data?) {
            (id, started, seconds) = (session.id, session.started, session.seconds)
            (turns, summary) = (session.turns, session.summary)
            self.details = details
        }
    }

    private func recoveryURL(_ id: UUID) -> URL {
        recoveryFolder.appending(path: id.uuidString).appendingPathExtension("json")
    }

    private func recoverCalls() {
        unreadable = []
        defer { unreadable.subtract(UserDefaults.standard.stringArray(forKey: Self.dismissedFiles) ?? []) }
        guard FileManager.default.fileExists(atPath: recoveryFolder.path) else { return }
        guard let files = try? FileManager.default.contentsOfDirectory(at: recoveryFolder, includingPropertiesForKeys: nil) else {
            unreadable = [recoveryFolder.lastPathComponent]
            return
        }
        for file in files where file.pathExtension == "json" {
            guard let draft = try? JSONDecoder().decode(CallDraft.self, from: Data(contentsOf: file)),
                  file.lastPathComponent == recoveryURL(draft.id).lastPathComponent else {
                unreadable.insert(file.lastPathComponent)
                continue
            }
            if !pendingCalls.contains(where: { $0.id == draft.id }) { pendingCalls.append(draft) }
        }
        pendingCalls.sort { $0.started < $1.started }
    }

    private func writeCopy(_ draft: CallDraft) throws {
        try FileManager.default.createDirectory(at: recoveryFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(draft).write(to: recoveryURL(draft.id), options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    /// A call that still runs, for the next start if this one doesn't see the end. `recordCall` takes its place.
    func backUp(_ session: CallSession, details: Data?) {
        try? writeCopy(CallDraft(session, details))
    }

    func recordCall(_ session: CallSession, details: Data? = nil) {
        guard !pendingCalls.contains(where: { $0.id == session.id }) else { return }
        pendingCalls.append(CallDraft(session, details))
        unwritten.insert(session.id)
        saveCalls()
    }

    /// Adds the pending calls to the chat, or else keeps a copy of each for the next start.
    func saveCalls() {
        while let draft = pendingCalls.first {
            do {
                try saveCall(draft)
            } catch {
                store?.rollback()
                dismissed = false
                for call in pendingCalls where unwritten.contains(call.id) {
                    if (try? writeCopy(call)) != nil { unwritten.remove(call.id) }
                }
                return
            }
            pendingCalls.removeFirst()
            unwritten.remove(draft.id)
            // A copy that can't be removed goes at the next start.
            try? FileManager.default.removeItem(at: recoveryURL(draft.id))
        }
    }

    private func saveCall(_ draft: CallDraft) throws {
        guard let store else { throw CocoaError(.fileWriteUnknown) }
        let id = draft.id
        let existing = FetchDescriptor<CallSession>(predicate: #Predicate { $0.id == id })
        guard try store.fetch(existing).isEmpty else { return }
        var query = FetchDescriptor<ChatEntry>(sortBy: [SortDescriptor(\.sequence, order: .reverse)])
        query.fetchLimit = 1
        guard (try store.fetch(query).first?.sequence ?? 0) == latest else {
            throw CocoaError(.fileWriteFileExists)
        }
        let entry = ChatEntry(latest + 1, draft.started.addingTimeInterval(Double(draft.seconds)), "call", draft.summary)
        entry.callSeconds = draft.seconds
        entry.callID = id
        entry.callDetails = draft.details
        store.insert(CallSession(id: id, started: draft.started, seconds: draft.seconds,
                                 turns: draft.turns, summary: draft.summary))
        store.insert(entry)
        try store.save()
        entries.append(entry)
        latest = entry.sequence
    }
}

extension CallHistory {
    /// The calls of this conversation that only this device has, each under the message before it. 0 is before all messages.
    func localCalls(in chat: ServerChat, among rows: [ServerMessage]) -> [Int: [(ChatEntry, CallDetails)]] {
        let calls = entries.compactMap { entry -> (ChatEntry, CallDetails)? in
            guard let data = entry.callDetails, let details = try? JSONDecoder().decode(CallDetails.self, from: data),
                  details.synced != true, !rows.contains(where: { $0.call != nil && $0.id == entry.callID?.uuidString.lowercased() }),
                  details.account == chat.account.id, details.topic?.uuidString.lowercased() == chat.selectedTopicID
            else { return nil }
            return (entry, details)
        }
        return Dictionary(grouping: calls) { call in
            rows.last(where: { $0.createdAt <= call.0.date })?.seq ?? 0
        }
    }

    /// Only new calls marked for this exact pairing may leave the device.
    func syncCalls(to chat: ServerChat) async {
        for entry in entries where entry.callID != nil {
            guard let data = entry.callDetails, var details = try? JSONDecoder().decode(CallDetails.self, from: data),
                  details.account == chat.account.id, let pending = details.pendingSync,
                  let record = try? JSONDecoder().decode(CallRecord.self, from: pending),
                  record.chatId == chat.account.chatId, !Task.isCancelled else { continue }
            do {
                try await chat.api.saveCall(record)
                await chat.refresh()
                details.pendingSync = nil
                details.synced = true
                updateCallDetails(entry, data: try JSONEncoder().encode(details))
            } catch { continue }
        }
    }
}

func callDuration(_ seconds: Int) -> String {
    Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
}
