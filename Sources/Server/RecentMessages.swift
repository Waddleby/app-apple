import Foundation
import os

/// The newest messages of Main Chat on this device, so the app opens with them instead of an empty chat. Only plain
/// text is kept: no cards, questions, approvals, files, login codes or calls. Nothing in here can be acted on.
/// The file has what the server last confirmed. Offline, or for a message deleted while the app is connected, it can be
/// behind the server. It is deleted once an answer of the server doesn't confirm it, and after seven days without one.
nonisolated final class RecentMessages: @unchecked Sendable {
    struct Saved: Codable, Equatable {
        struct Row: Codable, Equatable {
            let id: String
            let seq: Int
            let owner: Bool
            let body: String
            let date: Date
        }
        var format = RecentMessages.format
        let origin: String
        let chatId: String
        let date: Date
        let rows: [Row]
    }
    /// Another format is thrown away, never converted.
    static let format = 1
    static let limit = 50, bytes = 256 << 10
    /// A device that was removed from the server while it was offline forgets them by itself.
    static let days = 7.0
    static func isCurrent(_ date: Date, at now: Date) -> Bool { (-3600...days * 86400).contains(now.timeIntervalSince(date)) }
    /// A check can let it fail, like on a locked device.
    var write: @Sendable (Data, URL) throws -> Void = { try $0.write(to: $1, options: [.atomic, .completeFileProtection]) }

    // One queue for all, so nothing is written after a wipe.
    private static let queue = DispatchQueue(label: "app.waddleby.recent", qos: .utility)
    static let folder = URL.applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "app.waddleby")
        .appending(path: "Recent", directoryHint: .isDirectory)

    private let folder, file: URL
    private let origin, chatId: String
    /// The last attempt to save failed. It is worth another one.
    private let failure = OSAllocatedUnfairLock(initialState: false)
    var failed: Bool { failure.withLock { $0 } }

    init(_ account: ChatAccount, folder: URL = RecentMessages.folder) {
        self.folder = folder
        file = folder.appending(path: account.id.uuidString + ".json")
        origin = account.origin.absoluteString
        chatId = account.chatId
    }

    /// Nil if there is nothing to show. What can't be read, is too old or belongs elsewhere is deleted.
    func load(now: Date = .now) -> Saved? {
        Self.queue.sync {
            // Another connection can leave a file behind if an older version ended it.
            for other in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where other.lastPathComponent != file.lastPathComponent { try? FileManager.default.removeItem(at: other) }
            guard let data = try? Data(contentsOf: file) else { return nil } // Also while it is locked with the device.
            if let saved = try? JSONDecoder().decode(Saved.self, from: data), saved.format == Self.format,
               saved.origin == origin, saved.chatId == chatId, !saved.rows.isEmpty,
               Self.isCurrent(saved.date, at: now) { return saved }
            try? FileManager.default.removeItem(at: file)
            return nil
        }
    }

    /// The date is when the server last confirmed them. If saving fails, for example on a locked device, the old file goes
    /// too. It may have a message that the server deleted.
    func save(_ rows: [Saved.Row], date: Date) {
        var size = 0
        let kept = Array(rows.reversed().prefix { size += $0.body.utf8.count; return size <= Self.bytes }.reversed())
        guard !kept.isEmpty else { return remove() }
        let saved = Saved(origin: origin, chatId: chatId, date: date, rows: kept)
        Self.queue.async { [self] in
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                var place = folder, values = URLResourceValues()
                values.isExcludedFromBackup = true
                try place.setResourceValues(values)
                try write(JSONEncoder().encode(saved), file)
                failure.withLock { $0 = false }
            } catch {
                try? FileManager.default.removeItem(at: file)
                failure.withLock { $0 = true }
            }
        }
    }
    func remove() {
        Self.queue.async { [self] in
            try? FileManager.default.removeItem(at: file)
            failure.withLock { $0 = false }
        }
    }

    /// Every connection on this device, also earlier ones.
    static func wipe(_ folder: URL = RecentMessages.folder) { queue.sync { try? FileManager.default.removeItem(at: folder) } }
    func wipe() { Self.wipe(folder) }
    /// Returns once everything is saved.
    static func flush() { queue.sync {} }
}

extension RecentMessages.Saved.Row {
    /// Nil for what doesn't belong on the device or makes no sense as plain text.
    init?(_ message: ServerMessage) {
        // The notice about a login code stays after its code is gone. Only its fixed words tell.
        let notice = message.author == .assistant && message.body.hasPrefix("Login code from ")
        guard message.loginCode == nil, !notice, message.callId == nil, message.call == nil, message.prompts?.items.isEmpty != false,
              !message.body.isEmpty else { return nil }
        self.init(id: message.id, seq: message.seq, owner: message.author == .owner, body: message.body, date: message.createdAt)
    }
    var message: ServerMessage {
        ServerMessage(id: id, seq: seq, author: owner ? .owner : .assistant, body: body, createdAt: date, state: owner ? .historical : nil)
    }
}
