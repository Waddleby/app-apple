import Foundation

/// The shared browser. A form answer goes to its page and is kept nowhere on the way, so it never enters the outbox.
extension ChatAPI {
    struct FormResult: Decodable, Equatable {
        let state: String
        var message: String?
    }

    /// A website can take longer to react than our own server.
    private static let website = URLSession(configuration: .withoutTraces(request: 85, resource: 90))

    private func browser<Value: Decodable>(_ request: URLRequest, as type: Value.Type, waits: Bool = false) async throws -> Value {
        let (data, status) = try await data(for: request, over: waits ? Self.website : Self.transport)
        switch status {
        case 200: break
        case 401: throw ChatError.unauthorized
        case 409: throw ChatError.workConflict
        case 400, 413, 422: throw ChatError.invalidWork
        case 404: throw ChatError.response
        default: throw ChatError.unavailable
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
            return try Date(text, strategy: .iso8601)
        }
        guard let value = try? decoder.decode(type, from: data) else { throw ChatError.response }
        return value
    }

    private func path(_ job: String, _ rest: String = "") throws -> String {
        // The ID comes from the server and ends up in an address.
        guard UUID(uuidString: job) != nil else { throw ChatError.response }
        return "v1/chat/browser/runs/" + job + rest
    }

    func browserAvailable() async -> Bool {
        struct Status: Decodable { let enabled: Bool }
        return (try? await browser(URLRequest(url: origin.appending(path: "v1/chat/browser")), as: Status.self).enabled) ?? false
    }
    func browserRun(_ job: String) async throws -> BrowserRun {
        try await browser(URLRequest(url: origin.appending(path: try path(job))), as: BrowserRun.self)
    }
    func browserPicture(_ job: String, _ step: Int) async throws -> Data {
        struct Picture: Decodable { let data: Data }
        return try await browser(URLRequest(url: origin.appending(path: try path(job, "/pictures/\(step)"))), as: Picture.self).data
    }
    func tellBrowser(_ job: String, _ text: String, question: String?) async throws {
        struct Receipt: Decodable { let state: String }
        var body = ["text": text]
        body["question"] = question
        _ = try await browser(jsonPost(path(job, "/message"), body: body), as: Receipt.self)
    }
    func declineForm(_ job: String, form: String) async throws { try await decide(job, ["action": "decline", "form": form]) }
    /// Starts with a new page and a new form. The old one can't be sent anymore.
    func askAgain(_ job: String) async throws { try await decide(job, ["action": "again"]) }
    private func decide(_ job: String, _ body: [String: String]) async throws {
        struct Receipt: Decodable { let state: String }
        _ = try await browser(jsonPost(path(job, "/decide"), body: body), as: Receipt.self)
    }
    func sendForm(_ job: String, form: String, values: [String: String]) async throws -> FormResult {
        struct Answer: Encodable { let form: String; let values: [String: String] }
        // The page gets time to react. A lost answer is never sent again.
        return try await browser(jsonPost(path(job, "/form"), body: Answer(form: form, values: values), timeoutInterval: 85), as: FormResult.self, waits: true)
    }
    func liveBrowser() throws -> URLSessionWebSocketTask {
        let socket = ChatSocket.session.webSocketTask(with: try socketRequest("/v1/chat/browser/socket", timeout: 10))
        socket.maximumMessageSize = 10 << 20
        return socket
    }
}
