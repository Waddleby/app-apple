import SwiftUI

/// What Pip did on its own comes back like a link in Messages: the answer as text, and right below it a preview of
/// where it is from. Both are one message, and the preview opens the whole session.
struct SessionEntry<Picture: View>: View {
    let title, about: String
    var summary: String?
    var tail = false
    let open: () -> Void
    @ViewBuilder let picture: Picture

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let summary, !summary.isEmpty {
                DocumentBody(source: summary, inChat: true).fixedSize(horizontal: false, vertical: true)
                    .assistantBubble(tail: false).frame(maxWidth: 344, alignment: .leading)
            }
            Button(action: open) { LinkPreview(title: title, about: about, tail: tail) { picture } }
                .buttonStyle(.plain).accessibilityHint("Opens the whole session")
                .alignmentGuide(.bubbleCenter) { $0[VerticalAlignment.center] }
        }
    }
}

/// A picture from edge to edge with a title and its source below. Without a picture it is as small as its words.
struct LinkPreview<Picture: View>: View {
    let title, about: String
    var tail = false
    @ViewBuilder let picture: Picture

    var body: some View {
        let plain = Picture.self == EmptyView.self
        VStack(alignment: .leading, spacing: 0) {
            picture
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title).font(.footnote.weight(.semibold)).lineLimit(2)
                    Text(verbatim: about).font(.caption).foregroundStyle(.readable).lineLimit(1)
                }
                .frame(maxWidth: plain ? nil : .infinity, alignment: .leading)
                if plain { Image(systemName: "chevron.forward").font(.footnote.weight(.medium)).foregroundStyle(.secondary).accessibilityHidden(true) }
            }
            .multilineTextAlignment(.leading).padding(.horizontal, 12).padding(.vertical, 8)
            #if os(iOS)
            .frame(minHeight: 44)
            #endif
        }
        .frame(maxWidth: 280, alignment: .leading).fixedSize(horizontal: plain, vertical: true)
        .clipShape(.rect(cornerRadius: 15)).contentShape(.rect)
        .background(.quaternary.opacity(0.8), in: BubbleShape(outgoing: false, tail: tail))
    }
}

/// A finished or stopped session in the shared browser.
struct BrowserEntry: View {
    @Environment(Model.self) private var model
    let chat: ServerChat
    let work: BrowserWork
    var title: String?
    var summary: String?
    var tail = false

    private var about: String {
        var parts = [work.link?.site ?? "Browser"]
        if let time = work.time { parts.append(time) }
        if work.state == "failed" || work.state == "stopped" { parts.insert(work.look.name, at: 0) }
        return parts.joined(separator: " · ")
    }
    var body: some View {
        let title = work.title ?? title ?? "Browser session"
        // A stopped session has nothing to show for it, so it stays small.
        if let shot = work.shot, work.state != "stopped", work.private != true {
            SessionEntry(title: title, about: about, summary: summary?.opening, tail: tail, open: open) { PagePicture(chat: chat, job: work.id, step: shot) }
        } else {
            SessionEntry(title: title, about: about, summary: summary?.opening, tail: tail, open: open) { EmptyView() }
        }
    }
    private func open() { model.openBeside(.work(work.id)) }
}

/// The small line below a complete result. It opens the session with its steps.
struct BrowserLine: View {
    @Environment(Model.self) private var model
    let work: BrowserWork

    var body: some View {
        Button { model.openBeside(.work(work.id)) } label: {
            MessageLine(symbol: "macwindow", small: true) {
                Text("Browser session").fontWeight(.medium).foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 9)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Browser session" + (work.title.map { ", " + $0 } ?? "")).accessibilityHint("Shows the steps and pictures")
        .help("Show the steps and pictures")
    }
}

/// The label of a small line below a message that leads somewhere else.
struct MessageLine<Words: View>: View {
    let symbol: String
    var quiet = false
    var small = false
    @ViewBuilder let words: Words

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: symbol).font(.caption).foregroundStyle(quiet ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor)).accessibilityHidden(true)
            words
            Image(systemName: "chevron.forward").font(.caption2.weight(.semibold)).foregroundStyle(Color.accentColor).accessibilityHidden(true)
        }
        .font(small ? .caption : .callout)
        .multilineTextAlignment(.leading)
        .timelineActionLabel()
    }
}

extension BrowserWork {
    var time: String? {
        seconds.map { $0 < 60 ? "under a minute" : Duration.seconds($0).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 1)) }
    }
}

/// The top of a page across the whole width.
struct PagePicture: View {
    let chat: ServerChat
    let job: String
    let step: Int
    var body: some View {
        Color.clear.aspectRatio(16 / 9, contentMode: .fit)
            .overlay(alignment: .top) { JobPicture(chat: chat, job: job, step: step, fills: true) }.clipped()
    }
}

extension String {
    /// The first paragraph in words. Older results have their whole report in the message.
    var opening: String {
        let lines = components(separatedBy: .newlines).filter { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            return !line.hasPrefix("|") && URL.externalHTTPS(line) == nil
        }
        let text = lines.joined(separator: "\n").trimmed
        return text.components(separatedBy: "\n\n").first?.trimmed ?? text
    }
}
