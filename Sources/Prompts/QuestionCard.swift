import SwiftUI

struct QuestionCard: View {
    let chat: ServerChat
    let prompt: Prompt
    @Environment(\.cardPlace) private var place
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var day = Date.now
    @State private var insertion: TextSelection?
    @FocusState private var typing: Bool

    private var draft: PromptDraft { chat.promptDrafts[prompt.id] ?? .init() }
    private var choices: [Prompt.Question.Option] { prompt.question?.choices ?? [] }
    private var multiple: Bool { prompt.question?.multiple == true }
    private var text: Binding<String> { Binding { draft.text ?? "" } set: { value in edit { $0.text = value.isEmpty ? nil : value } } }

    private func edit(_ change: (inout PromptDraft) -> Void) {
        var next = draft
        change(&next)
        chat.promptDrafts[prompt.id] = next == PromptDraft() ? nil : next
    }

    var body: some View {
        let sending = chat.deciding.contains(prompt.id)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: prompt.title).font(.headline).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                if multiple { Text("Choose one or more").font(.subheadline).quietWords() }
            }
            if !choices.isEmpty {
                VStack(spacing: 7) {
                    // In a call the choices make room for the captions while someone writes.
                    ForEach(choices.filter { !(place == .call && typing) || draft.selected.contains($0.id) }) { option($0) }
                }
            }
            if prompt.question?.input == "date" {
                ViewThatFits(in: .horizontal) {
                    HStack { date }
                    VStack(alignment: .leading, spacing: 8) { date }
                }
            }
            field
            if chat.answerTooLong(prompt) { Text("Shorten your answer to send it.").font(.footnote.weight(.medium)).foregroundStyle(WordColor(.red)) }
            PromptProblem(chat: chat, prompt: prompt)
            PromptButtons {
                Button("Decline") { Task { await chat.decide([.init(id: prompt.id, action: "decline")]) } }
                    .buttonStyle(PromptButtonStyle(kind: .quiet)).disabled(!chat.canDecide(prompt))
            } yes: {
                HStack(spacing: 10) {
                    if sending { ProgressView().controlSize(.small).accessibilityLabel("Sending your answer") }
                    Button("Send answer", action: send).buttonStyle(PromptButtonStyle(kind: .go)).disabled(!chat.canDecide(prompt) || chat.answer(to: prompt) == nil)
                }
            }
        }
        .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        .disabled(sending)
        .padding(cardInset)
        .cardSurface()
    }

    private func option(_ option: Prompt.Question.Option) -> some View {
        let on = draft.selected.contains(option.id), shape = multiple ? "square" : "circle"
        return Button {
            edit { $0.selected = on ? $0.selected.subtracting([option.id]) : multiple ? $0.selected.union([option.id]) : [option.id] }
        } label: {
            HStack(spacing: 10) {
                Text(verbatim: option.label).fontWeight(.semibold).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: on ? "checkmark" : shape).font(on ? .body.weight(.semibold) : .title3).imageScale(on ? .medium : .large)
                    .foregroundStyle(on ? PromptButtonStyle.words(.go, place) : .secondary).frame(minWidth: 24).accessibilityHidden(true)
            }
            #if os(iOS)
            .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 48)
            #else
            .padding(.horizontal, 12).padding(.vertical, 5).frame(minHeight: 34)
            #endif
            .foregroundStyle(on ? PromptButtonStyle.words(.go, place) : .primary)
            .background(on ? PromptButtonStyle.fill(.go, place) : quiet, in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var quiet: AnyShapeStyle { AnyShapeStyle(Color.primary.opacity(contrast == .increased ? 0.15 : 0.075)) }

    private var field: some View {
        TextField(draft.selected.isEmpty ? "Write an answer" : "Add a note (optional)", text: text, selection: $insertion, axis: .vertical)
            .textFieldStyle(.plain).lineLimit(1...6).focused($typing)
            .onKeyPress(keys: [.return, "\u{3}"], phases: [.down, .repeat], action: key)
            .padding(.horizontal, 14).padding(.vertical, 7)
            #if os(iOS)
            .frame(minHeight: 44)
            #else
            .frame(minHeight: 32)
            #endif
            .background(quiet, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.tint, lineWidth: typing ? 2 : 0).allowsHitTesting(false) }
            .accessibilityLabel(draft.selected.isEmpty ? "Your answer" : "Optional note")
    }

    @ViewBuilder private var date: some View {
        DatePicker("Date", selection: $day, displayedComponents: .date).labelsHidden().datePickerStyle(.compact)
        Button("Use date") {
            let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: day)
            if let y = parts.year, let m = parts.month, let d = parts.day { text.wrappedValue = String(format: "%04d-%02d-%02d", y, m, d) }
        }
        .buttonStyle(PromptButtonStyle(kind: .quiet))
    }

    private func send() {
        guard let answer = chat.answer(to: prompt), chat.canDecide(prompt) else { return }
        typing = false
        Task {
            if await chat.decide([answer]) { AccessibilityNotification.Announcement("Answer sent").post() }
        }
    }

    // Handle Return and keypad Enter only in the focused answer field.
    private func key(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.intersection([.option, .command, .control]).isEmpty else { return .ignored }
        #if os(macOS)
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.hasMarkedText() { return .ignored }
        #endif
        if press.modifiers.contains(.shift) {
            guard var words = draft.text, let insertion, case .selection(let range) = insertion.indices else { return .ignored }
            words.replaceSubrange(range, with: "\n")
            text.wrappedValue = words
            self.insertion = TextSelection(insertionPoint: words.index(after: range.lowerBound))
            return .handled
        }
        if press.phase == .down { send() }
        return .handled
    }
}

/// What was asked and answered. The choices of the time stay readable. Nothing here can send again.
struct SettledQuestion: View {
    let chat: ServerChat
    let prompt: Prompt
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let choices = prompt.question?.choices ?? [], chosen = prompt.question?.chosen ?? []
        let summary = chosen.isEmpty ? prompt.outcome : chosen.joined(separator: ", ")
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: prompt.title).font(.subheadline).quietWords()
            if choices.isEmpty {
                Text(verbatim: summary).fontWeight(.semibold).textSelection(.enabled)
            } else {
                Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { expanded.toggle() } } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(verbatim: summary).fontWeight(.semibold).multilineTextAlignment(.leading)
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold)).quietWords().rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .timelineActionLabel()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(prompt.state == "done" ? "Your answer, \(summary)" : summary)
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityHint(expanded ? "Hides the choices" : "Shows all \(choices.count) choices")
                if expanded {
                    ForEach(choices) { choice in
                        let on = prompt.question?.selected?.contains(choice.id) == true
                        Label { Text(verbatim: choice.label).fontWeight(on ? .semibold : .regular) } icon: {
                            Image(systemName: on ? "checkmark" : "minus").foregroundStyle(on ? .primary : .tertiary).accessibilityHidden(true)
                        }
                        .padding(.vertical, 4).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            if !chosen.isEmpty, let note = prompt.question?.note { Text(verbatim: note).textSelection(.enabled) }
            if prompt.state == "done", let next = chat.messages.last(where: { $0.quote?.correctionFor == prompt.id }) {
                Button("Show correction", systemImage: "arrow.down.right") { chat.messageTarget = MessageAnchor(id: next.id, seq: next.seq) }
                    .buttonStyle(.borderless).font(.callout)
            }
            if prompt.continuation == .failed { Text("Answer saved. What came after it stopped.").font(.footnote).quietWords() }
            PromptProblem(chat: chat, prompt: prompt, open: false)
        }
        .labelStyle(.titleAndIcon)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, cardInset).padding(.vertical, 6)
        .cardWidth()
    }
}
