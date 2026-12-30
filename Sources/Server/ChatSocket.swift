import Foundation

/// The connection is gone, so the request may go out again over HTTP.
struct SocketUnavailable: Error {}

private struct SocketRequest<Params: Encodable>: Encodable {
    let id: String
    let method: String
    let params: Params
}

private struct SocketReply: Decodable {
    let event: String?
    let phase: String?
    let activity: String?
    let replyTo: String?
    let text: String?
    let id: String?
    let result: ChatPage?
    let error: String?
}

/// One reader routes replies by ID while change notifications coalesce during a refresh.
final class ChatSocket {
    static let session = URLSession(configuration: .withoutTraces(), delegate: RefuseRedirects(), delegateQueue: nil)

    var onPreview: ((ChatPreview?) -> Void)?
    private let socket: URLSessionWebSocketTask
    private let changes = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    var updates: AsyncStream<Void> { changes.stream }
    private var pending: [String: AsyncThrowingStream<ChatPage, Error>.Continuation] = [:]
    private(set) var closed = false
    private var front = false

    init(request: URLRequest) {
        socket = Self.session.webSocketTask(with: request)
        // Fifty 32 KiB replies can expand sixfold with JSON escaping.
        socket.maximumMessageSize = 10 << 20
        socket.resume()
        Task { [weak self, socket] in
            do {
                while self?.closed == false {
                    let deadline = Task {
                        try await Task.sleep(for: .seconds(40))
                        socket.cancel()
                    }
                    defer { deadline.cancel() }
                    let frame = try await socket.receive()
                    guard case .string(let text) = frame else { throw ChatError.response }
                    try self?.route(text)
                }
            } catch {
                self?.close(error as? ChatError ?? SocketUnavailable())
            }
        }
    }

    func present(_ now: Bool) {
        guard !closed, front != now else { return }
        front = now
        // A lost word costs one alert too many or too few. The next connection says it again.
        socket.send(.string(now ? "front" : "away")) { _ in }
    }

    func request<Params: Encodable>(_ method: String, _ params: Params) async throws -> ChatPage {
        let id = UUID().uuidString.lowercased()
        // Escaping each "/" in base64 can nearly double a 64 KiB chunk.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let data = try encoder.encode(SocketRequest(id: id, method: method, params: params))
        let reply = AsyncThrowingStream<ChatPage, Error>.makeStream()
        pending[id] = reply.continuation
        let deadline = Task {
            try await Task.sleep(for: .seconds(15))
            close()
        }
        defer {
            deadline.cancel()
            pending[id] = nil
        }
        do {
            try await socket.send(.string(String(decoding: data, as: UTF8.self)))
        } catch {
            close()
            throw SocketUnavailable()
        }
        var iterator = reply.stream.makeAsyncIterator()
        guard let page = try await iterator.next() else { throw CancellationError() }
        return page
    }

    private func route(_ text: String) throws {
        switch text {
        case "ready", "heartbeat": return
        case "changed": changes.continuation.yield(()); return
        default: break
        }
        guard let reply = try? JSONDecoder.server.decode(SocketReply.self, from: Data(text.utf8)) else { throw PageVersion.problem(of: Data(text.utf8)) }
        if let event = reply.event {
            guard reply.id == nil, reply.result == nil, reply.error == nil else { throw ChatError.response }
            switch event {
            case "chat.preview":
                guard let id = reply.replyTo, !id.isEmpty, let body = reply.text,
                      body.utf8.count <= 32 << 10, !body.contains("\0") else { throw ChatError.response }
                onPreview?(ChatPreview(replyTo: id, text: body, phase: reply.phase, activity: reply.activity))
            case "chat.preview.clear": onPreview?(nil)
            default: throw ChatError.response
            }
            return
        }
        guard let id = reply.id, (reply.error == nil) != (reply.result == nil) else { throw ChatError.response }
        // A cancelled page request can still receive a response.
        guard let receiver = pending.removeValue(forKey: id) else { return }
        if let result = reply.result {
            receiver.yield(result)
            receiver.finish()
        } else {
            let error: ChatError = switch reply.error {
            case "chat_changed": .changed
            case "command_conflict": .conflict
            case "invalid_message", "invalid_window", "chat_precondition_required": .rejected
            case "chat_unavailable": .unavailable
            default: ChatError.operationIssue(reply.error) ?? .response
            }
            receiver.finish(throwing: error)
        }
    }

    func close(_ error: Error = SocketUnavailable()) {
        guard !closed else { return }
        closed = true
        onPreview?(nil)
        socket.cancel(with: .goingAway, reason: nil)
        changes.continuation.finish()
        for receiver in pending.values { receiver.finish(throwing: error) }
        pending.removeAll()
    }
}
