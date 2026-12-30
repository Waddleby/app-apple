import SwiftUI

struct Chat: View {
    @Environment(Model.self) private var model
    let server: ServerChat
    @State private var researchDetail: ScheduleLink?
    @State private var showingResearch = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sharesDisplay) private var sharesDisplay
    @Environment(\.coveredHeight) private var coveredHeight
    private var title: String? { model.topic?.title }

    #if os(iOS)
    @State private var header = HeaderCenters()

    /// The system's bottom bars reach into the space around the home indicator. Line up with them, like
    /// the field in Messages. Above a keyboard there is no such space.
    private func composerGap(_ inset: CGFloat) -> CGFloat {
        (15...60).contains(inset) ? 25 - inset : 10
    }
    #endif

    var body: some View {
        let links = server.activeResearch(in: server.selectedTopicID)
        GeometryReader { proxy in
            // Only a fold down the middle moves the conversation. Across a propped display it keeps
            // the full height, because scrolling already brings any line clear of the fold.
            let side = proxy.displayRegion
            let region = side.width < proxy.size.width ? side : CGRect(origin: .zero, size: proxy.size)
            #if os(iOS)
            // Reserve room for the 260 pt call bar, both navigation buttons and their margins.
            let divided = region.width < proxy.size.width || region.height < proxy.size.height
            let callFitsToolbar = region.width >= 400 && !divided
            #endif
            let saved = server.mode == nil && server.selectedTopicID == nil ? server.saved : nil
            // The conversation starts underneath as if there were no saved messages, so they can't disturb it. What it
            // would show before the server answers, the calls that only this device has, is in the saved view too.
            ServerTimeline(chat: server).id(model.key)
            .opacity(saved == nil ? 1 : 0).accessibilityHidden(saved != nil)
            .overlay { if let saved { SavedMessages(chat: server, rows: saved.rows.map(\.message)) } }
            .contentMargins(.bottom, coveredHeight, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .safeAreaBar(edge: .top, spacing: 0) {
                #if os(macOS)
                if model.call.started != nil {
                    VStack(spacing: 0) {
                        // The bar floats in the toolbar. Only the line of a question reaches down here.
                        if CompactCallBar.asked(model) != nil { Color.clear.frame(height: 40) }
                        if model.selectedTopic != model.call.topicID {
                            ConversationTitle(topic: title, floating: true).padding(.bottom, 6)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                #else
                if model.call.started != nil {
                    VStack(spacing: 8) {
                        if !callFitsToolbar { CompactCallBar() }
                        if model.selectedTopic != model.call.topicID { FloatingName(topic: title) }
                    }
                    .padding(.bottom, 6)
                } else {
                    VStack(spacing: -4) {
                        if sharesDisplay && proxy.size.height > 500 {
                            HeaderPicture(size: 38)
                        }
                        FloatingName(topic: title)
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midX } action: { header.name = $0 }
                    }
                    .padding(.top, divided ? 2 : -6).padding(.bottom, 5)
                    .frame(maxWidth: .infinity)
                }
                #endif
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                // The item's sheet carries the message field. A second one underneath would confuse VoiceOver.
                if model.canCompose && coveredHeight == 0 {
                    VStack(alignment: .leading, spacing: 0) {
                        NeedHint(chat: server).frame(maxWidth: .infinity)
                        WaitingAgents(chat: server)
                        SavedNotice(chat: server)
                        CallProblem(chat: server)
                        #if os(iOS)
                        CallAsk(topic: server.selectedTopicID).padding(.bottom, 8)
                        #endif
                        MessageComposer(server: server)
                    }
                    #if os(macOS)
                    .padding(.horizontal, 10).padding(.bottom, 10)
                    #else
                    .chatColumn().padding(.bottom, composerGap(proxy.safeAreaInsets.bottom))
                    #endif
                }
            }
            .frame(width: region.width, height: region.height)
            .offset(x: region.minX, y: region.minY)
            #if os(macOS)
            // A call has the place of the picture and the name. It opens downwards over the conversation.
            .overlay(alignment: .top) {
                if model.call.started != nil {
                    CompactCallBar()
                        // Without the sidebar, the window's own buttons are at the left. A narrow window gives up
                        // the middle before the bar gets shorter.
                        .padding(.leading, model.columns == .detailOnly ? 184 : 10)
                        .padding(.trailing, model.columns == .detailOnly ? min(184, max(10, proxy.size.width - 624)) : 10)
                        .padding(.top, max(4, (proxy.safeAreaInsets.top - 44) / 2))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .ignoresSafeArea(edges: .top)
                }
            }
            #endif
            #if os(iOS)
            .modifier(ConversationToolbar(insideTopic: title != nil, divided: divided || sharesDisplay, header: header))
            .toolbar {
                if model.call.started != nil && callFitsToolbar {
                    ToolbarItem(placement: .principal) { CompactCallBar() }
                        .sharedBackgroundVisibility(.hidden)
                }
            }
            #endif
        }
        // Keep the sheet alive when the status button becomes a delivered reply.
        .onChange(of: links.isEmpty) { _, empty in
            if empty { showingResearch = false }
        }
        .sheet(item: $researchDetail) { ResearchDetail(chat: server, link: $0) }
        .inlineTitle()
        .toolbar {
            if !model.sideControls { research }
            if title == nil && model.call.started == nil && model.canCompose {
                ToolbarItem(placement: .primaryAction) {
                    CallButton()
                        .disabled(model.call.dictation.active || server.mode == nil)
                        .help("Start a call with the microphone on. Uses OpenAI credits.")
                }
            }
            // Last in the column at the side, so Call stays put as research comes and goes.
            if model.sideControls { research }
        }
        #if os(macOS)
            .background(Color(nsColor: .textBackgroundColor).ignoresSafeArea())
            .navigationTitle(title ?? model.name)
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
        #if os(iOS)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        #else
            .toolbar {
                if model.call.started == nil {
                    ToolbarItem(placement: .principal) { ConversationTitle(topic: title) }
                }
            }
        #endif
    }

    @ToolbarContentBuilder private var research: some ToolbarContent {
        let links = server.activeResearch(in: server.selectedTopicID)
        let running = links.count { $0.outcome == "running" }
        if !links.isEmpty && model.call.started == nil {
            ToolbarItem(placement: .primaryAction) {
                // A title and a symbol, so the system can place it with the other controls at the side.
                Button("Research", systemImage: running > 0 ? "circle.dotted" : "clock") { showingResearch.toggle() }
                .symbolEffect(.rotate, options: .repeating, isActive: running > 0 && !reduceMotion)
                .badge(running)
                .accessibilityLabel(running > 0 ? "Research, \(running) in progress" : "Research scheduled")
                .help("View active research")
                .popover(isPresented: $showingResearch) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Research").font(.headline).accessibilityAddTraits(.isHeader)
                            ForEach(links, id: \.researchKey) { link in
                                ResearchRow(chat: server, link: link, showTopic: title == nil) {
                                    showingResearch = false
                                    researchDetail = link
                                }
                                if link != links.last { Divider() }
                            }
                        }
                        .padding(16)
                    }
                    .frame(idealWidth: 358, maxWidth: 400, idealHeight: 360, maxHeight: 480)
                    .scrollBounceBehavior(.basedOnSize)
                    .presentationCompactAdaptation(.popover)
                }
            }
        }
    }
}

/// The newest messages from last time, to read only. The conversation replaces all of it once the server has answered.
private struct SavedMessages: View {
    let chat: ServerChat
    let rows: [ServerMessage]
    @Environment(Model.self) private var model

    var body: some View {
        let calls = model.callHistory.localCalls(in: chat, among: rows)
        ScrollView {
            LazyVStack(spacing: 0) {
                LocalCalls(chat: chat, calls: calls[0])
                ForEach(rows.enumerated(), id: \.element.seq) { index, row in
                    let previous = index > 0 ? rows[index - 1] : nil, next = index + 1 < rows.count ? rows[index + 1] : nil
                    let starts = row.startsGroup(after: previous), tail = next?.author != row.author || next?.startsGroup(after: row) != false
                    VStack(spacing: 0) {
                        if starts { MessageDivider(date: row.createdAt).padding(.top, previous == nil ? 4 : 18).padding(.bottom, 6) }
                        Group {
                            if row.author == .owner {
                                OwnerBubble(text: row.body, tail: tail)
                                    .frame(maxWidth: 810, alignment: .trailing)
                                    .padding(.leading, 32).frame(maxWidth: .infinity, alignment: .trailing)
                            } else {
                                DocumentBody(source: row.body, inChat: true).fixedSize(horizontal: false, vertical: true)
                                    .accessibilityElement(children: .contain).accessibilityLabel(model.name)
                                    .assistantBubble(tail: tail).assistantBubblePosition()
                            }
                        }
                        .padding(.top, starts ? 0 : previous?.author == row.author ? 3 : 8)
                        .chatColumn()
                        LocalCalls(chat: chat, calls: calls[row.seq])
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.top, for: .alignment)
    }
}

/// Says that the conversation is from last time. It stays until the server has answered.
private struct SavedNotice: View {
    let chat: ServerChat
    var body: some View {
        if chat.mode == nil, chat.selectedTopicID == nil, let saved = chat.saved {
            let date = saved.date.formatted(.relative(presentation: .named))
            Group {
                switch chat.readProblem {
                case nil: Label("Saved \(date). Updating…", systemImage: "clock.arrow.circlepath")
                case .outdated: Label("Saved \(date), so newer messages are missing.", systemImage: "clock.arrow.circlepath")
                default: Label("Offline. Saved \(date), so newer messages are missing.", systemImage: "wifi.slash")
                }
            }
            .font(.footnote).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14).padding(.vertical, 7).glassEffect(in: .capsule)
            .frame(maxWidth: .infinity).padding(.bottom, 7)
        }
    }
}

struct OwnerBubble: View {
    let text: String
    var tail = true
    var pictures: [ChipText.Picture] = []
    var chat: ServerChat?
    var body: some View {
        ChipText(text: text, pictures: pictures, chat: chat).padding(.horizontal, 12).padding(.vertical, 7)
            .accessibilityLabel("You, \(text)").foregroundStyle(.white)
            .background(Color.blue, in: BubbleShape(outgoing: true, tail: tail))
            .alignmentGuide(.bubbleCenter) { $0[VerticalAlignment.center] }
    }
}

#if os(iOS)
    /// The toolbar can reach under the controls at the side of an open iPhone Duo, so its middle isn't always
    /// the middle of the conversation. The picture follows the name. Only the picture reads this, because
    /// laying out the whole conversation again would move it away from the newest message.
    @Observable private final class HeaderCenters {
        var name: CGFloat?
        var toolbar: CGFloat?
        var shift: CGFloat {
            guard let name, let toolbar else { return 0 }
            return name - toolbar
        }
    }

    private struct AlignedWithName: ViewModifier {
        let header: HeaderCenters
        func body(content: Content) -> some View {
            content.offset(x: header.shift)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midX } action: { header.toolbar = $0 }
        }
    }

    private struct ConversationToolbar: ViewModifier {
        @Environment(Model.self) private var model
        let insideTopic: Bool
        let divided: Bool
        let header: HeaderCenters

        func body(content: Content) -> some View {
            content.toolbar {
                if insideTopic && divided {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Topic Details", systemImage: "info.circle") { model.openOverview() }
                            .accessibilityIdentifier("Topic Overview")
                    }
                }
                if model.call.started == nil && !divided {
                    ToolbarItem(placement: .principal) {
                        Button {
                            if insideTopic { model.openOverview() } else { model.sheet = .profile }
                        } label: {
                            HeaderPicture(size: 40)
                                .offset(y: 4)
                                .frame(width: 44, height: 44)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHidden(true)
                        .modifier(AlignedWithName(header: header))
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
        }
    }
#endif

// Keep a reading column or a set of controls together on one side of a fold.
extension GeometryProxy {
    var displayRegion: CGRect {
        let bounds = CGRect(origin: .zero, size: size)
        #if os(iOS)
            guard let fold = reservedRegions(kind: .division).first?.frame,
                  fold.intersects(bounds) else { return bounds }
            let vertical = fold.height > fold.width
            let first = bounds.divided(atDistance: vertical ? fold.minX : fold.minY,
                                       from: vertical ? .minXEdge : .minYEdge).slice
            let second = bounds.divided(atDistance: vertical ? fold.maxX : fold.maxY,
                                        from: vertical ? .minXEdge : .minYEdge).remainder
            if vertical { return first.width >= second.width ? first : second }
            return second.height >= first.height ? second : first
        #else
            return bounds
        #endif
    }
}

extension View {
    @ViewBuilder func withinDisplayRegion() -> some View {
        #if os(iOS)
        GeometryReader { proxy in
            let region = proxy.displayRegion
            self.frame(width: region.width, height: region.height)
                .offset(x: region.minX, y: region.minY)
        }
        #else
        self
        #endif
    }
}
