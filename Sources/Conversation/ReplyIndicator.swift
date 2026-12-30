import SwiftUI

// Index visible rows once, after reactions and forwarded turns have been
// folded into their source. A normal adjacent answer needs no navigation.
struct ReplyLinks {
    struct Link: Identifiable {
        let anchor: MessageAnchor
        let text: String
        var id: String { anchor.id }

        init(_ row: ServerMessage) {
            anchor = MessageAnchor(id: row.id, seq: row.seq)
            text = row.body.prefix(120).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    var source: Link?
    var replies: [Link] = []

    static func index(_ rows: [ServerMessage]) -> [String: ReplyLinks] {
        var links: [String: ReplyLinks] = [:]
        var positions: [String: Int] = [:]
        for (index, row) in rows.enumerated() {
            defer { positions[row.id] = index }
            if let quote = row.quote {
                // Explicit replies already display their own quote. Corrections
                // and erased quotes aren't new branches of the conversation.
                guard quote.text != nil, quote.correctionFor == nil,
                      let parent = positions[quote.id], rows[parent].seq == quote.seq,
                      rows[parent].topicId == row.topicId else { continue }
                links[quote.id, default: ReplyLinks()].replies.append(Link(row))
            } else if row.author == .assistant, row.forwardedFrom == nil, row.fromMainChat != true,
                      let id = row.replyTo, let parent = positions[id], parent + 1 < index,
                      rows[parent].topicId == row.topicId, rows[parent].author == .owner {
                links[row.id, default: ReplyLinks()].source = Link(rows[parent])
                links[id, default: ReplyLinks()].replies.append(Link(row))
            }
        }
        return links
    }
}

struct ReplyIndicator: View {
    let replies: [ReplyLinks.Link]
    let jump: (MessageAnchor) -> Void

    var body: some View {
        if replies.count == 1, let reply = replies.first {
            Button { jump(reply.anchor) } label: {
                Text("1 reply").fontWeight(.medium).timelineActionLabel()
            }
            .buttonStyle(.plain)
            .accessibilityHint("Show the reply in this conversation")
            .help("Show reply")
        } else if !replies.isEmpty {
            Menu {
                ForEach(replies) { reply in
                    Button { jump(reply.anchor) } label: { Text(verbatim: reply.text) }
                }
            } label: {
                Text("\(replies.count) replies").fontWeight(.medium).timelineActionLabel()
            }
            .menuStyle(.borderlessButton).menuIndicator(.visible)
            #if os(macOS)
            .fixedSize()
            #endif
            .accessibilityHint("Choose a reply to show in this conversation")
        }
    }
}
