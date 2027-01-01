import Foundation
import Security

struct ChatAccount: Codable {
    let id: UUID
    let origin: URL
    let token: String
    let chatId: String
    /// Missing in connections from before it existed.
    var access: AccessHeader?

    private static func connectionKey(origin: URL, chatID: String) -> String {
        "waddleby.connection.\(origin.absoluteString)|\(chatID)"
    }

    /// Reuse the local outbox only after the server authenticates and identifies the same chat.
    static func connectionID(origin: URL, chatID: String, defaults: UserDefaults = .standard) -> UUID {
        let key = connectionKey(origin: origin, chatID: chatID)
        return defaults.string(forKey: key).flatMap(UUID.init(uuidString:)) ?? UUID()
    }

    func rememberConnection(defaults: UserDefaults = .standard) {
        defaults.set(id.uuidString, forKey: Self.connectionKey(origin: origin, chatID: chatId))
    }

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "app.waddleby") + ".main-chat",
            kSecAttrAccount as String: "owner",
        ]
    }

    static func load() throws -> Self? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = result as? Data,
              let account = try? JSONDecoder().decode(Self.self, from: bytes) else { throw ChatError.keychain }
        return account
    }

    func save() throws {
        var item = Self.query
        item[kSecValueData as String] = try JSONEncoder().encode(self)
        #if os(iOS)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #endif
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw ChatError.keychain }
    }

    /// Replaces what is saved for the same connection.
    func update() throws {
        let change = [kSecValueData as String: try JSONEncoder().encode(self)]
        guard SecItemUpdate(Self.query as CFDictionary, change as CFDictionary) == errSecSuccess else { throw ChatError.keychain }
    }

    static func forget() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ChatError.keychain }
    }
}
