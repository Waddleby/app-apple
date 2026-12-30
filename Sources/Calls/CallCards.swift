import SwiftUI

extension ServerChat {
    /// Whether a card is open in the call, so Pip steps aside for it.
    func showsCallCard(_ live: LiveCall?) -> Bool {
        guard let live, let newest = callCards.last else { return false }
        return live.awayCard != newest.id && callQuestions.isEmpty
    }
}

/// The newest card in a call, and the way back to earlier ones. A question goes first, so the card waits as one line above it.
struct CallCards: View {
    let chat: ServerChat
    let live: LiveCall
    @State private var besideQuestion = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
    /// Someone who folds a card wants the bar out of the way, also when the next one comes.
    @State private var folded = false
    @Environment(Model.self) private var model
    #endif

    private func shows(_ newest: ShownCard) -> Bool {
        #if os(macOS)
        if folded { return false }
        #else
        if live.awayCard == newest.id { return false }
        #endif
        return chat.callQuestions.isEmpty || besideQuestion
    }

    var body: some View {
        let cards = chat.callCards
        if let newest = cards.last {
            let index = cards.firstIndex { $0.id == live.pickedCard } ?? cards.count - 1
            VStack(spacing: 6) {
                if shows(newest) {
                    #if os(macOS)
                    // The open transcript has the same words.
                    let heard = index == cards.count - 1 ? live.segments.last { !$0.owner }?.text : nil
                    if !model.call.expanded, let said = heard ?? cards[index].plainWords {
                        Text(verbatim: said.trimmingCharacters(in: .whitespacesAndNewlines)).font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 4)
                    }
                    #endif
                    #if os(iOS)
                    // Above the card, so a long one never pushes them away.
                    pager(cards, index)
                    card(cards[index])
                    #else
                    card(cards[index])
                    pager(cards, index)
                    #endif
                } else {
                    CallCardLine(card: newest, show: show)
                }
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: cards)
            .onChange(of: newest.id) { live.pickedCard = nil }
            .onChange(of: chat.callQuestions.first?.id) { besideQuestion = false }
        }
    }

    #if os(iOS)
    private static let target: CGFloat = 44
    #else
    private static let target: CGFloat = 28
    #endif

    private func pager(_ cards: [ShownCard], _ index: Int) -> some View {
        HStack(spacing: 4) {
            if cards.count > 1 {
                step("Earlier card", "chevron.backward", to: index > 0 ? cards[index - 1].id : nil)
                Text("\(index + 1) of \(cards.count)").monospacedDigit().accessibilityLabel("Card \(index + 1) of \(cards.count)")
                step("Later card", "chevron.forward", to: index < cards.count - 1 ? cards[index + 1].id : nil)
            }
            Spacer(minLength: 0)
            Button { hide(cards[cards.count - 1]) } label: { Text("Hide").padding(.horizontal, 10).frame(minWidth: Self.target, minHeight: Self.target).contentShape(.rect) }
        }
        .font(.subheadline).foregroundStyle(.white.opacity(0.85)).buttonStyle(.plain)
    }

    @ViewBuilder private func card(_ card: ShownCard) -> some View {
        let answer = AnswerCard(chat: chat, shown: card.widget).environment(\.cardPlace, .call).id(card.id).transition(.opacity)
        #if os(macOS)
        ScrollView { answer }.scrollBounceBehavior(.basedOnSize).frame(maxHeight: 380).fixedSize(horizontal: false, vertical: true)
        #else
        answer
        #endif
    }

    private func step(_ name: String, _ symbol: String, to id: String?) -> some View {
        Button { live.pickedCard = id } label: {
            Label(name, systemImage: symbol).labelStyle(.iconOnly).frame(minWidth: Self.target, minHeight: Self.target).contentShape(.rect)
        }
            .disabled(id == nil).opacity(id == nil ? 0.35 : 1)
    }

    private func hide(_ newest: ShownCard) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            besideQuestion = false
            #if os(macOS)
            folded = true
            live.pickedCard = nil
            #else
            live.putAway(newest.id)
            #endif
        }
    }

    private func show() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            besideQuestion = true
            #if os(macOS)
            folded = false
            #else
            live.putAway(nil)
            #endif
        }
    }
}

/// A card that is put away: one line, and the way back.
private struct CallCardLine: View {
    let card: ShownCard
    let show: () -> Void

    var body: some View {
        Button(action: show) {
            HStack(spacing: 10) {
                Image(systemName: widgetSymbol(card.widget.symbol)).symbolRenderingMode(.multicolor).accessibilityHidden(true)
                Text(verbatim: card.line).fontWeight(.medium).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text("Show").font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 30).background(.white.opacity(0.18), in: .capsule)
            }
            .padding(.leading, 14).padding(.trailing, 7)
            #if os(iOS)
            .frame(minHeight: 48).background(.white.opacity(0.1), in: .capsule)
            #else
            .frame(minHeight: 36)
            #endif
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityHint("Shows the card")
    }
}

extension ShownCard {
    /// What Pip wrote with it, without the marks of a document.
    var plainWords: String? {
        let text = (try? AttributedString(markdown: said)).map { String($0.characters) } ?? said
        return text.isEmpty ? nil : text
    }
}
