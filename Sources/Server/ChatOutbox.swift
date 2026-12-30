import Foundation
import Synchronization

/// Local to one verified connection. Only explicit sends enter the retry outbox.
struct ChatOutbox {
    let file: URL

    init(_ id: UUID, directory: URL = .applicationSupportDirectory) {
        file = directory.appending(path: "Waddleby/Outbox/\(id.uuidString).json")
    }

    func load() throws -> ChatCommand? {
        do {
            return try JSONDecoder().decode(ChatCommand.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw ChatError.pending
        }
    }

    func save(_ command: ChatCommand) throws {
        do {
            let parent = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            // A request in a call has to be kept on a locked phone too. Once written, it is as locked as the rest.
            try JSONEncoder().encode(command).write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {
            throw ChatError.pending
        }
    }

    // Each conversation has its own protected, unsent attachments.
    // A server-supplied topic name never becomes a filesystem path.
    private func draftURL(_ scope: String) -> URL {
        file.deletingPathExtension().appendingPathExtension(Upload.digest(Data(scope.utf8)) + ".draft")
    }

    func loadDraft(_ scope: String) throws -> [Upload] {
        do {
            let data = try Data(contentsOf: draftURL(scope))
            // Earlier versions saved a single file.
            if let file = try? PropertyListDecoder().decode(Upload.self, from: data) { return [file] }
            return try PropertyListDecoder().decode([Upload].self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    func saveDraft(_ uploads: [Upload], scope: String) throws {
        let url = draftURL(scope)
        guard !uploads.isEmpty else {
            do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {}
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(uploads).write(to: url, options: [.atomic, .completeFileProtection])
    }

    func clear() throws {
        do { try FileManager.default.removeItem(at: file) }
        catch CocoaError.fileNoSuchFile { return }
        catch { throw ChatError.pending }
    }
}

/// Saves each draft on its own, right after a key press but not on the main thread. A write takes the newest text, so
/// fast typing never queues up. Nothing waits for a pause, so a crash can't take what was typed.
nonisolated struct DraftStore {
    private static let waiting = Mutex<[String: String?]>([:])
    private static let queue = DispatchQueue(label: "app.waddleby.drafts", qos: .userInitiated)
    private let prefix: String

    init(_ account: UUID) { prefix = "waddleby.draft.\(account.uuidString)." }

    /// Earlier versions kept all drafts in one value.
    func load(earlier key: String) -> [String: String] {
        Self.flush()
        let defaults = UserDefaults.standard
        if let all = defaults.dictionary(forKey: key) as? [String: String] {
            for (id, text) in all where defaults.object(forKey: prefix + id) == nil { defaults.set(text, forKey: prefix + id) }
            defaults.removeObject(forKey: key)
        }
        return defaults.dictionaryRepresentation().reduce(into: [:]) { drafts, item in
            if item.key.hasPrefix(prefix), let text = item.value as? String { drafts[String(item.key.dropFirst(prefix.count))] = text }
        }
    }

    func save(_ text: String?, for id: String) {
        // A write that hasn't started yet takes this one too.
        let first = Self.waiting.withLock { waiting in
            defer { waiting[prefix + id] = .some(text) }
            return waiting.isEmpty
        }
        if first { Self.queue.async { Self.write() } }
    }

    /// Returns once everything is saved.
    static func flush() { queue.sync { write() } }

    private static func write() {
        let texts = waiting.withLock { waiting in
            defer { waiting = [:] }
            return waiting
        }
        for (key, text) in texts {
            if let text { UserDefaults.standard.set(text, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }
}
