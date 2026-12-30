import SwiftUI

/// Opens the thread in T3 Code, or in the browser if the app isn't installed.
struct OpenThreadButton: View {
    let thread: ThreadAddress
    var verb = "Open"
    var prominent = false
    @Environment(\.openURL) private var openURL

    #if os(macOS)
    /// Asks the system. Nothing opens and no permission is needed.
    private var installed: Bool {
        URL(string: "t3code://threads").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) } != nil
    }
    #else
    private let installed = true
    #endif

    var body: some View {
        let app = installed
        let button = Button { open(app: app) } label: {
            Label(verb + (app ? " in T3 Code" : " in Browser"), systemImage: "arrow.up.forward.app")
        }
        .contextMenu {
            #if os(macOS)
            if app, let web = thread.web { Button("Open in Browser", systemImage: "safari") { openURL(web) } }
            #endif
            if let link = thread.universal { ShareLink(item: link) }
        }
        // A list gives labels a wide icon column, which breaks the button in For You.
        .labelStyle(.titleAndIcon)
        .buttonBorderShape(.capsule)
        .fixedSize()
        if prominent { button.buttonStyle(.borderedProminent) } else { button.buttonStyle(.bordered) }
    }

    private func open(app: Bool) {
        #if os(macOS)
        if let url = app ? thread.desktop : thread.web { openURL(url) }
        #else
        guard let link = thread.universal else { return }
        UIApplication.shared.open(link, options: [.universalLinksOnly: true]) { opened in
            if !opened, let web = thread.web { openURL(web) }
        }
        #endif
    }
}

/// What an agent waits for. T3 Code takes the answer, so nothing here can be chosen.
struct CodingPromptCard: View {
    let chat: ServerChat
    let prompt: Prompt
    let open: Bool
    @Environment(\.cardPlace) private var place

    private var thread: CodingThread? { prompt.thread }
    private var questions: [CodingQuestion] { prompt.questions }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // In the chat the message above names the thread.
            if place != .chat {
                Label([prompt.title, prompt.line].compactMap(\.self).joined(separator: " · "), systemImage: widgetSymbol(prompt.symbol))
                    .font(.subheadline.weight(.medium)).quietWords()
            }
            ForEach(questions.enumerated(), id: \.offset) { _, question in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: question.prompt).font(.headline)
                    ForEach((question.options ?? []).enumerated(), id: \.offset) { _, option in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: option.label).fontWeight(.medium)
                            if let detail = option.detail { Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary) }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if questions.isEmpty {
                Text("Permission to continue").font(.headline)
            }
            if open { actions } else {
                Label(prompt.outcome, systemImage: prompt.state == "done" ? "checkmark" : "minus.circle").font(.subheadline.weight(.medium)).quietWords()
            }
            // T3 Code takes the answer, so only a failed Dismiss needs words.
            PromptProblem(chat: chat, prompt: prompt, open: false)
        }
        .labelStyle(.titleAndIcon)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .padding(cardInset)
        .cardSurface()
    }

    @ViewBuilder private var actions: some View {
        if thread?.state == "unreachable" {
            Text("Can’t reach T3 Code right now. The computer may be asleep.").font(.subheadline).foregroundStyle(.secondary)
        }
        // Large words need two rows.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { openThread; Spacer(minLength: 0); dismiss }
            VStack(alignment: .leading, spacing: 12) { openThread; dismiss }
        }
    }
    @ViewBuilder private var openThread: some View {
        if let thread { OpenThreadButton(thread: thread.address, verb: questions.isEmpty ? "Approve" : "Answer", prominent: true) }
    }
    private var dismiss: some View {
        Button("Dismiss") { Task { await chat.decide([.init(id: prompt.id, action: "dismiss")]) } }
            .buttonStyle(.borderless).foregroundStyle(.secondary)
            .disabled(!chat.canDecide(prompt))
            .help("Hides it here. The agent keeps waiting in T3 Code.")
            .accessibilityHint("Hides it here. The agent keeps waiting in T3 Code.")
    }
}

/// The open questions on screen, so the shortcut appears only when it helps.
@Observable final class VisiblePrompts {
    static let shared = VisiblePrompts()
    /// One entry per row view. A rebuilt row appears before its old copy goes away.
    fileprivate var views: [UUID: String] = [:]
    func contains(_ id: String) -> Bool { views.values.contains(id) }
}

struct TracksVisibleQuestion: ViewModifier {
    let prompt: Prompt
    @State private var view = UUID()

    func body(content: Content) -> some View {
        content
            .onScrollVisibilityChange(threshold: 0.3) { visible in
                guard prompt.isElsewhere else { return }
                VisiblePrompts.shared.views[view] = visible ? prompt.id : nil
            }
            .onDisappear { VisiblePrompts.shared.views[view] = nil }
    }
}

/// Leads back to an open question that newer messages have pushed out of view.
struct WaitingAgents: View {
    let chat: ServerChat

    var body: some View {
        let open = chat.openPrompts.filter {
            $0.isElsewhere && $0.topicId == chat.conversationID && !VisiblePrompts.shared.contains($0.id)
        }
        if let first = open.first {
            Button {
                if let message = chat.messages.first(where: { $0.id == first.messageId }) {
                    chat.messageTarget = MessageAnchor(id: message.id, seq: message.seq)
                }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "questionmark.bubble.fill").foregroundStyle(.orange).accessibilityHidden(true)
                    Text(verbatim: open.count > 1 ? "\(open.count) agents wait for you" : first.short)
                        .fontWeight(.medium).lineLimit(1)
                    Spacer(minLength: 6)
                    Text("Show").fontWeight(.semibold).foregroundStyle(.tint)
                }
                .font(.subheadline).padding(.horizontal, 14).frame(minHeight: 40).contentShape(.capsule)
            }
            .buttonStyle(.plain).glassEffect(in: .capsule)
            .padding(.bottom, 7)
            .accessibilityHint("Goes to the question")
        }
    }
}
