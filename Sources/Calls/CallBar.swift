import SwiftUI

struct CompactCallBar: View {
    @Environment(Model.self) private var model
    private var call: VoiceSession { model.call }
    private var status: String { call.doing }
    /// Pip asked something in this call and still waits for the answer.
    private var asked: Bool { call.live?.closed != true && model.server?.callQuestions.isEmpty == false }
    #if os(macOS)
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var answering = false
        private var open: Bool { call.expanded || answering }
        private let onScreen = true
        private let control: CGFloat = 32
    #else
        /// The call screen covers this bar.
        private var onScreen: Bool { !call.expanded }
        private let control: CGFloat = 44
        @ScaledMetric(relativeTo: .caption) private var scaledWidth: CGFloat = 238
        private var width: CGFloat { min(260, max(222, scaledWidth)) }
        private var compactStatus: String {
            guard let live = call.live else { return status }
            if live.closed { return "Ended" }
            if asked { return "Question" }
            return call.doing
        }
    #endif

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            controls
            if call.expanded {
                DesktopCallTranscript()
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                    .padding(.bottom, 6)
            }
            if let chat = model.server, let live = call.live, !live.closed, !chat.callCards.isEmpty {
                CallCards(chat: chat, live: live).padding(.top, 6)
            }
            if let chat = model.server, asks(chat) {
                if let question = CallQuestion.question(in: chat), !call.expanded && !answering {
                    Button { answering = true } label: {
                        HStack(spacing: 8) {
                            Text(verbatim: question.title).fontWeight(.medium).lineLimit(1)
                            Spacer(minLength: 8)
                            Text("Answer").font(.callout.weight(.semibold)).foregroundStyle(.black)
                                .padding(.horizontal, 14).frame(minHeight: 28).background(.white, in: .capsule)
                        }
                        .padding(.leading, 12).padding(.trailing, 4).frame(minHeight: 36)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows the choices from \(chat.topicTitle(question.topicId))")
                } else {
                    ScrollView { CallQuestion(chat: chat).padding(12) }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxHeight: 280).fixedSize(horizontal: false, vertical: true)
                        .background(.black.opacity(0.2), in: .rect(cornerRadius: 16, style: .continuous))
                        .padding(.top, 6)
                }
            }
        }
        .onChange(of: open) { if !open { call.live?.answered = nil } }
        .padding(6)
        .frame(maxWidth: 440)
        // Pip's color keeps the conversation below from shining through the words, also in a window in the back.
        .background(model.plumage.dock, in: .rect(cornerRadius: 22, style: .continuous))
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .tint(.white).environment(\.colorScheme, .dark)
        // The answer stays on the card, also when nothing else is waiting.
        .onChange(of: model.server.flatMap(CallQuestion.question)?.id) { old, _ in call.live?.answered = old }
        .onChange(of: call.live?.closed) { if call.live?.closed == true { call.expanded = true } }
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: open)
        #else
        controls
            .padding(4)
            .frame(idealWidth: width, maxWidth: width)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .glassEffect(.regular.tint(model.plumage.dock), in: .capsule)
            .environment(\.colorScheme, .dark)
        #endif
    }

    #if os(macOS)
    /// The question in the bar. The conversation of the call leaves its question to the call. Another chat that is
    /// open already shows its own, and so does For You.
    static func asked(_ model: Model) -> Prompt? {
        guard let chat = model.server, model.call.live?.closed != true, model.hub != .forYou,
              let question = CallQuestion.question(in: chat),
              question.topicId == chat.account.chatId || question.topicId != chat.selectedTopicID else { return nil }
        return question
    }

    private func asks(_ chat: ServerChat) -> Bool {
        guard call.live?.closed != true, model.hub != .forYou else { return false }
        if CallQuestion.question(in: chat) != nil { return call.expanded || Self.asked(model) != nil }
        return answering && call.live?.answered != nil || call.expanded && chat.callReview != nil
    }
    #endif

    private var controls: some View {
        HStack(spacing: 5) {
            Button {
                #if os(macOS)
                if open { answering = false; call.expanded = false } else { call.expanded = true }
                #else
                call.expanded.toggle()
                #endif
            } label: {
                HStack(spacing: 6) {
                    Companion(palette: model.plumage, custom: model.photo,
                              state: asked ? .needs : call.indicator, size: 32, inCall: onScreen)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(call.title).font(.subheadline.bold()).lineLimit(1)
                            #if os(iOS)
                                Image(systemName: "chevron.up").font(.caption2.bold()).foregroundStyle(.secondary)
                            #endif
                        }
                        callDetails
                    }
                    Spacer(minLength: 0)
                    #if os(macOS)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(open ? 180 : 0))
                            .foregroundStyle(.secondary)
                    #endif
                }
                .padding(.horizontal, 5)
                .frame(minHeight: control)
                .contentShape(.rect)
            }
            .accessibilityLabel(Text(call.title))
            .accessibilityValue(accessibleStatus)
            #if os(macOS)
            .help(open ? "Show less" : "Show transcript")
            .accessibilityHint(open ? "Show less" : "Show transcript")
            #else
            .accessibilityHint(asked ? "Shows the question" : "Expand call")
            #endif
            Button {
                call.live?.toggleMic()
            } label: {
                Image(systemName: call.micOn ? "mic.fill" : "mic.slash.fill")
                    .frame(width: control, height: control)
                    #if os(macOS)
                    .foregroundStyle(call.micOn ? Color.white : .black)
                    .background(call.micOn ? .white.opacity(0.18) : .white, in: .circle)
                    #else
                    .foregroundStyle(call.micOn ? Color.primary : Color.black)
                    .background(call.micOn ? .white.opacity(0.18) : .white, in: .circle)
                    #endif
                    .contentShape(.circle)
            }
            .disabled(call.live?.canToggleMic != true)
            .help(call.micOn ? "Mute" : "Unmute")
            .accessibilityLabel(call.micOn ? "Mute" : "Unmute")
            Button {
                call.end(model)
            } label: {
                Image(systemName: "phone.down.fill")
                    .frame(width: control, height: control)
                    .foregroundStyle(.white).background(.red, in: .circle)
                    .contentShape(.circle)
            }
            .accessibilityLabel("End call").help("End call")
        }
        .buttonStyle(.plain)
    }

    private var accessibleStatus: Text {
        let status = asked ? "\(status), has a question for you" : status
        guard let start = call.timerStart else { return Text(status) }
        return Text("\(status), \(Text(start, style: .timer))")
    }

    private var callDetails: some View {
        #if os(macOS)
        let detail = Text(status).lineLimit(call.expanded ? nil : 1)
        #else
        let detail = Text(compactStatus).lineLimit(1).fontWeight(asked ? .semibold : nil).foregroundStyle(asked ? .yellow : .primary)
        #endif
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                if let start = call.timerStart {
                    Text(start, style: .timer).monospacedDigit().foregroundStyle(.secondary)
                }
                detail
            }
            .fixedSize()
            detail
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
    }
}

#if os(iOS)
    /// What Pip asked or showed, under a minimized call in a conversation. Answering returns to the call.
    /// In the conversation of the call the question is already on screen.
    struct CallAsk: View {
        var topic: String?
        @Environment(Model.self) private var model

        var body: some View {
            if let chat = model.server, !model.call.expanded, let line = line(in: chat) {
                line
                    .foregroundStyle(.white)
                    .background(model.plumage.dock, in: .rect(cornerRadius: 26, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.16)) }
            }
        }

        private func line(in chat: ServerChat) -> CallAskRow? {
            if let question = chat.callQuestions.first {
                return question.topicId == topic ?? chat.account.chatId ? nil : CallAskRow(prompt: question.title)
            }
            return chat.callCards.last.map { CallAskRow(prompt: $0.line, action: "Show", symbol: widgetSymbol($0.widget.symbol)) }
        }
    }

    private struct CallAskRow: View {
        let prompt: String
        var action = "Answer"
        var symbol: String?
        @Environment(Model.self) private var model
        var body: some View {
            Button(action: open) {
                HStack(spacing: 12) {
                    if let symbol { Image(systemName: symbol).symbolRenderingMode(.multicolor).accessibilityHidden(true) }
                    Text(verbatim: prompt).font(.body.weight(.medium)).lineLimit(2)
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    // White is for what waits for an answer.
                    Text(verbatim: action).font(.subheadline.weight(.semibold)).foregroundStyle(symbol == nil ? .black : .white)
                        .padding(.horizontal, 16).frame(minHeight: 36).background(.white.opacity(symbol == nil ? 1 : 0.18), in: .capsule)
                }
                .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8).frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityHint("Opens the call")
        }

        private func open() {
            // The line names a card, so the call has to show it, also after someone hid it there.
            if symbol != nil { model.call.live?.putAway(nil) }
            model.call.expanded = true
        }
    }

    /// A minimized call on every page that is not a conversation. It stands at the bottom, in reach of a thumb,
    /// in Pip's color like the call itself. A question is part of it.
    struct CallDock: View {
        @Environment(Model.self) private var model
        private var call: VoiceSession { model.call }

        var body: some View {
            if call.started != nil {
                let question = call.live?.closed == true ? nil : model.server?.callQuestions.first
                VStack(spacing: 0) {
                    let card = question == nil && call.live?.closed == false ? model.server?.callCards.last : nil
                    if let question { CallAskRow(prompt: question.title) }
                    if let card { CallAskRow(prompt: card.line, action: "Show", symbol: widgetSymbol(card.widget.symbol)) }
                    if question != nil || card != nil {
                        Divider().overlay(.white.opacity(0.2)).padding(.horizontal, 12)
                    }
                    HStack(spacing: 10) {
                        Button { call.expanded = true } label: {
                            HStack(spacing: 10) {
                                Companion(palette: model.plumage, custom: model.photo, state: question == nil ? call.indicator : .needs, size: 48, inCall: !call.expanded)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(call.title).font(.headline).lineLimit(1)
                                    HStack(spacing: 6) {
                                        if let start = call.timerStart { Text(start, style: .timer).monospacedDigit() }
                                        Text(call.doing).lineLimit(1)
                                    }
                                    .font(.subheadline).foregroundStyle(.white.opacity(0.8))
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(.rect)
                        }
                        .accessibilityElement(children: .combine).accessibilityHint("Expand call")
                        round(call.micOn ? "mic.fill" : "mic.slash.fill", call.micOn ? "Mute" : "Unmute",
                              fill: call.micOn ? .white.opacity(0.18) : .white, ink: call.micOn ? .white : .black) { call.live?.toggleMic() }
                            .disabled(call.live?.canToggleMic != true)
                        round("phone.down.fill", "End call", fill: .red, ink: .white) { call.end(model) }
                    }
                    .padding(6)
                }
                .buttonStyle(.plain).foregroundStyle(.white)
                .padding(4)
                .background(model.plumage.dock, in: .rect(cornerRadius: 32, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(.white.opacity(0.16)) }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(maxWidth: 560)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .environment(\.colorScheme, .dark)
            }
        }

        private func round(_ symbol: String, _ name: String, fill: Color, ink: Color, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: symbol).font(.title3).foregroundStyle(ink)
                    .frame(width: 48, height: 48).background(fill, in: .circle).contentShape(.circle)
            }
            .accessibilityLabel(name)
        }
    }
#endif

#if os(macOS)
    private struct DesktopCallTranscript: View {
        @Environment(Model.self) private var model
        @State private var cancellation: LiveCall.Cancellation?
        private var call: VoiceSession { model.call }

        var body: some View {
            VStack(spacing: 9) {
                Divider()
                if !call.captions.isEmpty {
                    ViewThatFits(in: .vertical) {
                        captions.fixedSize(horizontal: false, vertical: true)
                        ScrollView { captions }
                            .defaultScrollAnchor(.bottom)
                    }
                    .frame(maxHeight: 132)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Transcript")
                }
                if let live = call.live { controls(live) }
            }
        }

        private var captions: some View {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(call.captions.enumerated(), id: \.offset) { _, line in
                    let speaker = line.prefix { $0 != ":" }
                    Text("\(Text(speaker + ":").fontWeight(.semibold))\(String(line.dropFirst(speaker.count + 1)))")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }

        private func controls(_ live: LiveCall) -> some View {
            VStack(spacing: 9) {
                if let warning = live.problem {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if live.connected {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { actions(live) }.fixedSize()
                        VStack(spacing: 8) { actions(live) }
                    }
                    .buttonStyle(.bordered)
                    .cancelWorkDialog($cancellation, live: live)
                    Text("Work goes on in your chat with \(call.title) after you hang up.")
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                } else if live.closed {
                    Button("Done") { call.end(model) }.buttonStyle(.bordered)
                }
            }
            .lineLimit(nil)
            .multilineTextAlignment(.center)
        }

        @ViewBuilder private func actions(_ live: LiveCall) -> some View {
            CaptionsOnly(live: live).toggleStyle(.button)
            if let target = live.cancellation {
                Button("Cancel work", role: .destructive) { cancellation = target }
            }
        }
    }
#endif
