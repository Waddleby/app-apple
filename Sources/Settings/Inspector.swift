import SwiftUI

struct Inspector: View {
    var body: some View {
        WorkList {
            HistorySections()
            ScheduleSections()
            MemorySections(draft: .constant(nil), canEdit: false).lineLimit(nil)
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .navigationTitle("Inspector")
        .inlineTitle()
    }
}

private struct HistorySections: View {
    @Environment(Model.self) private var model

    var body: some View {
        if let chat = model.server {
            Section {
                Button {
                    model.showingAdvanced = false
                    model.select(.activity)
                } label: {
                    ProjectRow(title: "Open Activity", note: "", icon: "waveform.path.ecg")
                }
                .buttonStyle(.plain)
            }
            ScheduleActivitySection(chat: chat)
        }
    }
}
