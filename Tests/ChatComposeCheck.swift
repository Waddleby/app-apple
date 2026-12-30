import Foundation

/// Run by deploy/chat-test.sh on macOS against its fresh, local Compose project.
@main struct ChatComposeCheck {
    static func main() async throws {
        let endpoint = CommandLine.arguments[1]
        precondition(endpoint.hasPrefix("127.0.0.1:"))
        let token = try String(contentsOfFile: "private/chat_token", encoding: .utf8)
        let api = try ChatAPI(address: "http://"+endpoint, token: token)
        let sender = try ChatAPI(address: "http://"+endpoint, token: token)
        defer { sender.disconnect() }
        let first = try await api.page()
        guard let support = first.capabilities else { fatalError("Missing workspace capabilities") }
        precondition(support.prompts["question"] == 1 && support.prompts["approval"] == 1)

        let account = ChatAccount(id: UUID(), origin: api.origin, token: api.token, chatId: first.chatId)
        let chat = try ServerChat(account: account, api: api, outbox: ChatOutbox(account.id), first: first)
        func waitFor(line: UInt = #line, _ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now.advanced(by: .seconds(6))
            while !condition() {
                precondition(ContinuousClock.now < deadline, "Timed out waiting for live update", line: line)
                try await Task.sleep(for: .milliseconds(25))
            }
        }
        let observer = Task { await chat.synchronize() }
        try await waitFor { chat.live }
        if CommandLine.arguments.last == "records" {
            guard let question = first.prompts?.items.first(where: { $0.title == "Which rooms work?" }), question.isQuestion, question.waits(),
                  question.question?.multiple == true, question.question?.choices.map(\.label) == ["Garden", "Studio", "Loft"],
                  let selections = question.question?.ordered(["3", "1"]), selections == ["1", "3"] else {
                fatalError("Missing structured question")
            }
            let command = PromptCommand(decisions: [.init(id: question.id, action: "answer", selections: selections, text: "If available")])
            let outcome = try await sender.decide(command)
            let repeated = try await sender.decide(command)
            precondition(outcome == repeated && outcome.first?.state == "done")
            try await waitFor { chat.prompt(question.id)?.question?.chosen == ["Garden", "Loft"] }
            do {
                _ = try await api.decide(PromptCommand(decisions: [.init(id: question.id, action: "answer", selections: ["2"])]))
                fatalError("Replaced a committed answer")
            } catch { precondition(error as? ChatError == .promptChanged) }
            let refreshed = try await sender.page()
            guard let answered = refreshed.messages.flatMap({ $0.prompts?.items ?? [] }).first(where: { $0.id == question.id }),
                  answered.isQuestion, answered.state == "done", answered.question?.chosen == ["Garden", "Loft"],
                  answered.question?.note == "If available", answered.result == "Garden, Loft\nIf available" else {
                fatalError("Saved answer lost in history")
            }
            guard first.replyChanges != nil, let failed = first.messages.last, failed.canRetry == true,
                  failed.state == .failed else { fatalError("Missing failed turn") }
            let retry = WorkChange(chatId: first.chatId, mode: first.mode, action: "retry_reply", target: failed.id, rev: failed.rev)
            _ = try await sender.changeWork(retry)
            try await waitFor { chat.messages.first(where: { $0.id == failed.id })?.state == .queued }
            let receipt = try await sender.changeWork(retry)
            precondition(receipt.messages.count == 1 && receipt.messages.first?.seq == failed.seq)
            precondition(chat.messages.filter { $0.id == failed.id }.count == 1)
            precondition(api.fallbackRequests == 0 && sender.fallbackRequests == 0)
            observer.cancel()
            print("PASS one answer and one retry from two devices")
            return
        }
        if CommandLine.arguments.last == "memory" {
            guard let memory = first.memory, let note = memory.notes.first else { fatalError("Missing memory") }
            precondition(first.mode == .codex && note.body == "Train")
            let add = MemoryChange(chatId: first.chatId, version: memory.version, action: .add,
                                   id: UUID().uuidString.lowercased(), body: "I prefer window seats.")
            _ = try await sender.changeMemory(add)
            try await waitFor { chat.memory?.notes.count == 2 }
            let edit = MemoryChange(chatId: first.chatId, version: memory.version + 1, action: .edit, id: add.id, body: "I prefer aisle seats.")
            try await chat.changeMemory(edit)
            do {
                _ = try await sender.changeMemory(add)
                fatalError("Accepted stale change")
            } catch { precondition(error as? ChatError == .memoryChanged) }
            _ = try await sender.changeMemory(MemoryChange(chatId: first.chatId, version: memory.version + 2, action: .forget, id: add.id, body: nil))
            try await waitFor { chat.memory?.notes == [note] }
            let topic = WorkChange(chatId: first.chatId, mode: first.mode, action: "create_topic", title: "Rail trip")
            _ = try await sender.changeWork(topic)
            try await waitFor { chat.workspace?.topics.contains { $0.id == topic.commandId } == true }
            _ = try await sender.changeWork(WorkChange(chatId: first.chatId, mode: first.mode, action: "pin", target: topic.commandId, rev: 1))
            do {
                _ = try await api.changeWork(WorkChange(chatId: first.chatId, mode: first.mode, action: "archive", target: topic.commandId, rev: 1))
                fatalError("Stale archive accepted")
            } catch { precondition(error as? ChatError == .workConflict) }
            let task = WorkChange(chatId: first.chatId, mode: first.mode, action: "create_task", target: topic.commandId, title: "Pick dates")
            _ = try await sender.changeWork(task)
            _ = try await sender.changeWork(task)
            try await waitFor { chat.workspace?.tasks.filter { $0.topicId == topic.commandId }.count == 1 }
            // Edits add nothing to the conversation.
            precondition(chat.messages.map(\.id) == first.messages.map(\.id) && api.fallbackRequests == 0 && sender.fallbackRequests == 0)
            observer.cancel()
            await observer.value
            print("PASS memory, a repeated task and stale edits from two devices")
            return
        }
        precondition(first.mode == .codex && api.fallbackRequests == 0)
        var command = ChatCommand(commandId: UUID().uuidString.lowercased(), body: "Grüezi 👋",
                                  chatId: first.chatId, mode: first.mode)
        let original = Data(String(repeating: "A synthetic booking\n", count: 4000).utf8)
        command.upload = Upload(name: "Train.txt", kind: "text", original: original, clipped: true)
        let sent = try await sender.send(command)
        guard let item = sent.messages.first?.file, item.clipped == true else { fatalError("Missing file metadata") }
        sender.chatId = first.chatId
        let actual = try await sender.download(item)
        precondition(actual == original)
        // A falsely small receipt would let an older server drop the attachment.
        precondition(sent.messages.first?.file?.digest == Upload.digest(original))
        print("PASS native multi-part file upload, checksum and download over WebSocket")
        try await waitFor { chat.messages.last?.id == command.commandId }
        precondition(chat.live && chat.messages.count == first.messages.count + 1)
        observer.cancel()
        await observer.value
        precondition(!chat.live)
        let duplicateCommand = command
        async let duplicate = sender.send(duplicateCommand)
        async let newer = sender.page(after: first.messages.last?.seq ?? 0)
        async let older = sender.page(before: sent.messages[0].seq)
        let (repeated, synced, earlier) = try await (duplicate, newer, older)
        precondition(earlier.messages == first.messages)
        for (chatID, expected) in [(first.chatId, ChatError.conflict), (UUID().uuidString.lowercased(), .changed)] {
            do {
                _ = try await sender.send(ChatCommand(commandId: command.commandId, body: "Other",
                                                      chatId: chatID, mode: .codex))
                fatalError("Expected rejection")
            } catch { precondition(error as? ChatError == expected) }
        }
        precondition(sent.messages.count == 1 && sent.messages.first?.state == .queued)
        precondition(sent.messages == repeated.messages && sent.messages == synced.messages)
        let missed = ChatCommand(commandId: UUID().uuidString.lowercased(), body: "While offline",
                                 chatId: first.chatId, mode: first.mode)
        _ = try await sender.send(missed)
        let reconnected = Task { await chat.synchronize() }
        try await waitFor { chat.live && chat.messages.last?.id == missed.commandId }
        reconnected.cancel()
        await reconnected.value
        precondition(chat.messages.count == first.messages.count + 2)
        precondition(api.fallbackRequests == 0 && sender.fallbackRequests == 0)
        print("PASS two native clients, multiplexed history, sends, rejections and reconnect over WebSocket only")
    }
}
