import SwiftUI

/// What Pip asked in this call. A question is answered with the same control as in chat,
/// including its Send button. An approval only leads to the chat: it is decided next to its exact content.
struct CallQuestion: View {
    let chat: ServerChat
    @Environment(Model.self) private var model
    @Environment(\.typingInCall) private var typing

    /// On Mac the For You button and its count stay in the toolbar, so a closed call bar leaves this out.
    private var reviews: Bool {
        #if os(macOS)
        model.call.expanded
        #else
        !typing
        #endif
    }

    static func question(in chat: ServerChat) -> Prompt? { chat.callQuestions.first }

    private func hint(_ question: Prompt) -> String {
        let how = question.question?.choices.isEmpty != false ? "write it" : question.question?.multiple == true ? "choose one or more" : "choose one"
        return model.call.micOn ? "Say your answer or \(how)" : how.prefix(1).uppercased() + how.dropFirst()
    }

    var body: some View {
        let question = Self.question(in: chat)
        VStack(alignment: .leading, spacing: 14) {
            if let done = chat.prompt(model.call.live?.answered), !done.waits() { PromptCard(chat: chat, prompt: done) }
            if let question {
                VStack(alignment: .leading, spacing: 6) {
                    Group {
                        if question.topicId != chat.account.chatId { Text(verbatim: chat.topicTitle(question.topicId)) }
                        Text(hint(question))
                    }
                    .font(.subheadline).foregroundStyle(.secondary).padding(.leading, 12)
                    PromptCard(chat: chat, prompt: question).id(question.id)
                }
            }
            if reviews, let review = chat.callReview {
                Button("Review in Chat", systemImage: "bubble.left") {
                    model.open(conversation: review.topicId)
                }
                    .buttonStyle(.bordered)
                    #if os(iOS)
                    .controlSize(.large)
                    #endif
                    .frame(maxWidth: .infinity)
            }
        }
        .environment(\.cardPlace, .call)
        // Keep the answered question in view.
        .onChange(of: question?.id) { old, _ in model.call.live?.answered = old }
    }
}

extension EnvironmentValues {
    /// True while the keyboard is up during a call. The answer field then gets the space.
    @Entry var typingInCall = false
}
