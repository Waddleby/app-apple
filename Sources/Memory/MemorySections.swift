import SwiftUI

struct Memory: View {
    @Environment(Model.self) private var model
    @State private var draft: MemoryDraft?

    var body: some View {
        WorkList { MemorySections(draft: $draft) }
            .sheet(item: $draft) { draft in
                if let chat = model.server { MemoryEditor(chat: chat, draft: draft) }
            }
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .navigationTitle("Memory & Skills").inlineTitle()
    }
}

struct MemorySections: View {
    @Environment(Model.self) private var model
    @Binding var draft: MemoryDraft?
    var canEdit = true

    var body: some View {
        if let chat = model.server {
            ServerMemory(chat: chat, canEdit: canEdit, draft: $draft).id(chat.account.id)
        } else {
            NotConnected(hint: "Connect to a server to see memories and skills.")
        }
    }
}
