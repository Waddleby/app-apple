import CryptoKit
import Foundation

struct ChatCommand: Codable, Equatable {
    /// The server takes this many bytes of text in one message.
    static let limit = 16_384

    var voiceRequest: Bool?
    /// The call a request was spoken in. Its later record has the same ID.
    var callId: String?
    var quoteId, correctionFor: String?
    // This can live only in the local outbox. Wire messages use metadata.
    var upload: Upload?
    // A retry repeats the same IDs, so they are saved with the command.
    var moreImages: [FurtherImage]?
    let commandId: String
    let body: String
    let chatId: String
    // Keep an older outbox readable without silently resubmitting it
    // under a different protocol. Only a current handshake can create a send.
    let mode: String
    var topicId: String?

    init(commandId: String, body: String, chatId: String, mode: ChatPage.Mode, topicId: String? = nil) {
        self.commandId = commandId
        self.body = body
        self.chatId = chatId
        self.mode = mode.rawValue
        self.topicId = topicId
    }

    mutating func attach(_ files: [Upload]) {
        upload = files.first
        moreImages = files.count > 1 ? files.dropFirst().map { FurtherImage(id: UUID().uuidString.lowercased(), upload: $0) } : nil
    }

    /// The message carries exactly these files in this order.
    func matches(_ message: ServerMessage) -> Bool {
        message.file?.digest == upload.map { Upload.digest($0.original) }
            && (message.moreImages ?? []).map { [$0.id, $0.digest] } == (moreImages ?? []).map { [$0.id, Upload.digest($0.upload.original)] }
    }
}

nonisolated struct Upload: Codable, Equatable, Sendable {
    let name, kind: String
    let original: Data
    var preview = Data()
    var recognized: String?
    var clipped = false
    static let maximum = 8 << 20
    /// The server takes this many images in one message.
    static let imageLimit = 6
    static let meetingLimit = 192 << 10
    static let partSize = 64 << 10

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    struct Info: Encodable {
        let name, kind, digest: String
        let size: Int
        let clipped: Bool
        let recognized: String?
    }
    var info: Info {
        Info(name: name, kind: kind, digest: Self.digest(original), size: original.count, clipped: clipped, recognized: recognized)
    }
}

/// An image after the first of a message. Its parts have their own ID on the server.
struct FurtherImage: Codable, Equatable {
    let id: String
    let upload: Upload

    struct Info: Encodable {
        let id, name, kind, digest: String
        let size: Int
        let clipped: Bool
        let recognized: String?
    }
    var info: Info {
        let file = upload.info
        return Info(id: id, name: file.name, kind: file.kind, digest: file.digest, size: file.size, clipped: file.clipped, recognized: file.recognized)
    }
}

struct SharedFile: Identifiable, Decodable, Equatable {
    var thumbnailSize: Int?
    let id, name, kind, digest, topicId: String
    let size, rev: Int
    var clipped: Bool?
    var taskId: String?
}

struct FilePart: Codable {
    var thumbnail: Bool?
    let id, chatId, topicId: String
    let part: Int
    var preview: Bool?
    var data: Data?
}
