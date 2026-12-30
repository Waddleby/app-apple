import SwiftUI

/// As tall as its content, up to a limit. A frame with a maximum height takes all of it, even for one line.
private struct UpToHeight: Layout {
    let limit: CGFloat
    init(_ limit: CGFloat) { self.limit = limit }

    private func fitted(_ proposal: ProposedViewSize, _ content: LayoutSubview) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width, height: min(limit, content.sizeThatFits(.init(width: proposal.width, height: nil)).height))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first.map { $0.sizeThatFits(fitted(proposal, $0)) } ?? .zero
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
    }
}

struct ServerDeliveryIssue: View {
    let chat: ServerChat
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            UpToHeight(160) {
                ViewThatFits(in: .vertical) {
                    details.fixedSize(horizontal: false, vertical: true)
                    ScrollView { details.frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
            if let pending = chat.pending, !chat.sending {
                let status = Text(chat.sendProblem == .changed ? "Send blocked" : "Delivery unconfirmed")
                    .fontWeight(.medium)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        status.fixedSize()
                        Spacer(minLength: 8)
                        deliveryActions(pending).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        status
                        HStack { deliveryActions(pending) }.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        status
                        deliveryActions(pending)
                    }
                }
                .buttonStyle(.bordered)
                .font(.subheadline)
                #if os(iOS)
                .controlSize(.large)
                #endif
            }
        }
        .font(.footnote)
        .confirmationDialog("Discard this pending message?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Discard local copy", role: .destructive) { chat.discard() }
        } message: {
            Text("The server may already have received it.")
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let problem = chat.sendProblem ?? chat.readProblem {
                Label(problem.localizedDescription, systemImage: "exclamationmark.triangle")
                    .fontWeight(.medium)
            }
            if let error = chat.readProblem, let send = chat.sendProblem, error != send {
                Text(error.localizedDescription)
            }
            if let pending = chat.pending, !chat.sending {
                Text(verbatim: chat.topicTitle(pending.topicId ?? chat.account.chatId)).fontWeight(.semibold)
                if let name = pending.upload?.name {
                    let more = pending.moreImages?.count ?? 0
                    Label(more > 0 ? "\(more + 1) images" : name, systemImage: "paperclip")
                }
                Text(pending.body).lineLimit(2).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private func deliveryActions(_ pending: ChatCommand) -> some View {
        if chat.sendProblem != .changed {
            Button("Retry") { Task { await chat.send(retry: pending) } }
                .disabled(chat.mode == nil)
        }
        Button("Discard…", role: .destructive) { confirm = true }
    }
}
