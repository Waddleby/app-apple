import Foundation

extension ServerChat {
    /// The newest state the app knows. The list goes first, then what an older message asked.
    func prompt(_ id: String?) -> Prompt? {
        prompts.first { $0.id == id } ?? messages.lazy.compactMap { $0.prompts?.items.first { $0.id == id } }.first
    }

    var openPrompts: [Prompt] { prompts.filter { $0.waits() } }

    /// One entry for each approval, or for all pending ones of one owner message.
    var approvalGroups: [Prompt] {
        var seen = Set<String>()
        return openPrompts.filter { $0.isApproval && seen.insert($0.topicId + $0.group).inserted }
    }

    /// The pending approvals that are decided together with this one.
    func group(of prompt: Prompt) -> [Prompt] {
        guard prompt.isApproval, prompt.waits() else { return [prompt] }
        let all = openPrompts.filter { $0.isApproval && $0.known && $0.group == prompt.group && $0.topicId == prompt.topicId }
        return all.isEmpty ? [prompt] : all
    }

    /// The questions and coding agents of a message.
    func asked(by message: ServerMessage) -> [Prompt] { message.prompts?.items ?? [] }

    /// The approvals that belong under a message, or at the end of the conversation if no reply is loaded. A new kind
    /// that names no message stands there too, so it stays readable.
    func approvals(under message: ServerMessage?) -> [Prompt] {
        prompts.filter { prompt in
            guard prompt.isApproval || prompt.messageId == nil, prompt.topicId == (message?.topicId ?? conversationID) else { return false }
            // While a long reply runs, its card asks, if its question is loaded.
            if message == nil, workspace?.work?.contains(where: { $0.kind == "reply" && $0.id == prompt.groupId }) == true,
               visibleMessages.contains(where: { $0.id == prompt.groupId }) { return false }
            return self.message(of: prompt)?.id == message?.id
        }
    }

    /// The owner message whose reply shows the approval. One that joined a running reply is answered there.
    private func origin(of approval: Prompt) -> String? {
        approval.groupId.map { id in messages.first { $0.id == id }?.steeredInto ?? id }
    }

    /// Replies that carry an approval stay in the conversation, however short they are.
    var approvalOrigins: Set<String> { Set(prompts.filter(\.isApproval).compactMap(origin)) }

    /// Where a prompt is shown.
    func message(of prompt: Prompt) -> ServerMessage? {
        if let id = prompt.messageId, let row = messages.first(where: { $0.id == id }) { return row }
        guard let origin = origin(of: prompt) else { return nil }
        return messages.last { $0.author == .assistant && $0.replyTo == origin && ($0.topicId ?? account.chatId) == prompt.topicId }
    }

    /// A brief references a prompt. Only its original message owns the editor.
    func briefAnchor(for prompt: Prompt) -> MessageAnchor? {
        guard prompt.waits(), prompt.topicId == conversationID,
              let row = messages.first(where: { $0.id == prompt.messageId && $0.topicId == selectedTopicID }) else { return nil }
        return MessageAnchor(id: row.id, seq: row.seq)
    }

    /// Only what the last complete list still has open can be decided.
    func canDecide(_ prompt: Prompt, at now: Date = .now) -> Bool {
        mode == .codex && readProblem == nil && prompt.known && prompt.waits(at: now) && !stalePrompts.contains(prompt.id)
            && !deciding.contains(prompt.id) && prompts.contains { $0.id == prompt.id && $0.waits(at: now) }
    }

    /// An approval has to be complete on screen as well.
    func canApprove(_ prompt: Prompt, at now: Date = .now) -> Bool {
        guard prompt.isApproval, let details = prompt.details, details.complete, canDecide(prompt, at: now) else { return false }
        guard let text = promptDrafts[prompt.id]?.text, text != details.edit?.value else { return true }
        return details.edit != nil && !text.isBlank && !text.hidesSomething && text.unicodeScalars.count <= 8192
    }

    /// Only what the last complete list still offers.
    func canAskAgain(_ prompt: Prompt) -> Bool {
        prompt.again && prompt.isApproval && prompt.known && mode == .codex && readProblem == nil && !stalePrompts.contains(prompt.id)
            && prompts.contains { $0.id == prompt.id && $0.again }
    }

    /// The answer that would be sent now. Nil while there is none, or it is too long.
    func answer(to prompt: Prompt) -> PromptDecision? {
        guard prompt.isQuestion, let question = prompt.question else { return nil }
        let draft = promptDrafts[prompt.id] ?? .init()
        guard let ids = question.ordered(draft.selected), !ids.isEmpty || !draft.words.isEmpty,
              !answerTooLong(prompt), !draft.words.contains("\0") else { return nil }
        return PromptDecision(id: prompt.id, action: "answer", selections: ids.isEmpty ? nil : ids, text: draft.words.nonBlank)
    }

    func answerTooLong(_ prompt: Prompt) -> Bool {
        let draft = promptDrafts[prompt.id] ?? .init()
        let labels = (prompt.question?.choices ?? []).filter { draft.selected.contains($0.id) }.map(\.label).joined(separator: ", ")
        return [labels, draft.words].filter { !$0.isEmpty }.joined(separator: "\n").utf8.count > 4096
    }

    /// Approve with the wording on screen. The only way to an approval, so nothing that isn't complete can get one.
    func approval(of prompt: Prompt) -> PromptDecision? {
        guard canApprove(prompt) else { return nil }
        let text = promptDrafts[prompt.id]?.text
        return PromptDecision(id: prompt.id, action: "approve", text: text == prompt.details?.edit?.value ? nil : text)
    }

    /// Explicit addressing takes priority. Only offer a single, unambiguous
    /// question in this conversation, never a permission or connector request.
    var suggestedAnswer: Reply? {
        guard reply == nil, fileDrafts.isEmpty, let last = visibleMessages.last, last.author == .assistant,
              let item = openPrompts.filter({ $0.isQuestion && $0.topicId == conversationID }).only,
              item.messageId == last.id, canDecide(item) else { return nil }
        return Reply(message: last.id, text: item.title, answer: item.id)
    }
}

extension Collection {
    /// The element, if it is the only one.
    var only: Element? { count == 1 ? first : nil }
}
