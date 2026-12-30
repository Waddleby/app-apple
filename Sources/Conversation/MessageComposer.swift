import SwiftUI
import UniformTypeIdentifiers

struct MessageComposer: View {
    let server: ServerChat
    @Environment(Model.self) private var model
    @State private var focused = false
    @State private var cursor = ComposerCursor()
    @Environment(\.scenePhase) private var phase
    @State private var dictationError: String?
    @State private var attachment = false
    @State private var importJob: Task<Void, Never>?
    @State private var waiting: [(source: AttachmentSource, alone: Bool)] = []
    @State private var preparing = false
    @State private var attachmentError: String?
    @State private var importTopic: String?
    /// The conversation of the running import, and how many of its images are ready.
    @State private var importScope: String?
    @State private var imported = 0

    var body: some View {
        composer
            .onChange(of: model.key) { cancelImport(); attachmentError = nil }
            .onDisappear { cancelImport(); model.call.dictation.cancel() }
            .onChange(of: phase) {
                if phase == .background { model.call.dictation.cancel() }
            }
            .onChange(of: dictationAllowed) {
                if !dictationAllowed { model.call.dictation.cancel() }
            }
            .fileImporter(isPresented: $attachment, allowedContentTypes: AttachmentImport.types,
                          allowsMultipleSelection: true) { result in
                guard importTopic == server.selectedTopicID else { return }
                switch result {
                case .success(let urls):
                    let pictures = urls.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
                    if let first = attach(urls.map { .file($0) }), !pictures.isEmpty, pictures.count == urls.count {
                        cursor.insert(pictures.map { .image(.file($0)) }, first: first)
                    }
                case .failure(let error):
                    if (error as NSError).code != NSUserCancelledError { attachmentError = error.localizedDescription }
                }
            }
            .alert("Couldn’t attach file", isPresented: $attachmentError.isPresent()) {
                Button("OK") {}
            } message: { Text(attachmentError ?? "") }
            .onChange(of: model.composerRequest) { focused = true }
    }

    private var draft: Binding<String> {
        Bindable(server).draft
    }
    private var canAttach: Bool {
        !preparing && !server.sending && server.reply?.answer == nil
    }
    private var dictationAllowed: Bool {
        model.canCompose && model.sheet == nil && model.call.started == nil
            && !attachment
    }

    private func appendingSpeech(_ text: String) -> String {
        let original = draft.wrappedValue
        guard !text.isEmpty else { return original }
        let separator = original.last?.isWhitespace == false ? " " : ""
        return original + separator + text
    }

    private func dictate() {
        guard dictationAllowed else { return }
        let key = model.key
        dictationError = nil
        focused = false
        model.call.dictate { text, error in
            guard model.key == key, dictationAllowed else { return }
            dictationError = error
            if let text {
                draft.wrappedValue = appendingSpeech(text)
                focused = true
            }
        }
    }

    #if os(macOS)
    private let size: CGFloat = 32, glyph: CGFloat = 14
    #else
    private let size: CGFloat = 44, glyph: CGFloat = 19
    #endif

    private var hasText: Bool { !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if server.sendProblem != nil || server.readProblem != nil || (server.pending != nil && !server.sending) {
                ServerDeliveryIssue(chat: server)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .glassEffect(.regular, in: .rect(cornerRadius: 14))
            }
            if let dictationError {
                HStack(spacing: 4) {
                    Text(dictationError).font(.callout).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    DismissButton(title: "Dismiss dictation error") { self.dictationError = nil }
                }
                .padding(.leading, 12).padding(.trailing, 4)
                .glassEffect(.regular, in: .rect(cornerRadius: 14))
            }
            if let target = server.reply { replying(to: target) } else if let suggestion = server.suggestedAnswer, hasText { suggest(suggestion) }
            HStack(alignment: .bottom, spacing: 8) {
                attachButton
                VStack(alignment: .leading, spacing: 0) {
                    DraftAttachments(chat: server, preparing: preparing, waiting: waiting.count, remove: remove, cancel: cancelImport)
                    HStack(alignment: .bottom, spacing: 0) {
                        if model.call.dictation.active { transcript } else { field }
                        if model.call.started == nil { dictationButton }
                        if (hasText || !server.fileDrafts.isEmpty) && !model.call.dictation.active { sendButton }
                    }
                }
                .padding(.leading, 11)
                .glassEffect(.regular, in: .rect(cornerRadius: size / 2))
            }
        }
    }

    private func replying(to target: ServerChat.Reply) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrowshape.turn.up.left.fill").foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(target.answer != nil ? "Answering" : target.correction != nil ? "Correcting answer" : "Replying to").fontWeight(.medium)
                Text(verbatim: target.text).lineLimit(2).foregroundStyle(.secondary)
            }
            .padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            DismissButton(title: "Cancel reply") { server.reply = nil }
        }
        .font(.callout).padding(.leading, 12).padding(.trailing, 4)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
    }

    private func suggest(_ answer: ServerChat.Reply) -> some View {
        Button {
            server.reply = answer
            focused = true
        } label: {
            Label("Answer “\(answer.text)”", systemImage: "arrowshape.turn.up.left")
                .font(.callout).lineLimit(2).multilineTextAlignment(.leading)
                .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: .smallButton)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
        }.buttonStyle(.plain)
    }

    private var attachButton: some View {
        let dictating = model.call.dictation.active
        return Button {
            if dictating { model.call.dictation.cancel() } else { importTopic = server.selectedTopicID; attachment = true }
        } label: {
            Image(systemName: dictating ? "xmark" : "plus")
                .font(.system(size: glyph, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: size, height: size).contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(!dictating && !canAttach)
        .accessibilityLabel(dictating ? "Cancel dictation" : "Attach file")
        .help(dictating ? "Cancel dictation" : "Attach file")
    }

    private var transcript: some View {
        let voice = model.call.dictation
        return VStack(alignment: .leading, spacing: 3) {
            if voice.partial.isEmpty && draft.wrappedValue.isEmpty {
                Text(voice.listening ? "Listening…" : voice.status)
                    .foregroundStyle(.secondary)
            } else {
                Text(appendingSpeech(voice.partial)).lineLimit(5).truncationMode(.head)
                Text(voice.status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: size, alignment: .leading)
    }

    private var field: some View {
        let label = model.topic == nil ? "Message \(model.name)" : "Message this topic"
        return ComposerField(
            label: label, text: draft, focused: $focused,
            images: server.fileDrafts.filter { $0.kind == "image" }.map(\.preview) + waiting.map { _ in nil },
            cursor: cursor,
            // Another image can arrive while one is still being prepared.
            acceptsImages: !server.sending && server.reply?.answer == nil,
            attach: attach, submit: send
        )
        .background(alignment: .topLeading) {
            if draft.wrappedValue.isEmpty {
                Text(label).foregroundStyle(.tertiary).lineLimit(1).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6).frame(minHeight: size)
    }

    @ViewBuilder private var dictationButton: some View {
        let voice = model.call.dictation
        if voice.pending {
            ProgressView().controlSize(.small).frame(width: size, height: size)
                .accessibilityLabel(voice.status)
        } else {
            let action = voice.active ? "Finish dictation" : "Dictate message"
            Button {
                if voice.active { voice.finish() } else { dictate() }
            } label: {
                Image(systemName: voice.active ? "stop.circle.fill" : "waveform")
                    .font(.system(size: voice.active ? size - 10 : glyph, weight: .medium))
                    .foregroundStyle(voice.active ? Color.red : Color.secondary)
                    .frame(width: size, height: size).contentShape(.circle)
            }
            .buttonStyle(.plain).accessibilityLabel(action).help(action)
            .disabled(!dictationAllowed)
        }
    }

    private var sendButton: some View {
        let enabled = !preparing && server.mode != nil && !server.changingWork && !server.sending && server.pending == nil
        return Button(action: send) {
            Image(systemName: "arrow.up")
                .resizable().scaledToFit().fontWeight(.bold)
                .frame(width: glyph - 2, height: glyph - 2)
                .foregroundStyle(.white)
                .frame(width: size - 10, height: size - 10)
                .background(enabled ? Color.accentColor : Color.secondary, in: .circle)
                .frame(width: size, height: size).contentShape(.circle)
        }
        .buttonStyle(.plain).disabled(!enabled)
        .accessibilityLabel("Send message").help("Send message")
        .keyboardShortcut(.return, modifiers: .command)
    }

    // MARK: - Files

    private func cancelImport() {
        // The conversation can already be another one.
        if importJob != nil { server.dropMarkers(after: imported, topic: importScope) }
        importJob?.cancel()
        importJob = nil
        waiting = []
        preparing = false
    }

    /// Returns the number of the first image among those of the message.
    @discardableResult private func attach(_ sources: [AttachmentSource]) -> Int? {
        guard !sources.isEmpty else { return nil }
        func refuse(_ problem: ServerChat.AttachmentProblem) -> Int? {
            attachmentError = problem.localizedDescription
            return nil
        }
        let taken = server.fileDrafts.count + waiting.count
        let replaces = server.fileDrafts.contains { $0.kind != "image" }
        if replaces {
            guard sources.count == 1, taken <= 1 else { return refuse(.mixed) }
            server.dropMarkers(after: 0, topic: server.selectedTopicID)
        } else if taken + sources.count > Upload.imageLimit { return refuse(.full) }
        waiting += sources.map { ($0, sources.count == 1) }
        preparing = true
        if importJob == nil { importFiles() }
        return replaces ? 1 : taken + 1
    }

    /// Shows every file first and reads the text in the images afterwards.
    private func importFiles() {
        let topic = server.selectedTopicID
        importScope = topic
        imported = server.fileDrafts.count
        importJob = Task {
            var unread: [Upload] = []
            @MainActor func current() -> Bool {
                guard !Task.isCancelled, model.server === server else { return false }
                return server.selectedTopicID == topic
            }
            defer { if !Task.isCancelled { importJob = nil; preparing = false } }
            while current() {
                if !waiting.isEmpty {
                    let next = waiting.removeFirst()
                    do {
                        let file = try await AttachmentImport.prepare(next.source)
                        guard current() else { return }
                        try server.addFileDraft(file, alone: next.alone)
                        imported = server.fileDrafts.count
                        if file.kind == "image" { unread.append(file) } else { server.dropMarkers(after: 0, topic: topic) }
                    } catch {
                        guard current() else { return }
                        importFailed(error, topic: topic)
                    }
                    if waiting.isEmpty { preparing = false; focused = true }
                } else if !unread.isEmpty {
                    let file = unread.removeFirst()
                    let enriched = await AttachmentImport.enriched(file)
                    guard current() else { return }
                    if enriched != file { replace(file, with: enriched) }
                } else { return }
            }
        }
    }

    private func importFailed(_ error: any Error, topic: String?) {
        attachmentError = error.localizedDescription
        if error is ServerChat.AttachmentProblem {
            waiting = []
            server.dropMarkers(after: server.fileDrafts.count, topic: topic)
        } else { server.dropMarker(server.fileDrafts.count + 1) }
    }

    private func replace(_ file: Upload, with enriched: Upload) {
        guard !server.sending, server.pending == nil, let index = server.fileDrafts.firstIndex(of: file) else { return }
        var files = server.fileDrafts
        files[index] = enriched
        do { try server.setFileDrafts(files) } catch { attachmentError = error.localizedDescription }
    }

    private func remove(_ index: Int) {
        guard server.fileDrafts.indices.contains(index) else { return }
        var files = server.fileDrafts
        files.remove(at: index)
        do {
            try server.setFileDrafts(files)
            server.dropMarker(index + 1)
            imported = files.count
        } catch { attachmentError = error.localizedDescription }
    }

    private func send() {
        guard model.server === server else { return }
        let text = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !preparing, !model.call.dictation.active, !text.isEmpty || !server.fileDrafts.isEmpty, model.canCompose, model.sheet == nil else { return }
        guard server.mode != nil, !server.changingWork, !server.sending, server.pending == nil else { return }
        let topicID = server.selectedTopicID
        let address = server.reply
        Task {
            guard model.server === server, server.selectedTopicID == topicID else { return }
            await server.sendFromComposer(address: address)
        }
    }
}
