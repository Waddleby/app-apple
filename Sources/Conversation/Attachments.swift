import SwiftUI
import Foundation
import PDFKit
import Vision
import QuickLook
import ImageIO
import UniformTypeIdentifiers

nonisolated enum AttachmentSource: Sendable {
    case file(URL)
    /// Clipboard data has no name.
    case image(Data)
}

enum AttachmentImport {
    static let types: [UTType] = [.image, .pdf, .plainText, .commaSeparatedText, .json] +
        ["docx","md","markdown","log","tsv","ics","eml","xml"].compactMap { UTType(filenameExtension: $0) } + [.data]

    nonisolated enum Failure: String, LocalizedError {
        case size = "Choose a file between 1 byte and 8 MB."
        case name = "Use a shorter file name without slashes or colons."
        case unsupported = "Choose an image, PDF, Word or text file."
        case image = "Couldn’t prepare the image. Try a JPEG or PNG."
        case pdf = "Choose a readable PDF without a password."
        case text = "Save the document as nonempty UTF-8 text and try again."
        var errorDescription: String? { rawValue }
    }

    @concurrent static func prepare(_ source: AttachmentSource) async throws -> Upload {
        switch source {
        case .file(let url): return try await prepare(url)
        case .image(let data):
            let (bytes, ext) = try pasted(data)
            return try image(bytes, name: "Pasted image." + ext)
        }
    }

    /// Keeps a common format. An uncompressed or very large image is encoded again.
    private nonisolated static func pasted(_ data: Data) throws -> (Data, String) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }) else { throw Failure.image }
        let kept: [UTType: String] = [.png: "png", .jpeg: "jpg", .heic: "heic", .heif: "heif", .gif: "gif", .webP: "webp"]
        if let ext = kept[type], data.count <= Upload.maximum { return (data, ext) }
        for (format, ext) in [(UTType.png, "png"), (.jpeg, "jpg")] {
            let result = NSMutableData()
            guard let out = CGImageDestinationCreateWithData(result, format.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImageFromSource(out, source, 0, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            if CGImageDestinationFinalize(out), result.length <= Upload.maximum { return (result as Data, ext) }
        }
        throw Failure.size
    }

    private nonisolated static func image(_ bytes: Data, name: String) throws -> Upload {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { throw Failure.image }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw Failure.image }
        return Upload(name: name, kind: "image", original: bytes, preview: try jpeg(image), clipped: CGImageSourceGetCount(source) > 1)
    }

    @concurrent static func prepare(_ url: URL) async throws -> Upload {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        guard name.unicodeScalars.count <= 180, !name.hasPrefix("."),
              name.trimmingCharacters(in: .whitespacesAndNewlines) == name,
              !name.contains(where: { "/\\:".contains($0) }),
              name.rangeOfCharacter(from: .controlCharacters) == nil else { throw Failure.name }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: Upload.maximum + 1) ?? Data()
        guard (1...Upload.maximum).contains(bytes.count) else { throw Failure.size }
        try Task.checkCancellation()
        switch url.pathExtension.lowercased() {
        case "jpg","jpeg","png","heic","heif","webp","gif","tiff","tif":
            return try image(bytes, name: name)
        case "pdf":
            return try pdf(bytes, name: name)
        case "txt","csv","json","log","md","markdown","tsv","ics","eml","xml":
            guard let text = String(data: bytes, encoding: .utf8), !text.contains("\0"),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.text }
            return Upload(name: name, kind: "text", original: bytes, clipped: bytes.count > 32 << 10)
        case "docx":
            guard bytes.starts(with: [0x50,0x4b,3,4]) else { throw Failure.unsupported }
            return Upload(name: name, kind: "docx", original: bytes)
        default:
            // Preserve the bytes of unfamiliar text formats. Quick Look and
            // exported copies should treat them as plain text.
            guard name.unicodeScalars.count <= 176,
                  let text = String(data: bytes, encoding: .utf8),
                  text.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0) }),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.unsupported }
            return Upload(name: name + ".txt", kind: "text", original: bytes, clipped: bytes.count > 32 << 10)
        }
    }

    private nonisolated static func pdf(_ bytes: Data, name: String) throws -> Upload {
        guard let document = PDFDocument(data: bytes), !document.isLocked,
              document.allowsCopying, document.pageCount > 0 else { throw Failure.pdf }
        var all = ""
        let pages = min(64, document.pageCount)
        var incomplete = pages < document.pageCount
        for index in 0..<pages {
            try Task.checkCancellation()
            // Keep page boundaries even for empty pages.
            let body = autoreleasepool { document.page(at: index).map(text(of:)) ?? "" }
            if index > 0 { all += "\u{c}" }
            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { incomplete = true }
            all += body
            if all.utf8.count > 32 << 10 { break }
        }
        if all.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let page = document.page(at: 0)?.pageRef else { throw Failure.pdf }
            return Upload(name: name, kind: "pdf", original: bytes, preview: try jpeg(render(page)), clipped: true)
        }
        let extract = prefix(all, bytes: 32 << 10)
        return Upload(name: name, kind: "pdf", original: bytes, preview: extract,
                      clipped: incomplete || extract.count < all.utf8.count)
    }

    /// Only a page without a usable text layer is drawn, and its bitmap goes right after.
    private nonisolated static func text(of page: PDFPage) -> String {
        let layer = (page.string ?? "").replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "\u{c}", with: "\n")
        if layer.trimmingCharacters(in: .whitespacesAndNewlines).count >= 24 { return layer }
        guard let ref = page.pageRef, let bitmap = try? render(ref) else { return layer }
        let scanned = recognize(bitmap)
        return scanned.count > layer.count ? scanned : layer
    }

    /// Works from the same small, orientation-correct preview even after
    /// the picker has released its security-scoped URL.
    @concurrent static func enriched(_ upload: Upload) async -> Upload {
        guard upload.kind == "image", !Task.isCancelled, let bitmap = bitmap(upload.preview) else { return upload }
        let text = recognize(bitmap)
        let bytes = prefix(text, bytes: 8192)
        var result = upload
        if !bytes.isEmpty { result.recognized = String(decoding: bytes, as: UTF8.self) }
        result.clipped = upload.clipped || bytes.count < text.utf8.count
        return result
    }

    nonisolated static func bitmap(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ] as CFDictionary)
    }

    private nonisolated static func prefix(_ text: String, bytes: Int) -> Data {
        var data = Data(text.utf8.prefix(bytes))
        while String(data: data, encoding: .utf8) == nil { data.removeLast() }
        return data
    }

    private nonisolated static func recognize(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        // A booking code or invoice number must not be autocorrected.
        request.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) }
        catch { return "" }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n").replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "\u{c}", with: "\n")
    }

    private nonisolated static func render(_ page: CGPDFPage) throws -> CGImage {
        guard let context = CGContext(data: nil, width: 1250, height: 1600, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure.pdf }
        let box = CGRect(x: 0, y: 0, width: 1250, height: 1600)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(box)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: box, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        guard let image = context.makeImage() else { throw Failure.image }
        return image
    }

    private nonisolated static func jpeg(_ image: CGImage) throws -> Data {
        for quality in [0.82, 0.62, 0.42, 0.24, 0.12] {
            let result = NSMutableData()
            guard let out = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(out), result.length <= 384 << 10 { return result as Data }
        }
        throw Failure.image
    }
}

extension Upload {
    var sharingNote: String {
        if kind == "image", recognized != nil { return clipped ? "Image preview and partial text" : "Image preview and recognized text" }
        if kind == "image" { return clipped ? "Pip sees the first frame" : "Pip sees an image preview" }
        if kind == "pdf" && preview.starts(with: [0xff,0xd8]) { return "Scanned PDF · Pip sees page 1" }
        if kind == "pdf" && clipped { return "Partial PDF text · Check the original" }
        if kind == "docx" { return "Pip reads document text up to 32 KB" }
        return clipped ? "Pip reads up to 32 KB of extracted text" : "Pip reads the extracted text"
    }
}

struct ExportedFile: FileDocument {
    static var readableContentTypes: [UTType] { [.data, .pdf, .plainText] }
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct SharedFiles: View {
    let chat: ServerChat
    var topicID: String?
    var taskID: String?
    var body: some View {
        let items = (chat.workspace?.files ?? []).filter {
            (taskID == nil || taskID == $0.taskId) && (topicID == nil || topicID == $0.topicId)
        }
        if !items.isEmpty {
            Section(taskID == nil ? "Recent files" : "Attached file") {
                ForEach(items.prefix(10)) { file in AttachmentButton(chat: chat, file: file) }
                if items.count > 10 {
                    DisclosureGroup("Older files") {
                        ForEach(items.dropFirst(10)) { file in AttachmentButton(chat: chat, file: file) }
                    }
                }
            }
        }
    }
}

struct PhotoThumbnail: View {
    let bitmap: CGImage
    let maxHeight: CGFloat

    var body: some View {
        let ratio = CGFloat(bitmap.width) / CGFloat(bitmap.height)
        Image(decorative: bitmap, scale: 1)
            .resizable().aspectRatio(contentMode: .fit)
            .frame(maxWidth: min(300, maxHeight * ratio), maxHeight: maxHeight)
            .clipShape(.rect(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).stroke(.primary.opacity(0.1), lineWidth: 0.5) }
    }
}

struct MessageImages: View {
    let chat: ServerChat
    let files: [SharedFile]

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ForEach(Array(stride(from: 0, to: files.count, by: 3)), id: \.self) { start in
                HStack(spacing: 6) {
                    ForEach(files[start..<min(start + 3, files.count)]) { file in
                        AttachmentButton(chat: chat, file: file, inChat: true, tile: true)
                    }
                }
            }
        }
    }
}

struct AttachmentButton: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 20
    @State private var thumbnail: CGImage?
    let chat: ServerChat
    let file: SharedFile
    var inChat = false
    var inOverview = false
    var tile = false
    @State private var preview: URL?
    @State private var downloadTask: Task<Void, Never>?
    @State private var export: ExportedFile?
    @State private var problem: String?

    private var current: SharedFile { chat.workspace?.files?.first { $0.id == file.id } ?? file }

    @ViewBuilder private var actions: some View {
        Button("Quick Look", systemImage: "eye") { download(forPreview: true) }
        Button("Save original…", systemImage: "square.and.arrow.down") { download(forPreview: false) }
        if let taskID = current.taskId {
            Button("Remove from task", systemImage: "link.badge.minus") { link(nil) }
                .disabled(chat.workspace?.tasks.contains(where: { $0.id == taskID && ["running","queued","waiting"].contains($0.state) }) == true)
        } else if current.kind != "meeting" {
            let available = (chat.workspace?.tasks ?? []).filter { task in
                task.topicId == current.topicId && ["open","failed"].contains(task.state) &&
                chat.workspace?.files?.contains(where: { $0.taskId == task.id }) != true
            }
            if !available.isEmpty {
                Menu("Attach to task", systemImage: "link") {
                    ForEach(available) { task in Button(task.title) { link(task.id) } }
                }
            }
        }
    }

    @ViewBuilder private var fileDetails: some View {
        if thumbnail == nil || current.clipped == true {
            Text(ByteCountFormatter.string(fromByteCount: Int64(current.size), countStyle: .file) +
                 (current.clipped == true ? " · Partial preview" : ""))
                .font(.caption).foregroundStyle(.secondary)
        }
        if let id = current.taskId, let title = chat.workspace?.tasks.first(where: { $0.id == id })?.title {
            Label(title, systemImage: "checklist")
                .font(.caption).foregroundStyle(.secondary).lineLimit(textSize.isAccessibilitySize ? nil : 2)
        } else if !inChat && !inOverview {
            Text(verbatim: chat.topicTitle(current.topicId)).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var square: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
            } else {
                Label(current.name, systemImage: current.icon).labelStyle(.iconOnly).font(.title3).foregroundStyle(.secondary)
            }
        }
        .frame(width: 108, height: 100)
        .background(.quaternary.opacity(0.6))
        .clipShape(.rect(cornerRadius: 13))
        .overlay { RoundedRectangle(cornerRadius: 13).stroke(.primary.opacity(0.1), lineWidth: 0.5) }
        .overlay { if downloadTask != nil { ProgressView().padding(8).background(.regularMaterial, in: .circle) } }
        .contentShape(.rect(cornerRadius: 13))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Open photo, " + current.name)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button { download(forPreview: true) } label: {
                if tile {
                    square
                } else if let thumbnail, inChat || inOverview {
                    VStack(alignment: .leading, spacing: 3) {
                        PhotoThumbnail(bitmap: thumbnail, maxHeight: 245)
                            .overlay { if downloadTask != nil { ProgressView().padding(8).background(.regularMaterial, in: .circle) } }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Open photo, " + current.name)
                        fileDetails
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                } else {
                    HStack(spacing: 10) {
                        Group {
                            if downloadTask != nil {
                                ProgressView().controlSize(.small).accessibilityHidden(true)
                            } else {
                                Image(systemName: current.icon)
                                    .foregroundStyle(inChat ? Color.accentColor : Color.secondary)
                                    .font(inChat ? .title3 : .body)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(width: symbolWidth)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: current.name).fontWeight(.medium)
                                .truncationMode(.middle).lineLimit(textSize.isAccessibilitySize ? nil : 2)
                            fileDetails
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
            }.buttonStyle(.plain)
            .multilineTextAlignment(.leading)
            .accessibilityValue("Downloading", isEnabled: downloadTask != nil)
            .help("Quick Look \(current.name)")
            if !tile {
                Menu { actions } label: {
                    Image(systemName: "ellipsis.circle")
                        #if os(iOS)
                        .frame(minWidth: 44, minHeight: 44)
                        #else
                        .frame(minWidth: 28, minHeight: 32)
                        #endif
                        .contentShape(.rect)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("File actions for \(current.name)")
            }
        }
        .task(id: file.id) {
            thumbnail = nil
            guard inChat || inOverview, file.kind == "image", file.thumbnailSize != nil,
                  let data = try? await chat.thumbnail(file), !Task.isCancelled else { return }
            thumbnail = AttachmentImport.bitmap(data)
        }
        .padding(.horizontal, inChat && !tile && thumbnail == nil ? 12 : 0).padding(.vertical, inChat && !tile ? 6 : 0)
        .background(.quaternary.opacity(inChat && !tile && thumbnail == nil ? 0.6 : 0), in: .rect(cornerRadius: 16))
        .contextMenu { actions }
        .onChange(of: chat.imageToOpen) { _, id in
            guard inChat, id == file.id else { return }
            chat.imageToOpen = nil
            download(forPreview: true)
        }
        .quickLookPreview($preview)
        .onChange(of: preview) { oldValue, _ in
            if let oldValue { try? FileManager.default.removeItem(at: oldValue) }
        }
        .onDisappear {
            downloadTask?.cancel()
            if let preview { try? FileManager.default.removeItem(at: preview) }
            preview = nil
        }
        .disabled(downloadTask != nil || chat.changingWork)
        .fileExporter(isPresented: $export.isPresent(),
                      document: export, contentType: .data, defaultFilename: current.name) { result in
            if case .failure = result { problem = "Couldn’t save the file. Try a different location." }
        }
        .alert("Attachment unavailable", isPresented: $problem.isPresent()) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
    }

    private func download(forPreview: Bool) {
        let file = current
        guard downloadTask == nil else { return }
        downloadTask = Task {
            defer { downloadTask = nil }
            do {
                let data = try await chat.api.download(file)
                try Task.checkCancellation()
                guard forPreview else { export = ExportedFile(data); return }
                let ext = file.kind == "text" ? "txt" : (file.name as NSString).pathExtension.lowercased()
                let types = ["jpg","jpeg","png","heic","heif","tif","tiff","gif","webp","pdf","docx","md","markdown","txt","log","json","csv","tsv"]
                guard types.contains(ext) else { throw AttachmentImport.Failure.unsupported }
                let location = URL.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension(ext)
                try data.write(to: location, options: [.atomic, .completeFileProtection])
                preview = location
            } catch {
                if !Task.isCancelled { problem = "Check your connection and try the download again." }
            }
        }
    }

    private func link(_ id: String?) {
        let snapshot = current
        Task {
            if await chat.perform("link_file", target: snapshot.id, rev: snapshot.rev, status: id) == nil {
                if let error = chat.workProblem ?? chat.readProblem {
                    problem = error.localizedDescription
                } else {
                    problem = id == nil ? "Couldn’t unlink the file. Try again." : "Choose an open task in the same topic."
                }
            }
        }
    }
}

private extension SharedFile {
    var icon: String { kind == "image" ? "photo" : kind == "pdf" ? "doc.richtext" : "doc.text" }
}
