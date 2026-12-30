import SwiftUI

extension RecordedFacts {
    var symbol: String {
        switch milestone {
        case "arrival": return "airplane.arrival"
        case "departure": return "airplane.departure"
        case "stay": return "bed.double"
        default:
            switch state {
            case "paid", "refunded": return "creditcard"
            case "cancelled": return "xmark.circle"
            case "invoiced": return "doc.text"
            case "confirmed": return "checkmark.seal"
            default: return "doc.text.magnifyingglass"
            }
        }
    }

    /// Keep printed dates and clock times in the source location.
    static func displayTime(_ value: String) -> String {
        let parts = value.split(separator: "T", maxSplits: 1)
        guard let raw = parts.first, let day = ProjectLimits.decodeDay(String(raw)) else { return value }
        let date = day.formatted(date: .abbreviated, time: .omitted)
        return parts.count == 2 ? date + " · " + String(parts[1]) : date
    }

    var interval: String? {
        let values = [start, end].compactMap { $0 }.map(Self.displayTime)
        return values.isEmpty ? nil : values.joined(separator: " – ")
    }
}

struct ProjectTimelineButton: View {
    let chat: ServerChat
    let topicID: String
    @State private var presented = false

    var body: some View {
        let count = chat.workspace?.records?.first { $0.topicId == topicID }
        if let count {
            Button { presented = true } label: {
                ProjectRow(title: "Timeline & Changes",
                           note: count.waiting == 0 ? "Dates, evidence and project history" :
                            "\(count.waiting) awaiting review", icon: "calendar.day.timeline.left", warning: count.waiting > 0)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $presented) {
                ProjectTimeline(chat: chat, topicID: topicID, view: count.waiting > 0 ? .review : .timeline)
            }
        }
    }
}

struct ProjectTimeline: View {
    let chat: ServerChat
    let topicID: String?
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var view: RecordView
    @State private var items: [ProjectRecord] = []
    @State private var selected: ProjectRecord?
    @State private var more: String?
    @State private var loading = true
    @State private var problem = false
    @State private var retry = 0
    @State private var cursor: String?

    init(chat: ServerChat, topicID: String?, view: RecordView) {
        self.chat = chat
        self.topicID = topicID
        _view = State(initialValue: view)
    }

    var body: some View {
        ProjectSheet(title: topicID == nil ? "Updates to Review" : "Timeline & Changes", width: 560, preferredHeight: 395) { _ in
            VStack(alignment: .leading, spacing: 12) {
                if let topicID {
                    Text(verbatim: chat.topicTitle(topicID))
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    ViewThatFits(in: .horizontal) {
                        if !textSize.isAccessibilitySize {
                            PageTabs("Show", selection: $view, [(.timeline, "Timeline"), (.history, "Changes"), (.review, "Review")])
                        }
                        picker.pickerStyle(.menu).controlSize(.large)
                    }
                }
                #if os(macOS)
                if topicID == nil {
                    Text("Updates to Review").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                }
                #endif
                if cursor == nil { loadStatus }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(items) { item in
                            if item.id != items.first?.id { Divider() }
                            Button { selected = item } label: {
                                row(item)
                            }.buttonStyle(.plain)
                        }
                    }
                } else if !loading && !problem {
                    if view == .review {
                        ContentUnavailableView("Nothing to review", systemImage: "checkmark.circle")
                    } else if view == .timeline {
                        ContentUnavailableView("No current entries", systemImage: "calendar",
                                               description: Text("Open Changes to see all updates, including cancellations."))
                    } else {
                        ContentUnavailableView("No changes yet", systemImage: "clock.arrow.circlepath",
                                               description: Text("Share a confirmation or receipt in this chat."))
                    }
                }
                if cursor != nil { loadStatus }
                if !loading && !problem, let more {
                    Button("Show More") { cursor = more }
                        .frame(maxWidth: .infinity)
                        #if os(iOS)
                        .buttonStyle(.bordered).controlSize(.large)
                        #endif
                }
            }
        } actions: { EmptyView() }
        .onChange(of: view) {
            items = []
            cursor = nil
        }
        .onChange(of: chat.workspace?.version) { cursor = nil }
        .task(id: "\(view.rawValue)/\(chat.workspace?.version ?? 0)/\(cursor ?? "")/\(retry)") {
            let anchor = cursor
            loading = true
            problem = false
            do {
                let page = try await chat.api.records(view, topic: topicID, after: anchor)
                try Task.checkCancellation()
                if anchor == nil { items = page.items }
                else {
                    let seen = Set(items.map(\.id))
                    items.append(contentsOf: page.items.filter { !seen.contains($0.id) })
                }
                more = page.next
            } catch {
                guard !Task.isCancelled else { return }
                problem = true
            }
            loading = false
        }
        .sheet(item: $selected) { item in
            RecordDetail(chat: chat, id: item.id)
        }
    }

    private var picker: some View {
        Picker("Show", selection: $view) {
            Text("Timeline").tag(RecordView.timeline)
            Text("Changes").tag(RecordView.history)
            Text("Review").tag(RecordView.review)
        }.labelsHidden()
    }

    private var loadMessage: LocalizedStringKey {
        if cursor != nil {
            return loading ? "Loading more updates…" : "Couldn’t load more updates."
        }
        if items.isEmpty {
            return loading ? "Loading updates…" : "Couldn’t load updates."
        }
        return loading ? "Refreshing updates…" : "Couldn’t refresh. These updates may be out of date."
    }

    @ViewBuilder private var loadStatus: some View {
        if loading {
            ProgressView(loadMessage).controlSize(.small).frame(maxWidth: .infinity)
        } else if problem {
            VStack(spacing: 8) {
                Text(loadMessage).multilineTextAlignment(.center)
                Button("Try Again") { retry += 1 }
                    #if os(iOS)
                    .buttonStyle(.bordered).controlSize(.large)
                    #endif
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func row(_ item: ProjectRecord) -> some View {
        let timeline = view == .timeline
        let info = item.current
        let action = switch item.status {
        case "review": "Needs review"
        case "undone": "Undone"
        case "superseded": "Replaced"
        case "dismissed": "Dismissed"
        default: info.state.capitalized
        }
        let date = item.created.dayAndTime
        let context = topicID == nil ? chat.topicTitle(item.topicId) : info.kind
        return VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: timeline ? (info.interval ?? date) : date)
                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            ProjectRow(title: info.title, note: action + " · " + context, icon: info.symbol,
                       warning: item.status == "review", value: info.total.flatMap { amount in
                            info.currency.map { moneyText(amount, $0) }
                       })
            if item.status == "review", let question = item.question {
                Text(verbatim: question).font(.callout)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .contentShape(.rect)
    }
}
