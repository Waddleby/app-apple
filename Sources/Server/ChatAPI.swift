import Foundation

/// Pages come over the socket and, while there is none, over HTTP.
final class ChatAPI {
    let origin: URL
    let token: String
    /// For a proxy in front of the server.
    var access: AccessHeader?
    /// The chat that every page has to be from. A connection that is being paired doesn't know it yet.
    var chatId = ""

    var onPreview: ((ChatPreview?) -> Void)?
    private var socket: ChatSocket?
    private var retryAt: ContinuousClock.Instant?
    private var backoff = 2
    private(set) var fallbackRequests = 0
    var updates: AsyncStream<Void>? { socket?.updates }

    static let transport = URLSession(configuration: .withoutTraces(request: 15, resource: 30))
    /// An approved action can take 45 seconds.
    static let patient = URLSession(configuration: .withoutTraces(request: 60, resource: 60))

    private static func jsonPost(_ url: URL, body: some Encodable, encoder: JSONEncoder = JSONEncoder()) throws -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(body)
        return request
    }

    func jsonPost(_ path: String, body: some Encodable, timeoutInterval: TimeInterval? = nil,
                  cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy,
                  encoder: JSONEncoder = JSONEncoder()) throws -> URLRequest {
        var request = try Self.jsonPost(origin.appending(path: path), body: body, encoder: encoder)
        request.cachePolicy = cachePolicy
        if let timeoutInterval { request.timeoutInterval = timeoutInterval }
        return request
    }

    private func authenticated(_ original: URLRequest) -> URLRequest {
        var request = original
        request.setValue("v1", forHTTPHeaderField: "X-Waddleby-Contract")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let access { request.setValue(access.value, forHTTPHeaderField: access.name) }
        return request
    }

    /// The one way a request gets the device key over HTTP. It goes to the paired server and follows no redirect.
    func data(for request: URLRequest, over session: URLSession = transport) async throws -> (data: Data, status: Int) {
        guard request.url?.absoluteString.hasPrefix(origin.absoluteString + "/") == true else { throw ChatError.address }
        let (data, response) = try await session.data(for: authenticated(request), delegate: RefuseRedirects())
        guard let http = response as? HTTPURLResponse else { throw ChatError.response }
        if Self.blocked(http, data) { throw ChatError.blocked }
        return (data, http.statusCode)
    }

    /// Whether a proxy answered instead of the server: with its own sign-in page, or by sending us to one. Our server
    /// explains a 401 in JSON or sends nothing. Only its answer means that this device was removed.
    private static func blocked(_ http: HTTPURLResponse, _ data: Data) -> Bool {
        switch http.statusCode {
        case 401: !data.isEmpty && (try? JSONDecoder().decode([String: String].self, from: data))?["error"] == nil
        case 300...399: http.value(forHTTPHeaderField: "Location").flatMap { URL(string: $0)?.host() }.map { $0 != http.url?.host() } ?? false
        default: false
        }
    }

    /// The same for a socket, whose session refuses redirects as well.
    func socketRequest(_ path: String, timeout: TimeInterval) throws -> URLRequest {
        guard var parts = URLComponents(url: origin, resolvingAgainstBaseURL: false) else { throw ChatError.address }
        parts.scheme = parts.scheme == "https" ? "wss" : "ws"
        parts.path = path
        guard let url = parts.url else { throw ChatError.address }
        return authenticated(URLRequest(url: url, timeoutInterval: timeout))
    }

    private static func checkedOrigin(_ address: String) throws -> URL {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: address, encodingInvalidCharacters: false),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path == "" || parts.path == "/",
              (1...65535).contains(parts.port ?? 443),
              parts.scheme?.lowercased() == "https" ||
                (parts.scheme?.lowercased() == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(host))
        else { throw ChatError.address }
        parts.scheme = parts.scheme?.lowercased()
        parts.host = host
        if parts.port == (parts.scheme == "https" ? 443 : 80) { parts.port = nil }
        parts.path = ""
        guard let origin = parts.url else { throw ChatError.address }
        return origin
    }

    static func setupDestination(_ code: String) throws -> (url: URL, secret: String) {
        let parts = code.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "WB1", parts[1].utf8.count <= 512,
              parts[2].wholeMatch(of: /[A-Z2-7]{26}/) != nil else { throw ChatError.setupCode }
        let url = try checkedOrigin(String(parts[1]))
        #if os(iOS) && !targetEnvironment(simulator)
        guard !["localhost", "127.0.0.1", "[::1]"].contains(url.host ?? "") else { throw ChatError.loopback }
        #endif
        return (url, String(parts[2]))
    }

    static func pair(code: String, platform: String, name: String = "", access: AccessHeader? = nil) async throws -> ChatAPI {
        let (url, secret) = try setupDestination(code)
        var body = ["code": secret, "platform": platform]
        // The server accepts one line of up to 64 characters.
        let name = String(String.UnicodeScalarView(name.unicodeScalars.filter { $0.properties.generalCategory != .control }.prefix(64)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { body["name"] = name }
        func send() async throws -> (Data, HTTPURLResponse) {
            var request = try Self.jsonPost(url.appending(path: "v1/pair"), body: body)
            request.setValue("v1", forHTTPHeaderField: "X-Waddleby-Contract")
            if let access { request.setValue(access.value, forHTTPHeaderField: access.name) }
            let (data, response) = try await transport.data(for: request, delegate: RefuseRedirects())
            guard let http = response as? HTTPURLResponse else { throw ChatError.response }
            return (data, http)
        }
        var (data, http) = try await send()
        // A server that doesn't know device names, such as v0.1.0-beta.15, refuses the field but keeps the code valid.
        if http.statusCode == 400, body.removeValue(forKey: "name") != nil { (data, http) = try await send() }
        if blocked(http, data) { throw ChatError.blocked }
        if http.statusCode == 401 { throw ChatError.expiredCode }
        struct Device: Decodable { let token: String }
        guard http.statusCode == 200, let device = try? JSONDecoder().decode(Device.self, from: data)
        else { throw ChatError.response }
        return try ChatAPI(address: url.absoluteString, token: device.token, access: access)
    }

    init(address: String, token: String, access: AccessHeader? = nil) throws {
        let origin = try Self.checkedOrigin(address)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.utf8.count == 64, token.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw ChatError.token
        }
        self.origin = origin
        self.token = token
        self.access = access
    }

    /// Says whether this app is in front.
    func present(_ front: Bool) { socket?.present(front) }

    func disconnect() {
        socket?.close()
        socket = nil
        retryAt = nil
        backoff = 2
    }

    private func connection() throws -> ChatSocket {
        if let socket, !socket.closed { return socket }
        var request = try socketRequest("/v1/chat/socket", timeout: 5)
        request.setValue("1", forHTTPHeaderField: "X-Waddleby-Stream")
        let connection = ChatSocket(request: request)
        connection.onPreview = { [weak self, weak connection] preview in
            guard let self, self.socket === connection else { return }
            self.onPreview?(preview)
        }
        socket = connection
        return connection
    }

    private var usesSocket: Bool { retryAt.map { ContinuousClock.now >= $0 } ?? true }

    private func request<Params: Encodable>(_ method: String, _ params: Params,
                                            fallback: () async throws -> ChatPage) async throws -> ChatPage {
        try Task.checkCancellation()
        if usesSocket {
            let connection = try connection()
            do {
                let page = try await connection.request(method, params)
                retryAt = nil
                backoff = 2
                return try validate(page)
            } catch is SocketUnavailable {
                // Only transport loss permits replay. Rejections and malformed responses are final.
                try Task.checkCancellation()
                if socket === connection {
                    socket = nil
                    retryAt = ContinuousClock.now.advanced(by: .seconds(backoff))
                    backoff = min(backoff * 2, 30)
                }
            }
        }
        fallbackRequests += 1
        return try await fallback()
    }

    func read(_ method: String, _ params: some Encodable, at path: String, query: [URLQueryItem] = []) async throws -> ChatPage {
        let page = try await request(method, params) {
            let url = origin.appending(path: path)
            // An empty query would still add its question mark.
            return try await fetch(URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query)))
        }
        guard page.chatId == chatId else { throw ChatError.changed }
        return page
    }

    /// The caller has to check the answer, also which chat it is from.
    func submit(_ method: String, _ params: some Encodable, at path: String, encoder: JSONEncoder = JSONEncoder()) async throws -> ChatPage {
        try await request(method, params) { try await fetch(jsonPost(path, body: params, encoder: encoder)) }
    }

    private struct HistoryWindow: Encodable {
        let limit = 50
        let workspace = 1
        let before: Int?
        let after: Int?
        let scope: String?
        let workspaceTag: String?
    }

    /// The contract of v0.1.0-beta.15. `ChatError.outdated` names that release.
    private static let oldestMinor = 15

    /// A newer minor version only adds to the contract. A server that needs a newer app raises the major version.
    static func problem(contract: String) -> ChatError? {
        let parts = contract.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 3, parts[0] == 1, let minor = parts[1], parts[2] != nil else { return .response }
        return minor < oldestMinor ? .outdated : nil
    }

    /// A tag names the workspace the app has, so the server can leave it out.
    func page(before: Int? = nil, after: Int? = nil, scope: String? = nil, tag: String? = nil) async throws -> ChatPage {
        let params = HistoryWindow(before: before, after: after, scope: scope, workspaceTag: tag)
        let page = try await request("chat.history", params) {
            var query = [URLQueryItem(name: "limit", value: "50"), URLQueryItem(name: "workspace", value: "1")]
            if let before { query.append(URLQueryItem(name: "before", value: String(before))) }
            if let after { query.append(URLQueryItem(name: "after", value: String(after))) }
            if let scope { query.append(URLQueryItem(name: "scope", value: scope)) }
            if let tag { query.append(URLQueryItem(name: "workspaceTag", value: tag)) }
            let url = origin.appending(path: "v1/chat").appending(queryItems: query)
            return try await fetch(URLRequest(url: url))
        }
        guard let capabilities = page.capabilities else { throw ChatError.response }
        if let problem = Self.problem(contract: capabilities.contract) { throw problem }
        guard scope != nil || page.replyChanges != nil else { throw ChatError.response }
        return page
    }

    /// What a new connection starts with. The setup code works only once, so the connection is kept even if the server is
    /// too old. Then there is only the ID of its chat, and the app works after the update.
    func firstPage() async throws -> (chatId: String, page: ChatPage?) {
        do {
            let page = try await page()
            return (page.chatId, page)
        } catch ChatError.outdated {
            struct Chat: Decodable { let chatId: String }
            let request = URLRequest(url: origin.appending(path: "v1/chat").appending(queryItems: [URLQueryItem(name: "limit", value: "1")]))
            let (data, status) = try await data(for: request)
            guard status == 200, let chat = try? JSONDecoder().decode(Chat.self, from: data), Self.isID(chat.chatId) else { throw ChatError.outdated }
            return (chat.chatId, nil)
        }
    }

    private static func isID(_ chat: String) -> Bool {
        !chat.isEmpty && chat.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    func send(_ command: ChatCommand, progress: ((Double) -> Void)? = nil) async throws -> ChatPage {
        struct Send: Encodable {
            let commandId, body: String
            var chatId, mode, topicId, quoteId, correctionFor: String?
            let voiceRequest: Bool?
            let callId: String?
            let file: Upload.Info?
            let moreImages: [FurtherImage.Info]?
        }
        try await upload(command, progress: progress)
        let wire = Send(commandId: command.commandId, body: command.body, chatId: command.chatId,
                        mode: command.mode, topicId: command.topicId, quoteId: command.quoteId, correctionFor: command.correctionFor, voiceRequest: command.voiceRequest, callId: command.callId, file: command.upload?.info,
                        moreImages: command.moreImages?.map(\.info))
        let page = try await request("chat.send", wire) {
            var fields = wire
            fields.chatId = nil
            fields.mode = nil
            var request = try jsonPost("v1/chat", body: fields)
            request.setValue("\"\(command.chatId):\(command.mode)\"", forHTTPHeaderField: "If-Match")
            return try await fetch(request)
        }
        guard page.messages.count == 1, let message = page.messages.first,
              message.id == command.commandId, message.author == .owner,
              message.quote?.id == command.quoteId, message.quote?.correctionFor == command.correctionFor,
              message.topicId == command.topicId, message.body == command.body, command.matches(message) else { throw ChatError.response }
        return page
    }

    private func fetch(_ request: URLRequest) async throws -> ChatPage {
        let (data, status) = try await data(for: request)
        if [409, 410, 422].contains(status),
           let problem = try? JSONDecoder().decode([String: String].self, from: data),
           let issue = ChatError.operationIssue(problem["error"]) { throw issue }
        switch status {
        case 200...299: break
        case 401: throw ChatError.unauthorized
        case 409: throw ChatError.conflict
        case 412: throw ChatError.changed
        case 400, 413, 422: throw ChatError.rejected
        case 300...399, 404: throw ChatError.response
        default: throw ChatError.unavailable
        }
        guard let page = try? JSONDecoder.server.decode(ChatPage.self, from: data) else { throw PageVersion.problem(of: data) }
        return try validate(page)
    }

    private func validate(_ page: ChatPage) throws -> ChatPage {
        // Records page by item ID even when there are no messages.
        let advances = page.records.map { page.messages.isEmpty && $0.items.count == 20 }
            ?? !page.messages.isEmpty
        guard Self.isID(page.chatId),
              page.messages.allSatisfy({ $0.seq > 0 }), !page.more || advances else {
            throw ChatError.response
        }
        if let scoped = page.topicMemory {
            guard let book = scoped.book, book != page.chatId, UUID(uuidString: book) != nil else { throw ChatError.response }
        }
        if let book = page.memory?.book, book != page.chatId { throw ChatError.response }
        for memory in [page.memory, page.topicMemory].compactMap({ $0 }) {
            guard page.mode == .codex, memory.version > 0, memory.notes.count <= 32,
                  Set(memory.notes.map(\.id)).count == memory.notes.count,
                  memory.notes.allSatisfy({ UUID(uuidString: $0.id) != nil && (1...1024).contains($0.body.utf8.count) })
            else { throw ChatError.response }
        }
        return page
    }
}

nonisolated final class RefuseRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

extension URLSessionConfiguration {
    static func withoutTraces(request: TimeInterval? = nil, resource: TimeInterval? = nil) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.httpCookieStorage = nil
        if let request { config.timeoutIntervalForRequest = request }
        if let resource { config.timeoutIntervalForResource = resource }
        return config
    }
}

extension JSONDecoder {
    static var server: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
