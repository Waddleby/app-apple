import SwiftUI

/// The symbols of widgets and prompts. An unknown name gets a neutral one.
func widgetSymbol(_ name: String?) -> String {
    switch name {
    case "calendar": "calendar"
    case "chart": "chart.bar.fill"
    case "chat": "bubble.left"
    case "door": "door.left.hand.closed"
    case "drive": "folder"
    case "home": "house"
    case "image": "photo"
    case "issue": "circle.dashed"
    case "list": "list.bullet"
    case "mail": "envelope"
    case "map": "mappin.and.ellipse"
    case "news": "newspaper"
    case "note": "doc.text"
    case "pull": "arrow.triangle.pull"
    case "route": "arrow.triangle.turn.up.right.diamond.fill"
    case "tasks": "checklist"
    case "terminal": "terminal"
    case "thermometer": "thermometer.medium"
    case "train": "tram.fill"
    case "weather": "cloud.sun.fill"
    default: "info.circle"
    }
}

func toneColor(_ tone: String?) -> Color? {
    switch tone {
    case "info": .blue
    case "attention", "warning": .orange
    case "good": .green
    case "bad": .red
    default: nil
    }
}

private extension View {
    /// A signal color for words, or the quiet one.
    @ViewBuilder func toned(_ tone: String?) -> some View {
        switch tone {
        case "info": linkWords()
        case "attention": self
        default: if let color = toneColor(tone) { foregroundStyle(WordColor(color)) } else { quietWords() }
        }
    }
}

/// The space inside a card.
let cardInset: CGFloat = {
    #if os(macOS)
    13
    #else
    16
    #endif
}()

/// One frame for everything that is made of blocks. Each block is drawn once, here.
struct WidgetCard: View {
    let chat: ServerChat
    let widget: Widget
    @Environment(\.dynamicTypeSize) private var type

    private var route: WidgetRoute? { if case .map(let map) = widget.blocks.first { map.route } else { nil } }

    var body: some View {
        let clock = widget.clock, blocks = route == nil ? widget.blocks : Array(widget.blocks.dropFirst())
        VStack(alignment: .leading, spacing: 0) {
            if let route { RouteMap(route: route) }
            VStack(alignment: .leading, spacing: 11) {
                header(clock)
                if let status = widget.status { WidgetStatusLine(status: status) }
                if widget.incomplete && widget.blocks.isEmpty { Text(verbatim: widget.summary).font(.callout) }
            }
            .padding(cardInset)
            ForEach(blocks.enumerated(), id: \.offset) { _, block in
                switch block {
                case .list(let list): WidgetRows(list: list, clock: clock, source: widget.source?.name)
                case .text(let words): Text(verbatim: words).font(.callout).textSelection(.enabled).padding(.horizontal, cardInset).padding(.bottom, cardInset)
                case .facts(let facts): WidgetFacts(facts: facts).padding(.horizontal, cardInset).padding(.bottom, cardInset)
                case .chart(let chart): chartView(chart, clock).padding(.horizontal, cardInset).padding(.bottom, cardInset)
                case .map(let map): if let route = map.route { RouteMap(route: route) }
                case .pictures(let pictures): WidgetPictures(chat: chat, title: widget.title, pictures: pictures).padding(.bottom, cardInset)
                case .forecast, .trips: EmptyView()
                }
            }
            foot(clock)
        }
        .fixedSize(horizontal: false, vertical: true)
        .cardSurface()
    }

    @ViewBuilder private func chartView(_ chart: WidgetChart, _ clock: WidgetClock) -> some View {
        switch chart.style {
        case "bars": WidgetBars(bars: chart.bars ?? [], clock: clock)
        case "line": WidgetLine(chart: chart, clock: clock)
        default: WidgetSpans(chart: chart, clock: clock)
        }
    }

    private func header(_ clock: WidgetClock) -> some View {
        let lead = clock.text(widget.lead)
        let names = VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: widget.title).font(.headline).accessibilityAddTraits(.isHeader)
            if let detail = widget.detail { Text(verbatim: detail).font(.subheadline).quietWords() }
        }
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 11))
        return layout {
            if route == nil { WidgetSymbol(name: widgetSymbol(widget.symbol)) }
            names.frame(maxWidth: .infinity, alignment: .leading)
            if let lead { Text(verbatim: lead).font(.title.weight(.semibold)).monospacedDigit().fixedSize() }
        }
    }

    @ViewBuilder private func foot(_ clock: WidgetClock) -> some View {
        let first = widget.links.first, inLink = first?.kind == "t3code"
        let source = inLink ? nil : widget.source.map { source in
            [[source.name, source.account].compactMap(\.self).joined(separator: " · "), source.checkedAt.map(clock.moment)].compactMap(\.self).joined(separator: ", ")
        }
        let links = widget.links.filter { $0.address != nil || $0.kind == "t3code" }
        if source != nil || !links.isEmpty {
            let afterRows = if case .list = widget.blocks.last { true } else { false }
            VStack(spacing: 0) {
                if afterRows { Divider().padding(.leading, cardInset) }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        WidgetLinks(links: links)
                        if !links.isEmpty { Spacer(minLength: 0) }
                        sourceView(source)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 10) { WidgetLinks(links: links); sourceView(source) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, cardInset).padding(.vertical, afterRows ? 11 : 0).padding(.bottom, afterRows ? 0 : cardInset)
            }
        }
    }
    @ViewBuilder private func sourceView(_ text: String?) -> some View {
        if let text { Text(verbatim: text).font(.footnote).quietWords() }
    }
}

/// Where to look or continue. A web address that isn't the service's own shows its host.
struct WidgetLinks: View {
    let links: [WidgetLink]
    /// Below a result, where the words matter more.
    var quiet = false

    var body: some View {
        ForEach(links.enumerated(), id: \.offset) { index, link in
            if link.kind == "t3code", let environment = link.environment, let thread = link.thread {
                OpenThreadButton(thread: .init(environment: environment, id: thread), verb: link.label ?? "Open")
            } else if let address = link.address {
                Link(destination: address) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: link.label ?? address.site)
                        if let site = link.foreignSite { Text(verbatim: site).font(.footnote) }
                    }
                }
                .modifier(WidgetLinkStyle(first: index == 0 && !quiet)).fixedSize()
            }
        }
    }
}

private struct WidgetLinkStyle: ViewModifier {
    let first: Bool
    func body(content: Content) -> some View {
        if first { content.buttonStyle(CardButtonStyle()) } else { content.font(.subheadline.weight(.medium)).linkWords() }
    }
}

struct WidgetSymbol: View {
    let name: String
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 34
    var body: some View {
        #if os(macOS)
        Image(systemName: name).font(.body.weight(.medium)).foregroundStyle(.tint).frame(width: 20).accessibilityHidden(true)
        #else
        Image(systemName: name).font(.body.weight(.medium)).foregroundStyle(.tint)
            .frame(width: min(size, 48), height: min(size, 48)).background(.quaternary, in: .rect(cornerRadius: 9)).accessibilityHidden(true)
        #endif
    }
}

private struct WidgetStatusLine: View {
    let status: Widget.Status
    var body: some View {
        TimelineView(.everyMinute) { tick in
            HStack(spacing: 7) {
                Circle().fill(toneColor(status.tone) ?? .secondary).frame(width: 9, height: 9).accessibilityHidden(true)
                Text(verbatim: status.text).fontWeight(.semibold)
                if let since = status.since {
                    let seconds = Int((status.until ?? tick.date).timeIntervalSince(since))
                    Text(verbatim: (status.until == nil ? "for " : "after ") + seconds.travelTime).quietWords()
                }
            }
            .font(.subheadline).accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Rows

/// Rows reach both edges, and a linked row is one target.
private struct WidgetRows: View {
    let list: WidgetList
    let clock: WidgetClock
    let source: String?
    @State private var all = false
    private static let few = 5

    /// The current or next event is always in view.
    private func shown(_ now: Date) -> ArraySlice<WidgetItem> {
        guard !all, list.items.count > Self.few else { return list.items[...] }
        let next = list.style == "agenda" ? list.items.firstIndex { ($0.end ?? $0.start ?? .distantFuture) > now } ?? list.items.count : 0
        let from = min(max(0, next - 1), list.items.count - Self.few)
        return list.items[from..<from + Self.few]
    }

    var body: some View {
        let linked = list.items.contains { $0.link?.address != nil }
        TimelineView(.everyMinute) { tick in
            let rows = shown(tick.date)
            VStack(spacing: 0) {
                ForEach(Array(rows).enumerated(), id: \.offset) { _, item in
                    Divider().padding(.leading, cardInset)
                    if let address = item.link?.address {
                        Link(destination: address) { WidgetRow(item: item, clock: clock, now: tick.date, linked: linked) }.buttonStyle(.plain)
                    } else {
                        WidgetRow(item: item, clock: clock, now: tick.date, linked: linked)
                    }
                }
                if rows.count < list.items.count {
                    Divider().padding(.leading, cardInset)
                    Button { all = true } label: {
                        Text("Show \(list.items.count - rows.count) more").font(.subheadline.weight(.semibold)).linkWords()
                            .frame(maxWidth: .infinity, minHeight: WidgetRow.minimum, alignment: .leading).padding(.horizontal, cardInset).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                if let omitted = list.omitted, omitted > 0 {
                    Divider().padding(.leading, cardInset)
                    Text(source.map { "\(omitted) more in \($0)" } ?? "\(omitted) more").font(.subheadline).quietWords()
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, cardInset).padding(.vertical, 10)
                }
            }
        }
    }
}

private struct WidgetRow: View {
    let item: WidgetItem
    let clock: WidgetClock
    let now: Date
    /// Leaves room for the arrow, so what stands before it stays in line.
    let linked: Bool
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.cardPlace) private var place
    @State private var hovered = false
    #if os(macOS)
    static let minimum: CGFloat = 32
    @ScaledMetric(relativeTo: .body) private var timeWidth: CGFloat = 40
    #else
    static let minimum: CGFloat = 44
    @ScaledMetric(relativeTo: .body) private var timeWidth: CGFloat = 52
    #endif

    private var past: Bool { item.end.map { $0 <= now } ?? false }
    private var current: Bool { item.start.map { $0 <= now } == true && item.end.map { $0 > now } == true }

    var body: some View {
        HStack(alignment: type.isAccessibilitySize ? .top : .center, spacing: 11) {
            if item.start != nil || item.date != nil { when }
            if type.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 3) { main; side(leading: true) }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // A long name leaves no room for the value, so it moves below.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 11) { main.frame(minWidth: 130, idealWidth: 130, maxWidth: .infinity, alignment: .leading); side(leading: false) }
                    VStack(alignment: .leading, spacing: 3) { main; side(leading: true) }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if linked {
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).quietWords()
                    .opacity(item.link?.address == nil ? 0 : 1).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, cardInset).padding(.vertical, 7)
        .frame(minHeight: Self.minimum)
        .background(fill)
        .contentShape(.rect)
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine)
    }

    private var fill: AnyShapeStyle {
        if current { return AnyShapeStyle(.tint.opacity(place == .call ? 0.3 : 0.14)) }
        return hovered && item.link?.address != nil ? AnyShapeStyle(.quaternary.opacity(0.6)) : AnyShapeStyle(.clear)
    }

    private var when: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let start = item.start {
                Text(verbatim: clock.time(start)).fontWeight(.semibold).quiet(past)
                if let end = item.end { Text(verbatim: clock.time(end)).font(.footnote).quietWords() }
            } else {
                Text("All day").font(.footnote.weight(.semibold)).quiet(past)
            }
        }
        .monospacedDigit().lineLimit(1).fixedSize().frame(minWidth: timeWidth, alignment: .leading)
    }
    private var main: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: item.title).fontWeight(past ? .regular : .semibold).quiet(past)
            if let detail = item.detail { Text(verbatim: detail).font(.subheadline).quietWords() }
            if let site = item.link?.foreignSite { Text(verbatim: site).font(.footnote).linkWords() }
        }
        .multilineTextAlignment(.leading)
    }
    @ViewBuilder private func side(leading: Bool) -> some View {
        let value = clock.text(item.value)
        if value != nil || item.badge != nil || current {
            VStack(alignment: leading ? .leading : .trailing, spacing: 0) {
                if let value {
                    if let tone = item.badge?.tone { Text(verbatim: value).toned(tone) } else { Text(verbatim: value) }
                }
                if let badge = item.badge { Text(verbatim: badge.text).font(value == nil ? .subheadline : .footnote).toned(badge.tone) }
                if current { Text("Now").linkWords() }
            }
            .font(.subheadline).fontWeight(.semibold).monospacedDigit().fixedSize()
        }
    }
}

private extension View {
    @ViewBuilder func quiet(_ on: Bool) -> some View { if on { quietWords() } else { self } }
}

struct WidgetFacts: View {
    let facts: [WidgetFact]
    /// The values start at one line, as long ones do in an approval.
    var column = false
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(facts.enumerated(), id: \.offset) { index, fact in
                if index > 0 { Divider() }
                let stacked = VStack(alignment: .leading, spacing: 2) { label(fact); Text(verbatim: fact.text) }
                Group {
                    if !column {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) { label(fact); Spacer(minLength: 0); Text(verbatim: fact.text) }
                            stacked
                        }
                    } else if type.isAccessibilitySize {
                        // Large text gets the whole line, so an address breaks as late as possible.
                        stacked
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                label(fact).fixedSize().frame(minWidth: 72, alignment: .leading)
                                Text(verbatim: fact.text).frame(minWidth: 180, idealWidth: 180, maxWidth: .infinity, alignment: .leading)
                            }
                            stacked
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .textSelection(.enabled)
    }
    private func label(_ fact: WidgetFact) -> some View { Text(verbatim: fact.label).font(.subheadline).quietWords() }
}
