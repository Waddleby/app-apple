import SwiftUI

struct TopicList: View {
    @Environment(Model.self) private var model
    @State private var editing: Topic?
    @State private var name = ""
    @State private var naming = false
    @Environment(\.dynamicTypeSize) private var type
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
    #endif
    @State private var search = ""
    @State private var filter = TopicFilter.all
    private var editsDisabled: Bool { model.readOnly || model.server?.changingWork == true }

    private enum TopicFilter: String, CaseIterable {
        case all = "All Topics"
        case unread = "Unread"
        case needsYou = "Needs You"
        case pinned = "Pinned"
        case archived = "Archived"

        var symbol: String {
            switch self {
            case .all: "bubble.left.and.bubble.right"
            case .unread: "envelope.badge"
            case .needsYou: "hand.raised"
            case .pinned: "pin"
            case .archived: "archivebox"
            }
        }

        var emptyMessage: String {
            switch self {
            case .all: "No active topics"
            case .unread: "No unread topics"
            case .needsYou: "No topics need your attention"
            case .pinned: "No pinned topics"
            case .archived: "No archived topics"
            }
        }

        func includes(_ topic: Topic, searching: Bool) -> Bool {
            if topic.done { return self == .archived || (self == .all && searching) }
            return switch self {
            case .all: true
            case .unread: topic.flag == "Unread" || topic.flag == "New"
            case .needsYou: topic.flag == "Needs you"
            case .pinned: topic.pinned
            case .archived: false
            }
        }
    }

    #if os(macOS)
    @State private var pointedID: UUID?
    #endif
    @FocusState private var searching: Bool
    private enum Row: Hashable {
        case chat
        case topic(UUID)
    }

    private var selection: Binding<Row?> {
        Binding {
            return model.topic.map { .topic($0.id) } ?? .chat
        } set: { row in
            switch row {
            case .chat: model.select(.chat)
            case .topic(let id): model.select(.chat, topic: id)
            case nil: break
            }
        }
    }

    /// Something a conversation holds, so people can find it without remembering where it was.
    private struct FoundItem: Identifiable {
        let item: BesideItem
        let title, symbol, topicID: String
        let date: Date?
        var id: String { item.id }
    }

    private var foundItems: [FoundItem] {
        guard let work = model.server?.workspace else { return [] }
        let documents = (work.documents ?? []).map {
            FoundItem(item: .document($0), title: $0.title, symbol: "doc.text", topicID: $0.topicId, date: $0.saved)
        }
        let lists = (work.shortlists ?? []).map {
            FoundItem(item: .shortlist($0.id), title: $0.title, symbol: "list.bullet.rectangle", topicID: $0.topicId, date: nil)
        }
        return (documents + lists).filter { $0.title.localizedStandardContains(search) }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    private func found(_ result: FoundItem) -> some View {
        Button {
            model.open(conversation: result.topicID)
            model.openBeside(result.item)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: result.title).foregroundStyle(.primary)
                    Text([model.server?.topicTitle(result.topicID), result.date?.formatted(date: .abbreviated, time: .omitted)]
                        .compactMap { $0 }.joined(separator: ", "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: result.symbol).foregroundStyle(.tint) }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens it beside its conversation")
    }

    /// The words a row shows under its name, so search finds what people can see.
    private func preview(_ topic: Topic) -> String {
        let id = topic.id.uuidString.lowercased()
        return [model.server?.waitingPrompt(in: id), model.server?.latest(in: id)?.body].compactMap { $0 }.joined(separator: "\n")
    }
    private var matches: [Topic] {
        model.visibleTopics.filter {
            filter.includes($0, searching: !search.isEmpty) && (search.isEmpty || $0.title.localizedStandardContains(search)
                || $0.note.localizedStandardContains(search) || preview($0).localizedStandardContains(search))
        }
    }
    private var findsMain: Bool { !search.isEmpty && filter == .all && model.name.localizedStandardContains(search) }

    private func openFirst() {
        guard !search.isEmpty else { return }
        if findsMain { model.select(.chat); return }
        let found = matches
        let first = found.first { $0.pinned && !$0.done } ?? found.first { !$0.done } ?? found.first
        if let first { model.select(.chat, topic: first.id) }
    }

    private var topicList: some View {
        let matches = matches
        let pinned = matches.filter { $0.pinned && !$0.done }
        let active = matches.filter { !$0.pinned && !$0.done }
        let archived = matches.filter(\.done)
        let items = search.isEmpty ? [] : foundItems
        // Bubbles over the pins need width. At accessibility sizes every conversation is a row.
        let showsPins = search.isEmpty && filter == .all && !type.isAccessibilitySize
        return List(selection: listSelection) {
            if showsPins { pins(pinned) } else if search.isEmpty || findsMain { mainConversation }
            if model.server?.readProblem != nil {
                Label(model.server?.workspace == nil ? "Topics unavailable" : "Topics may be out of date",
                      systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if model.server?.mode == nil {
                ProgressView("Loading topics")
            }
            if !showsPins { rows(pinned) }
            rows(active)
            if !archived.isEmpty { Section("Archived") { rows(archived) } }
            if !items.isEmpty { Section("Documents and Lists") { ForEach(items) { found($0) } } }
            if matches.isEmpty && items.isEmpty && !findsMain && (filter != .all || !search.isEmpty || !model.visibleTopics.isEmpty) && (!model.readOnly || model.server?.workspace != nil) {
                Section {
                    if search.isEmpty {
                        Text(filter.emptyMessage).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if filter == .all {
                        ContentUnavailableView.search(text: search)
                    } else {
                        Text("No results in \(filter.rawValue)").foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if filter != .all {
                        Button(search.isEmpty ? "Show All Topics" : "Search All Topics") {
                            filter = .all
                        }.buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    private var searchableTopics: some View {
        #if os(macOS)
            // Keep filtered results separate so AppKit never reinserts rows while the list resizes.
            topicList.id(search.isEmpty)
                .listStyle(.sidebar)
                .searchable(text: $search, placement: .sidebar, prompt: "Search")
                .searchFocused($searching)
                .onSubmit(of: .search, openFirst)
                .onChange(of: searching) { if !searching && search.isEmpty { model.endSearch() } }
                .onChange(of: model.searchRequest) { if model.searchRequest != nil { searching = true } }
        #else
            Group {
                if width == .compact { topicList.listStyle(.plain) } else { topicList.listStyle(.sidebar) }
            }
            .searchable(text: $search, prompt: "Search")
            .onSubmit(of: .search, openFirst)
            .navigationTitle("Chats")
            // Beside a conversation, the conversation already shows the call.
            .safeAreaBar(edge: .bottom) { if model.compactWidth { CallDock() } }
        #endif
    }

    var body: some View {
        searchableTopics
            .toolbar {
                #if os(macOS)
                    // Hide these, never remove them. Removing one while the sidebar closes crashes AppKit.
                    ToolbarSpacer(.flexible, placement: .primaryAction)
                    ToolbarItem(placement: .primaryAction) {
                        Button("For You", systemImage: "tray") { showsForYou ? model.closePane() : model.select(.forYou) }
                            .badge(model.server?.inboxCount ?? 0)
                            .help(showsForYou ? "Close For You" : "Show For You")
                    }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("Filter Topics", selection: $filter) {
                            ForEach(TopicFilter.allCases, id: \.self) { choice in
                                Label(choice.rawValue, systemImage: choice.symbol).tag(choice)
                            }
                        }.labelsHidden().pickerStyle(.inline)
                    } label: {
                        Label("Filter Topics", systemImage: filter == .all
                              ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .menuIndicator(.hidden)
                    .accessibilityValue(filter.rawValue)
                    .help("Filter Topics: \(filter.rawValue)")
                }
                #if os(macOS)
                // Without the sidebar these would take the room of the conversation's name.
                .hidden(model.columns == .detailOnly)
                #endif
                #if os(iOS)
                    if !model.sideControls {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Settings", systemImage: "gearshape") { model.select(.settings) }
                        }
                        .visibilityPriority(.low)
                        ToolbarItem(placement: .primaryAction) {
                            Button("For You", systemImage: "tray") { model.select(.forYou) }
                                .badge(model.server?.inboxCount ?? 0)
                        }
                        .visibilityPriority(.high)
                    }
                    DefaultToolbarItem(kind: .search, placement: .bottomBar)
                #endif
            }
            .alert("Rename Topic", isPresented: $naming) {
                TextField("Topic name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") { save() }.disabled(
                    editsDisabled || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
    }
    private var listSelection: Binding<Row?>? {
        #if os(macOS)
            selection
        #else
            nil
        #endif
    }
    @ViewBuilder private func selectable<Content: View>(
        _ row: Row, @ViewBuilder content: () -> Content
    ) -> some View {
        #if os(macOS)
            content().tag(row)
        #else
            Button {
                selection.wrappedValue = row
            } label: {
                content()
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selection.wrappedValue == row ? .isSelected : [])
        #endif
    }

    private var mainConversation: some View {
        let selected = model.topic == nil
        return selectable(.chat) {
            HStack(spacing: 12) {
                Companion(
                    palette: model.plumage, custom: model.photo, state: model.displayedState,
                    size: 44, frozen: model.readOnly)
                Text(model.name).font(.headline).lineLimit(type.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                #if os(iOS)
                    if selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
                #endif
            }
            .padding(.vertical, 3)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("MainConversation")
        .accessibilityLabel("\(model.name), main chat")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func pins(_ topics: [Topic]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .bottom), count: pinColumns(topics.count + 1)), spacing: 8) {
            pin(nil)
            ForEach(topics) { pin($0) }
        }
        #if os(iOS)
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 12, trailing: 12))
        #else
        .padding(.bottom, 8)
        .selectionDisabled()
        // A Mac list has one menu per row, and all pins are in one. Show the menu of the pin under the pointer.
        .contextMenu { if let pointed, !model.readOnly { options(pointed) } }
        #endif
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    /// A Mac sidebar fits two bubbles in a row. Four pins make a square, more make three columns.
    private func pinColumns(_ count: Int) -> Int {
        #if os(macOS)
        count == 1 ? 1 : count == 2 || count == 4 ? 2 : 3
        #else
        min(count, 3)
        #endif
    }

    private func pin(_ topic: Topic?) -> some View {
        let content = PinnedConversation(topic: topic, name: topic?.title ?? model.name,
                                         prompt: model.server?.waitingPrompt(in: topic?.id.uuidString.lowercased()),
                                         selected: showsSelection && model.selectedTopic == topic?.id)
        let open = { model.select(.chat, topic: topic?.id) }
        return Group {
            #if os(iOS)
            // A list row has room for one context menu, and all pins share a row. A menu button has its own.
            if let topic, !model.readOnly {
                Menu { options(topic) } label: { content.accessibilityHidden(true) } primaryAction: { open() }
                    .menuStyle(.button).menuIndicator(.hidden)
            } else {
                Button(action: open) { content.accessibilityHidden(true) }
            }
            #else
            Button(action: open) { content.accessibilityHidden(true) }
                .onHover { if $0 { pointedID = topic?.id } }
            #endif
        }
        .buttonStyle(.plain)
        .accessibilityLabel(content.spoken)
        .accessibilityAddTraits(content.selected ? .isSelected : [])
        .accessibilityIdentifier(topic == nil ? "MainConversation" : "")
        .accessibilityActions { if let topic, !model.readOnly { options(topic) } }
    }

    #if os(macOS)
    private var pointed: Topic? { model.visibleTopics.first { $0.id == pointedID } }
    private var showsForYou: Bool { model.inspector && model.hub == .forYou && model.hubPath.isEmpty }
    #endif
    private var showsSelection: Bool {
        #if os(macOS)
        true
        #else
        width != .compact
        #endif
    }

    func rows(_ topics: [Topic]) -> some View {
        ForEach(topics) { topic in
            selectable(.topic(topic.id)) {
                let id = topic.id.uuidString.lowercased()
                ConversationRow(topic: topic, latest: model.server?.latest(in: id), prompt: model.server?.waitingPrompt(in: id))
            }
            #if os(iOS)
            .listRowBackground(width != .compact && model.selectedTopic == topic.id ? Color(uiColor: .systemGray5) : nil)
            #endif
            .accessibilityHint("Opens topic")
            .contextMenu {
                if !model.readOnly {
                    options(topic)
                    if let block = model.archiveBlock(topic) { Text(block) }
                }
            }
            .accessibilityActions { if !model.readOnly { options(topic) } }
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                if !model.readOnly && !topic.done { pinButton(topic) }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !model.readOnly {
                    doneButton(topic)
                }
            }
        }
    }
    @ViewBuilder func options(_ topic: Topic) -> some View {
        if !topic.done { pinButton(topic) }
        Button("Rename", systemImage: "pencil") { edit(topic) }
            .disabled(editsDisabled)
        doneButton(topic)
    }
    func pinButton(_ topic: Topic) -> some View {
        Button(topic.pinned ? "Unpin" : "Pin", systemImage: topic.pinned ? "pin.slash" : "pin") {
            if let server = model.server {
                Task { await server.perform(topic.pinned ? "unpin" : "pin", target: topic.id.uuidString.lowercased(), rev: topic.revision) }
            }
        }.tint(.blue).disabled(editsDisabled)
    }
    func doneButton(_ topic: Topic) -> some View {
        Button(
            topic.done ? "Unarchive" : "Archive",
            systemImage: topic.done ? "arrow.uturn.backward" : "archivebox"
        ) {
            model.done(topic.id, !topic.done)
        }.tint(.indigo).disabled(editsDisabled || model.archiveBlock(topic) != nil)
    }
    func edit(_ topic: Topic) {
        editing = topic
        name = topic.title
        naming = true
    }
    func save() {
        guard !model.readOnly, let server = model.server, let editing else { return }
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        Task { await server.perform("update_topic", target: editing.id.uuidString.lowercased(), rev: editing.revision, title: title) }
    }
}
