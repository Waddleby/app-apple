import SwiftUI

struct PromptRoute: Hashable { let id: String }

extension Model {
    /// Opens a prompt where the owner is: inside For You and Tasks, or with the conversation. That is a sheet
    /// on iPhone and the pane beside the chat on iPad and Mac.
    func review(_ id: String) {
        if hub != nil { hubPath.append(PromptRoute(id: id)) } else { openBeside(.prompt(id)) }
    }
}

/// One prompt on its own. An approval is read first, because only that has everything the owner approves.
/// Closing it decides nothing.
struct PromptPage: View {
    let chat: ServerChat
    let id: String
    /// Nil when a list pushed the page.
    var place: DetailPlace?
    @State private var opened: [Prompt] = []
    @State private var problem: ChatError?
    @State private var retry = 0
    @State private var choices: [String: String] = [:]

    var body: some View {
        Group {
            if let place {
                ProjectSheet(title: "Review", width: 480, place: place, composes: false) { _ in content } actions: { EmptyView() }
                    #if os(iOS)
                    // Nothing of the conversation shines through what is approved here.
                    .presentationBackground(Color.panel)
                    #endif
            } else {
                ScrollView { content.frame(maxWidth: 620, alignment: .leading).padding(16).frame(maxWidth: .infinity) }
                    .background(Color.panel.ignoresSafeArea())
                    .navigationTitle("Review").inlineTitle()
            }
        }
        .environment(\.cardPlace, .page)
        .task(id: [retry, chat.readProblem == nil ? 1 : 0]) { await open() }
        .onChange(of: chat.prompts) { follow() }
    }

    @ViewBuilder private var content: some View {
        if let prompt = chat.prompt(id) ?? opened.only, !prompt.isApproval {
            PromptCard(chat: chat, prompt: prompt)
        } else if opened.isEmpty {
            if let problem {
                ContentUnavailableView {
                    Label(problem == .promptGone ? "Not Waiting Anymore" : "Couldn’t Load This", systemImage: "info.circle")
                } description: { Text(problem.localizedDescription) } actions: {
                    if problem != .promptGone { Button("Try Again") { retry += 1 }.buttonStyle(PromptButtonStyle(kind: .quiet)) }
                }
            } else {
                ProgressView("Loading…").frame(maxWidth: .infinity).padding(.vertical, 40)
            }
        } else {
            UntilDeadline(prompts: opened) { now in
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(opened) { prompt in
                        if prompt.waits(at: now) {
                            ApprovalForm(chat: chat, prompt: prompt, now: now, choice: opened.count == 1 ? nil : $choices[prompt.id])
                                .onCard()
                        } else {
                            PromptRows(chat: chat, prompts: [prompt])
                        }
                    }
                    if opened.count > 1, opened.contains(where: { $0.waits(at: now) }) { submit(now) }
                }
            }
        }
    }

    /// Several actions, each with its own decision, in one request. Each starts on Later, so nothing further down
    /// is approved without a choice on its own card.
    private func submit(_ now: Date) -> some View {
        let chosen = opened.filter { choices[$0.id] != nil && $0.waits(at: now) }
        let decisions = chosen.compactMap { choices[$0.id] == "approve" ? chat.approval(of: $0) : .init(id: $0.id, action: "decline") }
        let yes = chosen.filter { choices[$0.id] == "approve" }
        let parts = [("Approve", yes.count), ("Decline", chosen.count - yes.count)].filter { $0.1 > 0 }.map { "\($0.0) \($0.1)" }
        let sending = opened.contains { chat.deciding.contains($0.id) }
        return VStack(alignment: .leading, spacing: 10) {
            Button(parts.isEmpty ? "Nothing chosen" : parts.joined(separator: " · ")) {
                Task { if await chat.decide(decisions) { choices = [:] } }
            }
            .buttonStyle(PromptButtonStyle(kind: yes.contains { $0.details?.approve?.destructive == true } ? .danger : .go))
            .disabled(sending || decisions.isEmpty || decisions.count != chosen.count || !chosen.allSatisfy { chat.canDecide($0, at: now) })
            if sending { ProgressView("Sending your decision…").controlSize(.small) } else {
                Text("What stays on Later keeps waiting.").font(.footnote).quietWords()
            }
        }
        .padding(.horizontal, 14)
    }

    private func open() async {
        // While it is pending a prompt never changes under its ID, so one reading is enough.
        guard opened.isEmpty else { return follow() }
        let known = chat.prompt(id)
        if let known, !known.isApproval || !known.waits() {
            opened = [known]
            return
        }
        do {
            var read: [Prompt] = []
            for part in known.map(chat.group) ?? [] where part.id != id {
                if let next = try? await chat.api.prompt(part.id) { read.append(next) }
            }
            let first = try await chat.api.prompt(id)
            try Task.checkCancellation()
            let order = known.map(chat.group)?.map(\.id) ?? []
            opened = ([first] + read).sorted { (order.firstIndex(of: $0.id) ?? 0) < (order.firstIndex(of: $1.id) ?? 0) }
            problem = nil
        } catch {
            guard !Task.isCancelled else { return }
            problem = error as? ChatError ?? .unavailable
            if problem == .promptGone { await chat.refresh() }
        }
    }

    /// Takes over what happened. The content stays as it was read.
    private func follow() {
        for index in opened.indices {
            let old = opened[index]
            guard let now = chat.prompts.first(where: { $0.id == old.id }), now.state != old.state || now.result != old.result else { continue }
            var next = now
            next.details = old.details
            opened[index] = next
            if now.state != "pending" { AccessibilityNotification.Announcement(now.outcome).post() }
        }
    }
}

/// All of an approval: where it goes, what it does and the exact request.
private struct ApprovalForm: View {
    let chat: ServerChat
    let prompt: Prompt
    let now: Date
    /// Part of a group. The decision is chosen here and sent together with the others.
    let choice: Binding<String?>?
    @FocusState private var typing: Bool

    var body: some View {
        let details = prompt.details, sending = chat.deciding.contains(prompt.id)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                WidgetSymbol(name: widgetSymbol(prompt.symbol))
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: prompt.title.plainly).font(.headline).accessibilityAddTraits(.isHeader)
                    if let account = prompt.account { Text(verbatim: account.plainly).font(.subheadline).quietWords() }
                }
                .accessibilityElement(children: .combine)
            }
            if !prompt.warnings.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Prompt.warningField).font(.subheadline.weight(.semibold)).foregroundStyle(WordColor(.orange))
                    ForEach(prompt.warnings, id: \.text) { Text(verbatim: $0.text.plainly).font(.subheadline) }
                }
                .typesettingLanguage(.init(identifier: "zxx"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12).background(Color.orange.opacity(0.14), in: .rect(cornerRadius: 12))
                .accessibilityElement(children: .combine)
            }
            if let details {
                let edit = details.edit, editable = edit.map { $0.value.plainly == $0.value } == true
                let fields = details.fields.filter { prompt.warnings.isEmpty || $0.label != Prompt.warningField } + (editable ? [] : [edit].compactMap(\.self))
                if !fields.isEmpty {
                    WidgetFacts(facts: fields.map { WidgetFact(label: $0.label.plainly, text: $0.value.plainly) }, column: true)
                        // No language, so no hyphenation. An address must not gain a character that isn't in it.
                        .typesettingLanguage(.init(identifier: "zxx"))
                }
                if editable, let edit { field(edit).disabled(sending || !chat.canDecide(prompt, at: now)) }
                Text(verbatim: details.effect.plainly + " \(chat.workspace?.identity?.name ?? "Pip") does this once, exactly as shown.")
                    .font(.subheadline).quietWords()
                if let exact = details.exact {
                    DisclosureGroup("Exact request") {
                        Text(verbatim: (exact.account + "\n" + exact.tool + "\n\n" + exact.arguments).plainly)
                            .font(.caption.monospaced()).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                    }
                    .font(.subheadline)
                }
            }
            if !prompt.known || details?.complete != true {
                Text("Waddleby can’t show everything about this action, so you can’t approve it here.")
                    .font(.subheadline.weight(.medium)).foregroundStyle(WordColor(.orange))
            }
            PromptProblem(chat: chat, prompt: prompt)
            if let choice {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { options(choice, details) }.fixedSize()
                    VStack(alignment: .leading, spacing: 8) { options(choice, details) }
                }
                .accessibilityElement(children: .contain).accessibilityLabel("Your decision")
            } else {
                PromptButtons { button("decline", details?.decline) } yes: { button("approve", details?.approve) }
            }
            if sending && choice == nil { ProgressView("Sending your decision…").controlSize(.small) }
            if let deadline = prompt.expiresAt {
                Text((prompt.workflow ? "A step of a workflow. " : "") + "Waits until " + deadline.deadline).font(.footnote).quietWords()
            }
        }
        .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func field(_ edit: Prompt.Details.Field) -> some View {
        let text = Binding { chat.promptDrafts[prompt.id]?.text ?? edit.value } set: { chat.promptDrafts[prompt.id] = $0 == edit.value ? nil : PromptDraft(text: $0) }
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: edit.label.plainly).font(.subheadline).quietWords().accessibilityHidden(true)
            TextField(edit.label, text: text, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(2...).focused($typing)
                .padding(12).background(.background, in: .rect(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(typing ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), lineWidth: typing ? 2 : 1)
                        .allowsHitTesting(false)
                }
            if chat.canDecide(prompt, at: now), prompt.details?.complete == true, !chat.canApprove(prompt, at: now) {
                Text(text.wrappedValue.isBlank ? "Write something to approve this." : text.wrappedValue.hidesSomething
                    ? "This text has a hidden character, often from copied text. Remove it or type the words again." : "Shorten this to approve it.")
                    .font(.footnote.weight(.medium)).foregroundStyle(WordColor(.orange))
            }
        }
    }

    @ViewBuilder private func options(_ choice: Binding<String?>, _ details: Prompt.Details?) -> some View {
        option("Later", nil, choice).disabled(chat.deciding.contains(prompt.id))
        option(words(details?.decline, "Decline"), "decline", choice).disabled(!chat.canDecide(prompt, at: now))
        option(words(details?.approve, "Approve"), "approve", choice, destructive: details?.approve?.destructive == true).disabled(!chat.canApprove(prompt, at: now))
    }
    private func words(_ button: Prompt.Details.Button?, _ fallback: String) -> String { (button?.label ?? fallback).plainly }

    private func option(_ title: String, _ action: String?, _ choice: Binding<String?>, destructive: Bool = false) -> some View {
        let on = choice.wrappedValue == action
        return Button { choice.wrappedValue = action } label: {
            HStack(spacing: 6) {
                if on { Image(systemName: "checkmark").font(.footnote.weight(.bold)).accessibilityHidden(true) }
                Text(verbatim: title)
            }
        }
        .buttonStyle(PromptButtonStyle(kind: !on ? .quiet : action == nil ? .picked : destructive ? .danger : .go))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func button(_ action: String, _ button: Prompt.Details.Button?) -> some View {
        let approves = action == "approve"
        return Button(words(button, action.capitalized)) {
            guard let decision = approves ? chat.approval(of: prompt) : PromptDecision(id: prompt.id, action: action) else { return }
            Task { await chat.decide([decision]) }
        }
        .buttonStyle(PromptButtonStyle(kind: !approves ? .quiet : button?.destructive == true ? .danger : .go))
        .disabled(approves ? !chat.canApprove(prompt, at: now) : !chat.canDecide(prompt, at: now))
    }
}
