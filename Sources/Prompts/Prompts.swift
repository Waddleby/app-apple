import SwiftUI

// Everything that waits for the owner, wherever it appears. A question and a coding agent are answered in
// place. An approval is one row that opens everything about it. Nothing is approved from a row.

extension View {
    /// Prompts carry their own surface. In a grouped list, align it with the other sections.
    func decisionRow() -> some View {
        #if os(macOS)
        containerValue(\.isCard, true)
        #else
        listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        #endif
    }
}

extension Date {
    /// Today or tomorrow, as an approval has it. Fits after "until".
    var deadline: String {
        let time = formatted(.dateTime.hour().minute()), calendar = Calendar.current
        return calendar.isDateInToday(self) ? time : calendar.isDateInTomorrow(self) ? "tomorrow, " + time : formatted(.dateTime.weekday(.wide).hour().minute())
    }
}

extension Prompt {
    /// What happened, in the words of the server. Without them nothing here claims that nothing happened.
    var outcome: String {
        if let result = result?.nonBlank { return result }
        return switch state(at: .now) {
        case "pending" where known: "Not waiting anymore"
        case "running": "On its way"
        case "done": "Done"
        case "declined": isElsewhere ? "Dismissed here" : "You declined it"
        case "expired": "This has expired."
        case "changed": "This changed first. Ask again to review the new version."
        case "unknown": "It may have been done. Check before you ask again."
        default: known ? state.replacing("_", with: " ").capitalized : "Update Waddleby to answer this."
        }
    }
}

/// One prompt, as it is now.
struct PromptCard: View {
    let chat: ServerChat
    let prompt: Prompt

    var body: some View {
        let open = prompt.known && prompt.state == "pending" && chat.prompts.contains { $0.id == prompt.id }
        if prompt.isElsewhere {
            CodingPromptCard(chat: chat, prompt: prompt, open: open)
        } else if prompt.isQuestion {
            if open { QuestionCard(chat: chat, prompt: prompt) } else { SettledQuestion(chat: chat, prompt: prompt) }
        } else {
            PromptRows(chat: chat, prompts: [prompt])
        }
    }
}

/// The prompts of one group. Its pending approvals are one row that opens all of them.
struct PromptRows: View {
    let chat: ServerChat
    let prompts: [Prompt]

    var body: some View {
        UntilDeadline(prompts: prompts) { now in
            let open = prompts.filter { $0.isApproval && $0.known && $0.waits(at: now) }
            VStack(alignment: .leading, spacing: 0) {
                if !open.isEmpty { PromptRow(chat: chat, prompts: open, open: true) }
                ForEach(prompts.filter { !open.contains($0) }) { prompt in
                    if prompt.isApproval || !prompt.known { PromptRow(chat: chat, prompts: [prompt], open: false) } else { PromptCard(chat: chat, prompt: prompt) }
                }
            }
        }
    }
}

/// Draws again when a deadline passes, so an expired prompt never keeps its buttons.
struct UntilDeadline<Content: View>: View {
    let prompts: [Prompt]
    @ViewBuilder let content: (Date) -> Content
    var body: some View {
        TimelineView(.explicit([.distantPast] + prompts.compactMap { $0.waits() ? $0.expiresAt : nil }.sorted())) { tick in content(max(tick.date, .now)) }
    }
}

private struct PromptRow: View {
    let chat: ServerChat
    let prompts: [Prompt]
    let open: Bool
    @Environment(Model.self) private var model: Model?
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.cardPlace) private var place

    /// "Gmail and Google Calendar · Studio", when only the app differs.
    private var account: String? {
        var names: [String] = []
        for name in prompts.compactMap(\.account) where !names.contains(name) { names.append(name) }
        let parts = names.map { $0.components(separatedBy: " · ") }
        if names.count > 1, let last = parts.first?.last, parts.allSatisfy({ $0.count > 1 && $0.last == last }) {
            return parts.map { $0.dropLast().joined(separator: " · ") }.formatted(.list(type: .and)) + " · " + last
        }
        return names.formatted(.list(type: .and)).nonBlank
    }

    private var first: Prompt { prompts[0] }
    private var many: Bool { prompts.count > 1 }
    private var state: String { first.state(at: .now) }

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        let row = layout {
            WidgetSymbol(name: many ? "checklist" : widgetSymbol(first.symbol))
            VStack(alignment: .leading, spacing: 2) {
                words.accessibilityElement(children: .combine)
                if !open { WidgetLinks(links: first.links, quiet: true).padding(.top, 2).opensPages() }
                PromptProblem(chat: chat, prompt: first, open: open)
            }
            .typesettingLanguage(.init(identifier: "zxx"))
            .frame(maxWidth: .infinity, alignment: .leading)
            side
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, cardInset).padding(.vertical, 12)
        if open || place == .page { row.cardSurface() } else { row.cardWidth() }
    }

    private var title: String {
        if many { return "\(prompts.count) actions to review" }
        return !open && state == "unknown" ? "Couldn’t confirm “\(first.title.plainly)”" : first.title.plainly
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.headline)
            if let line = many ? prompts.map(\.title).joined(separator: ", ") : first.line {
                Text(verbatim: line.plainly).font(.subheadline).quietWords()
            }
            if let account { Text(verbatim: account.plainly).font(.footnote).quietWords() }
            if open {
                if let warning = prompts.flatMap(\.warnings).first?.text {
                    Text(verbatim: many ? "Has something to check first" : warning.plainly)
                        .font(.footnote.weight(.semibold)).foregroundStyle(WordColor(.orange))
                }
                if let end = prompts.compactMap(\.expiresAt).min() {
                    Text((many ? "The first ends " : "Waits until ") + end.deadline).font(.footnote).quietWords()
                }
            } else if !chat.isLost(first) {
                let outcome = Text(verbatim: first.outcome.plainly).font(.footnote.weight(.semibold))
                if ["unknown", "changed"].contains(state) { outcome.foregroundStyle(WordColor(.orange)) } else { outcome }
            }
        }
    }

    /// What can be done, or how it ended.
    @ViewBuilder private var side: some View {
        if open {
            Button("Review") { model?.review(first.id) }
                .buttonStyle(PromptButtonStyle(kind: .go)).fixedSize()
                .accessibilityLabel(many ? "Review \(prompts.count) actions" : "Review, \(first.title)")
                .disabled(!prompts.contains { chat.canDecide($0) })
        } else if chat.canAskAgain(first) {
            VStack(spacing: 4) {
                Button("Ask again") { Task { if let next = await chat.askAgain(first) { model?.review(next.id) } } }
                    .buttonStyle(PromptButtonStyle(kind: .quiet)).fixedSize()
                    .accessibilityLabel("Ask again, \(first.title)")
                Button { Task { await chat.remove(first) } } label: { Text("Remove").font(.subheadline).rowTapTarget() }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove, \(first.title)")
            }
            .disabled(chat.deciding.contains(first.id))
        } else {
            switch state {
            case "running": ProgressView().controlSize(.small).accessibilityLabel("On its way")
            case "done": Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.green).accessibilityLabel("Confirmed")
            case "unknown", "changed": Image(systemName: "info.circle").font(.title3).foregroundStyle(.orange).accessibilityHidden(true)
            default: EmptyView()
            }
        }
    }
}

/// Why nothing can be decided right now, or why the last tap did nothing. A missing reply can be asked for again.
struct PromptProblem: View {
    let chat: ServerChat
    let prompt: Prompt
    var open = true

    private var text: String? {
        if chat.deciding.contains(prompt.id) { return nil }
        if let problem = chat.promptProblems[prompt.id] { return problem.localizedDescription }
        if let refusal = chat.againRefusals[prompt.id] { return refusal.plainly }
        guard open else { return nil }
        if chat.readProblem != nil { return chat.waiting("Reconnect to respond.") }
        if !prompt.waits() { return "This has expired." }
        if chat.stalePrompts.contains(prompt.id) { return "Can’t check this right now. It comes back by itself." }
        return chat.prompts.contains { $0.id == prompt.id } ? nil : "Not waiting anymore."
    }
    var body: some View {
        if let text {
            Text(text).font(.footnote.weight(.medium)).foregroundStyle(WordColor(.orange)).fixedSize(horizontal: false, vertical: true)
        }
        if chat.isLost(prompt) {
            Button("Check again") { Task { await chat.checkAgain(prompt) } }
                .buttonStyle(PromptButtonStyle(kind: .quiet)).disabled(chat.deciding.contains(prompt.id))
        }
    }
}

/// Full words on a strong color, in chat, on a page and in a call.
struct PromptButtonStyle: ButtonStyle {
    enum Kind { case go, quiet, picked, danger }
    let kind: Kind
    @Environment(\.isEnabled) private var enabled
    @Environment(\.cardPlace) private var place

    static func fill(_ kind: Kind, _ place: CardPlace) -> AnyShapeStyle {
        switch kind {
        case .go: place == .call ? AnyShapeStyle(.white) : AnyShapeStyle(Color(red: 0, green: 0.38, blue: 0.79))
        case .danger: AnyShapeStyle(Color(red: 0.71, green: 0.16, blue: 0.13))
        case .quiet: AnyShapeStyle(Color.primary.opacity(0.1))
        case .picked: AnyShapeStyle(Color.primary.opacity(0.24))
        }
    }
    static func words(_ kind: Kind, _ place: CardPlace) -> Color {
        kind == .quiet || kind == .picked ? .primary : kind == .go && place == .call ? Color(red: 0.04, green: 0.18, blue: 0.62) : .white
    }
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold).multilineTextAlignment(.center)
            #if os(iOS)
            .padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 44)
            #else
            .padding(.horizontal, 14).padding(.vertical, 4).frame(minHeight: 28)
            #endif
            .foregroundStyle(Self.words(kind, place))
            .background(Self.fill(kind, place), in: .rect(cornerRadius: 22))
            .contentShape(.rect(cornerRadius: 22))
            .opacity(enabled ? configuration.isPressed ? 0.75 : 1 : 0.5)
    }
}

/// Two buttons at the ends of a line, or below each other when they don't fit.
struct PromptButtons<No: View, Yes: View>: View {
    @ViewBuilder let no: No
    @ViewBuilder let yes: Yes
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { no.fixedSize(); Spacer(minLength: 0); yes.fixedSize() }
            VStack(alignment: .leading, spacing: 10) { yes; no }
        }
    }
}
