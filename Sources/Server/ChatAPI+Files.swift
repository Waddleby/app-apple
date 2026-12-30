import Foundation

extension ChatAPI {
    func thumbnail(_ file: SharedFile) async throws -> Data {
        guard file.kind == "image", let size = file.thumbnailSize, (1...(384 << 10)).contains(size) else { throw ChatError.response }
        return try await bytes(of: file, size: size, thumbnail: true)
    }

    func download(_ file: SharedFile) async throws -> Data {
        guard (1...Upload.maximum).contains(file.size) else { throw ChatError.response }
        let bytes = try await bytes(of: file, size: file.size)
        guard Upload.digest(bytes) == file.digest else { throw ChatError.response }
        return bytes
    }

    private func bytes(of file: SharedFile, size: Int, thumbnail: Bool? = nil) async throws -> Data {
        var bytes = Data()
        while bytes.count < size {
            let query = FilePart(thumbnail: thumbnail, id: file.id, chatId: chatId, topicId: file.topicId, part: bytes.count / Upload.partSize)
            let reply = try await transfer(query, upload: false)
            guard let part = reply.data, part.count == min(Upload.partSize, size - bytes.count) else { throw ChatError.response }
            bytes.append(part)
        }
        return bytes
    }

    func upload(_ command: ChatCommand, progress: ((Double) -> Void)?) async throws {
        let files = (command.upload.map { [(id: command.commandId, file: $0)] } ?? [])
            + (command.moreImages ?? []).map { (id: $0.id, file: $0.upload) }
        guard files.allSatisfy({ (1...Upload.maximum).contains($0.file.original.count) && $0.file.preview.count <= 384 << 10 }) else { throw ChatError.rejected }
        let total = files.reduce(0) { $0 + $1.file.original.count + $1.file.preview.count }
        var sent = 0
        for (id, file) in files {
            for (preview, data) in [(false, file.original), (true, file.preview)] {
                for begin in stride(from: 0, to: data.count, by: Upload.partSize) {
                    try Task.checkCancellation()
                    let bytes = data.subdata(in: begin..<min(begin + Upload.partSize, data.count))
                    let piece = FilePart(id: id, chatId: command.chatId, topicId: command.topicId ?? command.chatId,
                                         part: begin / Upload.partSize, preview: preview, data: bytes)
                    _ = try await transfer(piece, upload: true)
                    sent += bytes.count
                    progress?(Double(sent) / Double(total))
                }
            }
        }
    }

    private func transfer(_ value: FilePart, upload: Bool) async throws -> FilePart {
        let method = upload ? "put" : "get"
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let page = try await submit("file." + method, value, at: "v1/chat/files/" + method, encoder: encoder)
        guard page.chatId == value.chatId, let part = page.part, part.chatId == value.chatId,
              part.id == value.id, part.topicId == value.topicId, part.part == value.part,
              (part.thumbnail ?? false) == (value.thumbnail ?? false),
              (part.preview ?? false) == (value.preview ?? false) else { throw ChatError.response }
        return part
    }
}
