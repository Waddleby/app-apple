#if os(macOS)
import SwiftUI

/// The list, the conversation and the pane beside it.
struct MacColumns: View {
    let server: ServerChat
    @Environment(Model.self) private var model
    @State private var profileSection = AssistantInspector.SectionName.tasks
    @State private var inspectorPath = NavigationPath()

    var body: some View {
        @Bindable var model = model
        NavigationSplitView(columnVisibility: Binding { model.columns } set: { model.showColumns($0) }) {
            TopicList()
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: 250, ideal: 280, max: 380)
        } detail: {
            NavigationStack { Chat(server: server).id(model.key) }
                .navigationSplitViewColumnWidth(min: 340, ideal: 520)
            .toolbar {
                if model.columns == .detailOnly {
                    ToolbarItem(placement: .navigation) {
                        Button("Show Sidebar", systemImage: "sidebar.left") { model.showColumns(.all) }
                            .help("Show Sidebar")
                    }
                }
            }
        }
        .inspector(isPresented: Binding { model.showsPane } set: { shown in
            // Dragging the divider can close the pane. The split view also reports its own finished
            // closes here, late, when something else may already be open. Those don't count.
            if !shown && NSEvent.pressedMouseButtons != 0 { model.inspector = false }
        }) {
            let path = model.pane == .hub ? $model.hubPath : $inspectorPath
            ZStack {
                // What For You covers stays alive, so a document keeps its version and its place.
                if let covered = model.coveredPane { coveredPage(covered) }
                if model.hub != nil {
                    NavigationStack(path: $model.hubPath) {
                        HubPages(server: server)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.panel.ignoresSafeArea())
                    }
                }
            }
            .environment(\.inPane, true)
            .toolbar { paneButtons(path) }
            .inspectorColumnWidth(min: 320, ideal: model.narrow || model.pane == .details || model.pane == .advanced ? 370 : 430, max: 620)
        }
        .onChange(of: model.coveredPane) { inspectorPath = NavigationPath(); profileSection = .tasks }
        .onChange(of: model.key) { inspectorPath = NavigationPath(); profileSection = .tasks }
        // Answered requests keep their place until For You closes.
        .onChange(of: model.hub == nil) { if model.hub == nil { server.inbox = InboxSession() } }
        // No minimum width here. The split view gives it to the chat alone, and then the
        // window grows each time the sidebar comes back.
        .frame(minHeight: 600)
        .onGeometryChange(for: Bool.self) { $0.size.width < 1040 } action: { model.narrow = $0 }
        .onChange(of: [model.narrow, model.inspector], initial: true) { withAnimation(.snappy) { model.fitColumns() } }
        .focusedSceneValue(\.waddlebyWorkspace, true)
    }

    private func coveredPage(_ covered: Model.Pane) -> some View {
        NavigationStack(path: $inspectorPath) {
            Group {
                switch covered {
                case .item:
                    if let item = model.beside { BesideView(chat: server, item: item, place: .beside) }
                case .details:
                    if model.topic != nil { TopicDetails() } else { AssistantInspector(section: $profileSection) }
                case .advanced:
                    Inspector()
                case .hub:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.panel.ignoresSafeArea())
            .navigationDestination(for: TaskRoute.self) { task in
                WorkPage(chat: server, id: task.id).paneDestination()
            }
            .navigationDestination(for: DocumentRoute.self) { DocumentPage(chat: server, route: $0) }
            .navigationDestination(for: MemoryPage.self) { page in
                page.destination(chat: server, canEdit: model.showingDetails).paneDestination()
            }
        }
        .id(covered == .details ? .item(model.key) : covered)
        .disabled(model.hub != nil)
        .accessibilityHidden(model.hub != nil)
    }

    @ToolbarContentBuilder private func paneButtons(_ path: Binding<NavigationPath>) -> some ToolbarContent {
        if model.inspector {
            // First, because a page adds its own buttons after it. On an inner page it goes
            // back instead, as on iPhone.
            ToolbarItem(placement: .primaryAction) {
                if path.wrappedValue.isEmpty {
                    Button("Close", systemImage: "xmark") { model.closePane() }.help("Close")
                } else {
                    Button("Back", systemImage: "chevron.backward") {
                        if !path.wrappedValue.isEmpty { path.wrappedValue.removeLast() }
                    }
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Back")
                }
            }
            ToolbarSpacer(.flexible, placement: .primaryAction)
            if path.wrappedValue.isEmpty && model.pane == .details {
                if let topic = server.workspace?.topics.first(where: { $0.id == server.selectedTopicID }) {
                    ToolbarItem(placement: .primaryAction) { TopicOptions(chat: server, topic: topic) }
                } else {
                    ToolbarItem(placement: .primaryAction) {
                        Button { model.sheet = .personalize } label: {
                            Text("Edit").padding(.horizontal, 6)
                        }
                        .disabled(model.readOnly)
                        .help("Edit \(model.name)")
                    }
                }
            }
        }
    }
}
#endif
