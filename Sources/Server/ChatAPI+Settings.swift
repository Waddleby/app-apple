import Foundation

struct TravelPage: Decodable, Sendable {
    struct Trip: Codable, Sendable {
        let origin, destination, departure, arrival, train: String
        let transfers: Int
        let platform, expected, warning: String?
        let delayMinutes: Int?
        let cancelled: Bool?
    }
    struct Profile: Decodable, Identifiable, Sendable {
        let id, service, name, revision: String
        let poll: Bool
        let savedRoute: Bool?
        let origin, destination: String?
        let watch: Trip?
    }
    struct Ticket: Decodable, Sendable {
        let product, date: String
        let origin, destination, price, train, departure: String?
        let `class`: String?
    }
    struct Place: Decodable, Sendable { let name, point: String }
    struct Fact: Decodable, Sendable { let key, text: String }
    struct Snapshot: Decodable, Sendable {
        let source: String
        let facts: [Fact]?
        let places: [Place]?
        let tickets: [Ticket]?
        let trips: [Trip]?
    }
    let profiles: [Profile]
    let result: Snapshot?
}

extension ChatAPI {
    func travel(_ action: String, profile: TravelPage.Profile? = nil,
                args: [String: String]? = nil, trip: TravelPage.Trip? = nil,
                text: String? = nil) async throws -> TravelPage {
        struct Query: Encodable {
            let action: String
            let account, revision: String?
            let args: [String: String]?
            let trip: TravelPage.Trip?
            let text: String?
        }
        let body = Query(action: action, account: profile?.id, revision: profile?.revision,
                         args: args, trip: trip, text: text)
        let request = try jsonPost("v1/settings/journeys", body: body, cachePolicy: .reloadIgnoringLocalCacheData)
        let (data, status) = try await data(for: request)
        switch status {
        case 200: return try JSONDecoder().decode(TravelPage.self, from: data)
        case 401: throw ChatError.unauthorized
        case 409: throw ChatError.changed
        case 403, 422: throw ChatError.rejected
        default: throw ChatError.unavailable
        }
    }
}

#if os(macOS)
struct MeetSnapshot: Decodable {
    let state: String
    let text: String?
}

enum MeetImportError: LocalizedError {
    case permission, service, account, large
    var errorDescription: String? {
        switch self {
        case .permission: "In Google Meet permissions, set Check and Read Meet Transcript to Always allow. Pip can then use them in chat too."
        case .service: "Enable the Google Meet REST API in the OAuth project."
        case .account: "Check the Google Meet access, or reconnect the account."
        case .large: "This transcript is too big. Import a text copy in parts."
        }
    }
}

extension ChatAPI {
    func meet(account: String, code: String, at: Date, read: Bool) async throws -> MeetSnapshot {
        struct Query: Encodable { let account, meetingCode, at: String; let read: Bool }
        let body = Query(account: account, meetingCode: code, at: ISO8601DateFormatter().string(from: at), read: read)
        let request = try jsonPost("v1/settings/meet", body: body, cachePolicy: .reloadIgnoringLocalCacheData)
        let (data, status) = try await data(for: request)
        switch status {
        case 200:
            let value = try JSONDecoder().decode(MeetSnapshot.self, from: data)
            guard value.text == nil || (read && value.state == "ready") else { throw ChatError.response }
            return value
        case 403: throw MeetImportError.permission
        case 413: throw MeetImportError.large
        case 424: throw MeetImportError.account
        case 503: throw MeetImportError.service
        default: throw ChatError.unavailable
        }
    }
}
#endif
