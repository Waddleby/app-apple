import SwiftUI

struct ReplySources: View {
    let chat: ServerChat
    let message: ServerMessage
    @Environment(\.dismiss) private var dismiss
    @State private var evidence: ReplyEvidence?
    @State private var readingIndex: Int?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        NavigationStack {
            Group {
                if let evidence, evidence.items.isEmpty {
                    ContentUnavailableView {
                        Label("No sources available", systemImage: "doc.text.magnifyingglass")
                    } description: {
                        if evidence.unavailable > 0 {
                            Text("Pip’s sources changed or are gone.")
                        }
                    }
                } else if let evidence {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            if evidence.unavailable > 0 {
                                Label("Some sources changed or are no longer available.", systemImage: "clock.arrow.circlepath")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            ForEach(evidence.items.indices, id: \.self) { index in
                                VStack(alignment: .leading, spacing: 0) {
                                    if index > 0 { Divider() }
                                    source(evidence.items[index])
                                }
                            }
                        }
                        .scrollTargetLayout()
                        .frame(maxWidth: 620, alignment: .leading)
                        .padding()
                    }
                    .scrollPosition(id: $readingIndex, anchor: .top)
                } else if failed {
                    ContentUnavailableView {
                        Label("Couldn’t load sources", systemImage: "doc.text.magnifyingglass")
                    } actions: {
                        Button("Try Again") { retry += 1 }
                    }
                } else {
                    ProgressView("Checking sources…")
                }
            }
            .navigationTitle("Sources checked")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
            .task(id: [chat.workspace?.version ?? 0, chat.memory(for: message.topicId)?.version ?? 0, retry]) {
                failed = false
                // Keep only the reading position while sources are revalidated.
                let previous = readingIndex
                evidence = nil
                do {
                    let current = try await chat.api.sources(for: message)
                    try Task.checkCancellation()
                    readingIndex = previous.flatMap { current.items.indices.contains($0) ? $0 : nil }
                    evidence = current
                } catch {
                    if !Task.isCancelled { failed = true }
                }
            }
        }
        #if os(macOS)
        .frame(width: 500, height: 420)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }

    private func source(_ item: ReplyEvidence.Source) -> some View {
        let label: String = switch item.kind {
        case "conversation": item.title == "owner" ? "Your message" : "Earlier reply"
        case "documents": "Document"
        case "research": "Research"
        case "recommendations": "Comparison"
        case "alerts": "Notification"
        case "records": "Project record"
        case "topics": "Topic"
        case "project": "Project snapshot"
        case "outcomes": "Tracked outcome"
        case "memory": "Saved memory"
        default: "Decision"
        }
        let conversation = item.kind == "conversation"
        let kind = Text(label)
            .font(conversation ? .headline : .subheadline)
            .foregroundStyle(conversation ? .primary : .secondary)
            .accessibilityAddTraits(conversation ? .isHeader : [])
        let timestamp = Text(item.date, format: .dateTime.day().month().year().hour().minute())
            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        return VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    kind
                    Spacer(minLength: 8)
                    timestamp
                }
                VStack(alignment: .leading, spacing: 2) {
                    kind
                    timestamp
                }
            }
            if !conversation {
                Text(verbatim: item.title).font(.headline).accessibilityAddTraits(.isHeader)
            }
            if ["superseded", "outdated", "dismissed"].contains(item.status) {
                Label("Earlier evidence", systemImage: "clock.arrow.circlepath")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(verbatim: item.excerpt).textSelection(.enabled)
        }
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 8)
    }
}
