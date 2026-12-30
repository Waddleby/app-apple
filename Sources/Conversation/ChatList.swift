import SwiftUI

struct ConversationAvatar: View {
    @Environment(Model.self) private var model
    let topic: Topic?
    var size: CGFloat = 46

    var body: some View {
        if let topic {
            TopicMark(topic: topic, size: size)
        } else {
            Companion(palette: model.plumage, custom: model.photo, state: model.displayedState,
                      size: size * 0.86, frozen: model.readOnly)
                .frame(width: size, height: size)
                .background(model.plumage.colors.0.opacity(0.16), in: .circle)
                .accessibilityHidden(true)
        }
    }
}

struct TopicMark: View {
    let topic: Topic
    let size: CGFloat
    private static let colors: [Color] = [.blue, .teal, .green, .orange, .pink, .purple, .indigo, .brown]

    var body: some View {
        // Stable across launches, unlike hashValue.
        let color = Self.colors[topic.id.uuidString.utf8.reduce(0) { $0 &+ Int($1) } % Self.colors.count]
        Text(topic.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1).uppercased())
            .font(.system(size: size * 0.44, weight: .medium, design: .rounded))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.16), in: .rect(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct HeaderPicture: View {
    @Environment(Model.self) private var model
    let size: CGFloat
    var body: some View {
        if let topic = model.topic {
            TopicMark(topic: topic, size: size * 0.84)
        } else {
            Companion(palette: model.plumage, custom: model.photo, state: model.displayedState, size: size, frozen: model.readOnly)
        }
    }
}

extension ServerChat {
    func latest(in topic: String?) -> ServerMessage? {
        messages.last { $0.topicId == topic && !$0.body.isEmpty }
    }

    /// The question or approval a conversation is waiting on, short enough for a bubble.
    func waitingPrompt(in topic: String?) -> String? {
        let id = topic ?? account.chatId
        return openPrompts.last { $0.topicId == id && ($0.isApproval || workspace?.snoozed("decision", $0.id) != true) }?.short
    }
}

/// A pinned conversation. What it is waiting for floats over it, like an unread message in Messages.
struct PinnedConversation: View {
    let topic: Topic?
    let name: String
    let prompt: String?
    let selected: Bool
    #if os(iOS)
    private let size: CGFloat = 84, bubbleWidth: CGFloat? = 140
    #else
    // As wide as its column. A Mac sidebar is narrower than two bubbles on iPad.
    private let size: CGFloat = 60, bubbleWidth: CGFloat? = nil
    #endif

    var spoken: String {
        [name, topic == nil ? "main chat" : "pinned", prompt.map { "waiting for you, \($0)" }, topic?.flag == "Unread" ? "unread" : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        VStack(spacing: 6) {
            ConversationAvatar(topic: topic, size: size)
                .padding(.top, size == 84 ? 30 : 26)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .top) {
                    if let prompt {
                        Text(verbatim: prompt).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 120)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color.bubble, in: .rect(cornerRadius: 13, style: .continuous))
                            .overlay(alignment: .bottom) {
                                Circle().fill(Color.bubble).frame(width: 9, height: 9).offset(x: -12, y: 3)
                            }
                            .frame(width: bubbleWidth)
                    }
                }
            HStack(spacing: 5) {
                if topic?.flag == "Unread" { Circle().fill(.blue).frame(width: 9, height: 9) }
                Text(verbatim: name).font(.footnote).lineLimit(1)
            }
        }
        .padding(.horizontal, 4).padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(selected ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.rect)
    }
}

struct ConversationRow: View {
    @Environment(\.dynamicTypeSize) private var type
    #if os(iOS)
    private let size: CGFloat = 46
    #else
    private let size: CGFloat = 34
    #endif
    let topic: Topic
    let latest: ServerMessage?
    let prompt: String?

    private var preview: String { prompt ?? latest?.body.replacing("\n", with: " ") ?? topic.note }
    private var time: String {
        guard let date = latest?.createdAt else { return "" }
        if Calendar.current.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    var body: some View {
        HStack(spacing: 10) {
            mark.frame(width: 14)
            if !type.isAccessibilitySize { ConversationAvatar(topic: topic, size: size) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: topic.title).font(.headline).lineLimit(type.isAccessibilitySize ? 3 : 1)
                    Spacer(minLength: 6)
                    if !type.isAccessibilitySize { Text(time).font(.subheadline).foregroundStyle(.secondary) }
                }
                Text(verbatim: preview).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([topic.title, topic.flag, preview, time].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    @ViewBuilder private var mark: some View {
        switch topic.flag {
        case "Needs you": Image(systemName: "hand.raised.fill").font(.caption).foregroundStyle(.orange)
        case "Unread", "New": Circle().fill(.blue).frame(width: 9, height: 9)
        default: Color.clear.frame(height: 1)
        }
    }
}
