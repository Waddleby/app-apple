import Foundation

struct VoiceCatalog: Decodable {
    struct Choice: Decodable, Identifiable {
        let id, name, group: String
    }
    struct Field: Decodable {
        let key, label: String
        let choices: [String]
    }
    let enabled: Bool
    let revision: Int?
    let options: [String:String]?
    let voices: [Choice]?
    let samples: [String]?
    let fields: [Field]?
    let created: String?
    let pending: Bool?
    var selected: String { options?["voice"] ?? "marin" }
}

extension ChatAPI {
    func voiceCatalog() async throws -> VoiceCatalog {
        let data = try await answer(to: URLRequest(url: origin.appending(path: "v1/chat/voice")))
        return try JSONDecoder().decode(VoiceCatalog.self, from: data)
    }

    func updateVoice(_ action: String, revision: Int, options: [String: String], gender: String, traits: [String: String]) async throws -> VoiceCatalog {
        struct Change: Encodable {
            let action: String
            let revision: Int
            let options: [String: String]
            let gender: String
            let traits: [String: String]
        }
        let body = Change(action: action, revision: revision, options: options, gender: gender, traits: traits)
        let request = try jsonPost("v1/chat/voice/settings", body: body, timeoutInterval: 100)
        let data = try await answer(to: request)
        return try JSONDecoder().decode(VoiceCatalog.self, from: data)
    }

    func previewVoice(options: [String: String], traits: [String: String], live: Bool) async throws -> Data {
        struct Preview: Encodable {
            let options, traits: [String: String]
            let live: Bool
        }
        let body = Preview(options: options, traits: traits, live: live)
        let request = try jsonPost("v1/chat/voice/preview", body: body, timeoutInterval: 20)
        let data = try await answer(to: request)
        struct Clip: Decodable { let audio: Data }
        return try JSONDecoder().decode(Clip.self, from: data).audio
    }

    struct LiveAnswer: Decodable {
        let sdp: String
        let greeting: String?
        /// The server passes requests on and returns results. The app must not.
        let managed: Bool?
    }

    func liveAnswer(sdp: String, topic: String?, voice: String, pace: String, call: String) async throws -> LiveAnswer {
        var fields = ["sdp": sdp, "chatId": chatId, "voice": voice, "pace": pace]
        fields["topicId"] = topic
        fields["callId"] = call
        let request = try jsonPost("v1/chat/voice", body: fields, timeoutInterval: 20)
        let data = try await answer(to: request)
        let answer = try JSONDecoder().decode(LiveAnswer.self, from: data)
        guard answer.sdp.hasPrefix("v=0") else { throw ChatError.response }
        return answer
    }

    func saveCall(_ record: CallRecord) async throws {
        let request = try jsonPost("v1/chat/calls", body: record, timeoutInterval: 20)
        let data = try await answer(to: request)
        guard try JSONDecoder().decode([String: String].self, from: data)["id"] == record.id else { throw ChatError.response }
    }

    func callRecord(_ id: String) async throws -> CallRecord {
        guard UUID(uuidString: id) != nil else { throw ChatError.response }
        let data = try await answer(to: URLRequest(url: origin.appending(path: "v1/chat/calls").appending(path: id)))
        let record = try JSONDecoder().decode(CallRecord.self, from: data)
        guard record.id == id else { throw ChatError.response }
        return record
    }

    private func answer(to request: URLRequest) async throws -> Data {
        let (data, status) = try await data(for: request)
        guard status == 200 else { throw ChatError.unavailable }
        return data
    }
}
