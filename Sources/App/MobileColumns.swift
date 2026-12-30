#if os(iOS)
import SwiftUI

/// The list and the conversation. Everything else is a sheet or a cover.
struct MobileColumns: View {
    let server: ServerChat
    @Environment(Model.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @State private var wide = false
    /// Held wide, an open iPhone Duo keeps its controls at the right edge, in reach of the thumb. Held
    /// tall it has no such edge, and a bar at the bottom would push the message field up.
    private var sideControls: Bool {
        UIDevice.current.userInterfaceIdiom == .phone && width == .regular && height == .regular && wide
    }

    var body: some View {
        @Bindable var model = model
        // As in Messages, the list stays next to the conversation and can only be resized. The system
        // hides it while the app is in the background and reports that here, so don't keep it. Only an
        // item that needs the room hides the list, and closing the item brings it back.
        NavigationSplitView(columnVisibility: Binding { model.columns } set: { wanted in
            if model.beside != nil { model.columns = wanted }
        }, preferredCompactColumn: $model.compactColumn) {
            TopicList()
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 420)
        } detail: {
            NavigationStack { ConversationScreen(server: server) }
        }
        .navigationSplitViewStyle(.balanced)
        // The whole display. The conversation gets narrow next to a wide list, and short above a keyboard.
        .background {
            Color.clear
                .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { wide = $0 }
                .ignoresSafeArea()
        }
        .onChange(of: sideControls, initial: true) { model.sideControls = sideControls }
        .sheet(isPresented: $model.hub.isPresent()) { HubSheet(server: server) }
        .onChange(of: model.call.expanded) { if model.call.expanded { model.hub = nil } }
        .fullScreenCover(isPresented: Binding {
            model.call.expanded && !model.callSharesDisplay
        } set: { shown in
            if !shown && !model.callSharesDisplay { model.call.expanded = false }
        }) { MobileCallView() }
        .sheet(isPresented: $model.showingAdvanced) {
            NavigationStack {
                Inspector().toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { model.showingAdvanced = false }
                    }
                }
            }
        }
    }
}
#endif
