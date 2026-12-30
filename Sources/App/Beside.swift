import SwiftUI

/// The one thing beside a conversation. Each conversation keeps its own, so switching topics
/// and coming back finds it still open.
enum BesideItem: Equatable {
    case shortlist(String)
    case scenario(String)
    case monitor(String)
    case work(String)
    case prompt(String)
    case document(SavedDocument)
    case research(ScheduleLink)

    var id: String {
        switch self {
        case .shortlist(let id), .scenario(let id), .monitor(let id), .work(let id), .prompt(let id): id
        case .document(let item): item.id
        case .research(let link): link.id
        }
    }
}

/// Where a detail view is shown. Only the conversation uses the last two.
enum DetailPlace {
    case sheet
    /// A pane next to the conversation, on an open iPhone Duo, iPad or Mac.
    case beside
    /// A sheet over the conversation that carries its message field.
    case overChat
}

struct BesideView: View {
    let chat: ServerChat
    let item: BesideItem
    let place: DetailPlace

    var body: some View {
        Group {
            switch item {
            case .shortlist(let id): ShortlistDetail(chat: chat, id: id, place: place)
            case .scenario(let id): ScenarioDetail(chat: chat, id: id, place: place)
            case .monitor(let id): MonitorDetail(chat: chat, id: id, place: place)
            case .work(let id): WorkPage(chat: chat, id: id, place: place)
            case .prompt(let id): PromptPage(chat: chat, id: id, place: place)
            case .document(let document): DocumentReader(chat: chat, item: document, place: place)
            case .research(let link): ResearchDetail(chat: chat, link: link, place: place)
            }
        }
        .id(item.id)
    }
}

/// Outlines the message whose item is open beside the chat.
struct BesideOutline: ViewModifier {
    @Environment(Model.self) private var model
    let id: String
    let enabled: Bool
    var radius: CGFloat = 14

    func body(content: Content) -> some View {
        #if os(macOS)
        let open = enabled && model.pane == .item(id)
        #else
        let open = enabled && model.beside?.id == id
        #endif
        content
            .overlay {
                if open { RoundedRectangle(cornerRadius: radius).strokeBorder(.tint, lineWidth: 2).allowsHitTesting(false) }
            }
            .accessibilityAddTraits(open ? .isSelected : [])
    }
}

extension EnvironmentValues {
    /// True while an item takes part of the display. The conversation then keeps its picture on its
    /// own side, because the middle of the toolbar is where an open device folds.
    @Entry var sharesDisplay = false
    /// How much of the conversation an item's sheet covers. New messages stay above it.
    @Entry var coveredHeight: CGFloat = 0
    /// True while an item's sheet hides the conversation, and the call controls above it.
    @Entry var hidesConversation = false
}

extension ServerChat {
    /// The message an item came from.
    func source(of item: BesideItem) -> MessageAnchor? {
        let id: String? = switch item {
        case .shortlist(let id): workspace?.shortlists?.first { $0.id == id }?.messageId
        case .scenario(let id): workspace?.scenarios?.first { $0.id == id }?.messageId
        case .work(let id): workspace?.work?.first { $0.id == id }?.messageId
        case .prompt(let id): prompt(id).flatMap(message(of:))?.id
        case .document(let item): visibleMessages.last { $0.documents?.contains { $0.id == item.id } == true }?.id
        case .research(let link): visibleMessages.last { $0.scheduleLinks?.contains { $0.id == link.id } == true }?.id
        case .monitor(let id): visibleMessages.last { $0.scheduleLinks?.contains { $0.id == id } == true }?.id
        }
        return visibleMessages.first { $0.id == id }.map { MessageAnchor(id: $0.id, seq: $0.seq) }
    }
}

#if os(iOS)
private struct OpaqueSheet: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.presentationBackground(Color.panel) } else { content } }
}

/// The conversation, and what it is about when something is open.
struct ConversationScreen: View {
    let server: ServerChat
    @Environment(Model.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    @State private var tall = false
    @State private var roomy = false
    @State private var detent = PresentationDetent.fraction(0.62)
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var covered: CGFloat = 0

    private var compact: Bool { width == .compact }
    /// Whether an item is a job with a website.
    private func pages(_ item: BesideItem?) -> Bool { if case .work(let id) = item { server.browserJob(id) != nil } else { false } }

    var body: some View {
        // With the list out there is only room for two columns, so the item waits.
        let item = compact || !(roomy || model.columns == .detailOnly) ? nil : model.beside
        Group {
            if tall, let item {
                // The item goes on top, so the message field and keyboard stay at the bottom.
                let calling = model.call.expanded && model.callSharesDisplay
                ArrangementView {
                    VStack(spacing: 0) {
                        if calling { CallCaptions() }
                        panel(item)
                    }
                } secondary: {
                    if calling { CallPane(controlsOnly: true) } else { chat.environment(\.sharesDisplay, true) }
                }
                    .arrangementViewStyle(.split)
            } else {
                // With no axis to split, only the conversation shows. Keeping the same container
                // keeps its scroll position when an item opens or closes.
                ArrangementView { chat.environment(\.sharesDisplay, item != nil) } secondary: { if let item { panel(item) } }
                    .arrangementViewStyle(.split.axes(item == nil ? Axis.Set() : .horizontal))
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.height > $0.size.width } action: { tall = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 760 } action: { roomy = $0 }
        .toolbar {
            if model.sideControls {
                ToolbarItem(placement: .bottomBar) {
                    Button("Settings", systemImage: "gearshape") { model.select(.settings) }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("For You", systemImage: "tray") { model.select(.forYou) }
                        .badge(server.inboxCount)
                }
            }
            if model.call.expanded && model.callSharesDisplay {
                CallToolbar()
                ToolbarSpacer(.fixed, placement: .cancellationAction)
            }
            if item != nil {
                // Over the item it closes: at the end when the item is beside the chat, at the start when it is above.
                ToolbarItem(placement: tall ? .topBarLeading : .topBarTrailing) {
                    Button("Close item", systemImage: "xmark") { model.closeBeside() }
                }
                ToolbarSpacer(.fixed, placement: tall ? .topBarLeading : .topBarTrailing)
            }
        }
        .sheet(isPresented: sheet) {
            if let item = model.beside {
                BesideView(chat: server, item: item, place: .overChat)
                    .environment(\.hidesConversation, detent == .large)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { covered = $0 }
                    .presentationDetents([.fraction(0.62), .large], selection: $detent)
                    .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.62)))
                    .presentationContentInteraction(.scrolls)
                    // A website behind glass makes the words above it hard to read.
                    .modifier(OpaqueSheet(on: pages(item)))
            }
        }
        .onChange(of: model.beside?.id) {
            // An approval is about what it says, so it gets the whole height. A page needs it when words are very large.
            if case .prompt = model.beside { detent = .large } else { detent = textSize.isAccessibilitySize && pages(model.beside) ? .large : .fraction(0.62) }
            if compact, let item = model.beside { server.messageTarget = server.source(of: item) }
        }
        // After sending, make room to see the message and its reply above the item.
        .onChange(of: server.sending) {
            guard compact, server.sending, model.beside != nil else { return }
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            detent = .fraction(0.62)
        }
        // Close the item, so the sheet doesn’t open again when the person returns to the conversation.
        .onChange(of: model.compactColumn) { if model.compactColumn == .sidebar { closeUnlessUnfolding() } }
        .onChange(of: compact, initial: true) {
            model.compactWidth = compact
            // Opening the device keeps the item. It moves from over the conversation to beside it.
            guard !compact, model.beside != nil else { return }
            model.columns = .detailOnly
            // The system brings the list back once a full-screen call has made way for the item.
            guard model.call.expanded else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                if !model.compactWidth && model.beside != nil && model.call.expanded { model.columns = .detailOnly }
            }
        }
    }

    @ViewBuilder private var chat: some View {
        if model.call.expanded && model.callSharesDisplay {
            CallPane()
        } else {
            Chat(server: server).id(model.key)
                // At full height there is nothing left to keep clear, so hold the last useful value.
                .environment(\.coveredHeight, sheet.wrappedValue ? min(covered, 560) : 0)
        }
    }

    private func panel(_ item: BesideItem) -> some View {
        BesideView(chat: server, item: item, place: .beside)
            .background(Color(uiColor: .systemGroupedBackground))
            .clipShape(.rect(cornerRadius: 28, style: .continuous))
            .padding(8)
    }

    /// The item belongs to the conversation, so its sheet leaves with it.
    private var sheet: Binding<Bool> {
        Binding {
            compact && model.compactColumn == .detail && model.beside != nil && !coveredByOther
        } set: { shown in
            if !shown && !coveredByOther { closeUnlessUnfolding() }
        }
    }

    /// Only one of these can be up at a time. The item returns when the other one closes.
    private var coveredByOther: Bool { model.sheet != nil || model.hub != nil || model.call.expanded }

    /// The system also dismisses the sheet and changes columns while the device opens, before the
    /// new width arrives. Wait for it, so only a person can close an item.
    private func closeUnlessUnfolding() {
        let item = model.beside?.id
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            if model.compactWidth && model.beside?.id == item { model.closeBeside() }
        }
    }
}

/// For You, Tasks, Activity and Artifacts cover every conversation, so they open over the list.
struct HubSheet: View {
    let server: ServerChat
    @Environment(Model.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if model.hub == .settings {
                NavigationStack { Preferences().safeAreaBar(edge: .bottom) { CallDock() }.toolbar { close } }
            } else {
                NavigationStack(path: $model.hubPath) { HubPages(server: server).toolbar { close } }
            }
        }
        .presentationPlacement(.center)
        .onDisappear { model.hubPath = NavigationPath(); server.inbox = InboxSession() }
    }

    private var close: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") { model.hub = nil }
        }
    }
}
#endif

/// The pages that cover every conversation, under one switch.
struct HubPages: View {
    let server: ServerChat
    @Environment(Model.self) private var model

    var body: some View {
        Group {
            switch model.hub {
            case .tasks: ServerTasks(chat: server)
            case .activity: History()
            case .artifacts: ArtifactLibrary(chat: server)
            default: ForYouView()
            }
        }
        .safeAreaBar(edge: .top) {
            VStack(spacing: 0) {
                PageTabs("Show", selection: Binding { model.hub ?? .forYou } set: { model.hub = $0 }, [
                    (.forYou, "For You"), (.tasks, "Tasks"), (.activity, "Activity"), (.artifacts, "Artifacts")
                ])
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
        #if os(iOS)
        .safeAreaBar(edge: .bottom) { CallDock() }
        #endif
        .inlineTitle()
        .navigationDestination(for: TaskRoute.self) { task in
            #if os(macOS)
            WorkPage(chat: server, id: task.id).paneDestination()
            #else
            WorkPage(chat: server, id: task.id)
            #endif
        }
        .navigationDestination(for: PromptRoute.self) { PromptPage(chat: server, id: $0.id).paneDestination() }
        #if os(macOS)
        .navigationDestination(for: DocumentRoute.self) { DocumentPage(chat: server, route: $0) }
        #endif
        .navigationDestination(for: AppsRoute.self) { _ in LinkedAppsView(chat: server).paneDestination() }
        .navigationDestination(for: TravelRoute.self) { _ in PlacesAndTravel(chat: server).paneDestination() }
    }
}

#if os(macOS)
/// A document opened from a list in the pane. Back returns to the list.
struct DocumentPage: View {
    let chat: ServerChat
    let route: DocumentRoute
    var body: some View {
        let item = chat.workspace?.documents?.first { $0.id == route.id }
            ?? SavedDocument(id: route.id, topicId: route.topic, title: "Document", body: nil)
        DocumentReader(chat: chat, item: item, place: .beside)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.panel.ignoresSafeArea())
            .paneDestination()
    }
}
#endif
