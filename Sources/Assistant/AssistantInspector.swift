import SwiftUI

struct InspectorCard: ViewModifier {
    func body(content: Content) -> some View {
        content.background(Color.card, in: .rect(cornerRadius: 16, style: .continuous))
    }
}

#if os(macOS)
struct ConversationHeader<Tab: CaseIterable & Hashable & RawRepresentable>: View where Tab.RawValue == String {
    let title: String
    @Binding var selection: Tab
    var badge: Tab?
    @Environment(Model.self) private var model
    var body: some View {
        VStack(spacing: 0) {
            HeaderPicture(size: 64)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(model.stateName)
            Text(verbatim: title)
                .font(.title.bold()).multilineTextAlignment(.center)
                .lineLimit(2).padding(.horizontal, 16)
                .help(title).accessibilityAddTraits(.isHeader)
            Color.clear.frame(height: 12)
            PageTabs("Details", selection: $selection, badge: badge, Tab.allCases.map { ($0, $0.rawValue) })
            .padding(.horizontal, 8)
        }
        .padding(.top, 13).padding(.bottom, 14)
    }
}

struct AssistantInspector: View {
    @Environment(Model.self) private var model
    @Binding var section: SectionName

    enum SectionName: String, CaseIterable {
        case tasks = "Tasks", media = "Media", documents = "Documents", memory = "Memory"
    }
    @State private var details = false

    var body: some View {
        VStack(spacing: 0) {
            ConversationHeader(title: model.name, selection: $section)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let chat = model.server, let ws = chat.workspace {
                        let id = chat.account.chatId
                        let files = (ws.files ?? []).filter { $0.topicId == id }
                        switch section {
                        case .tasks:
                            RunningAndScheduled(chat: chat, workspace: ws, topicID: id)
                            let tasks = ws.tasks.filter { $0.topicId == id && !$0.closed }
                            if !tasks.isEmpty {
                                ProjectSection("Open tasks") {
                                    ForEach(tasks) { task in
                                        NavigationLink(value: TaskRoute(id: task.id)) {
                                            ProjectRow(title: task.title, note: task.status, icon: "checklist")
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                            DisclosureGroup("Notifications", isExpanded: $details) {
                                alerts
                                if model.showAlerts && !model.readOnly { ApprovalStatus() }
                            }
                        case .media:
                            let media = files.filter(\.isMedia)
                            if media.isEmpty { Text("No shared photos or videos").foregroundStyle(.secondary) }
                            ForEach(media) { AttachmentButton(chat: chat, file: $0, inOverview: true) }
                        case .documents:
                            let docs = (ws.documents ?? []).filter { $0.topicId == id }
                            let other = files.filter { !$0.isMedia }
                            if docs.isEmpty && other.isEmpty { Text("No documents or files yet").foregroundStyle(.secondary) }
                            ForEach(docs) { DocumentButton(chat: chat, item: $0, inOverview: true) }
                            ForEach(other) { AttachmentButton(chat: chat, file: $0, inOverview: true) }
                        case .memory:
                            ConversationMemoryPanel(chat: chat, topic: nil, readOnly: model.readOnly)
                            NavigationLink(value: MemoryPage.preferences) {
                                ProjectRow(title: "Manage preferences & skills", note: "", icon: "slider.horizontal.3")
                            }
                            .buttonStyle(.plain).onCard()
                        }
                    } else { Text("Workspace unavailable").foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .bottom], 16)
            }.id(section)
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private var alerts: some View {
        @Bindable var model = model
        return VStack(spacing: 0) {
            Toggle(isOn: $model.showAlerts) {
                Text("Notify when I’m needed")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            Toggle(isOn: $model.quiet) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Quiet hours")
                    if model.quiet { Text(verbatim: model.quietLabel).font(.subheadline).monospacedDigit().foregroundStyle(.secondary) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .overlay(alignment: .top) { Divider() }
        }
        .padding(.horizontal, 16)
        .modifier(InspectorCard())
        .controlSize(.regular)
        .disabled(model.readOnly)
    }
}
#endif
