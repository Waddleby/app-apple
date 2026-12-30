import SwiftUI

struct InvestigationProgress: View {
    let chat: ServerChat
    let group: Investigation
    @State private var showing = false

    @State private var expanded = false
    @State private var parts: [PrivateReview] = []
    @State private var unavailable = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button { expanded.toggle() } label: {
                ReviewStatus(group: group, paused: chat.reviewsPaused, expanded: expanded)
                    #if os(iOS)
                    .frame(minHeight: 44)
                    #else
                    .padding(.vertical, 3)
                    #endif
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityHint(expanded ? "Hide findings" : "Show findings")
            if expanded {
                if group.state == "collecting" {
                    ProgressView(value: Double(group.finished + group.missing), total: Double(max(1,group.total)))
                        .accessibilityLabel("Reviews settled")
                    if let running = group.running, running > 0 {
                        Text("\(running) running").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if unavailable {
                    Text("Reviews unavailable").foregroundStyle(.secondary)
                } else if parts.isEmpty {
                    ProgressView().controlSize(.small).accessibilityLabel("Loading reviews")
                }
                ForEach(parts) { item in
                    if let finding = item.finding, !finding.isEmpty {
                        DisclosureGroup {
                            DocumentBody(source: finding, inChat: true).textSelection(.enabled)
                        } label: {
                            Label {
                                Text(verbatim: item.name)
                            } icon: { item.reviewSymbol.accessibilityHidden(true) }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: item.name)
                                Text(item.reviewStatus).font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: { item.reviewSymbol.accessibilityHidden(true) }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                }
                AdaptiveRow(spacing: 16, stacked: 8) {
                    Button("Review details…") { showing = true }
                    if let anchor = group.summary, group.topicId == (chat.selectedTopicID ?? chat.account.chatId) {
                        Button("Go to summary") { chat.messageTarget = anchor }
                    }
                }
                .buttonStyle(.borderless)
                #if os(iOS)
                .controlSize(.large)
                #endif
            }
        }
        .frame(maxWidth: expanded ? 380 : nil, alignment: .leading)
        .task(id: expanded ? chat.workspace?.version : nil) {
            guard expanded else { parts = []; unavailable = false; return }
            do {
                let latest = try await chat.api.reviewParts(group.messageId)
                guard !Task.isCancelled else { return }
                unavailable = false
                parts = latest
            } catch {
                if !Task.isCancelled { unavailable = true; parts = [] }
            }
        }
        .sheet(isPresented: $showing) { ReviewDetails(chat: chat, message: group.messageId) }
    }
}

/// Actions at both ends of a line. Touch gets larger ones.
private struct ReviewActions<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        AdaptivePair(spacing: 16, stacked: 8) { leading } trailing: { trailing }
            .fixedSize(horizontal: false, vertical: true)
            #if os(iOS)
            .controlSize(.large)
            #endif
    }
}

private struct ReviewStatus: View {
    let group: Investigation
    let paused: Bool
    var expanded: Bool? = nil

    private var complete: Bool { group.finished == group.total }
    private var settled: Bool { group.finished + group.missing == group.total }

    private var count: String {
        if group.finished == 0 && group.missing == 0 { return "\(group.total) reviews" }
        if complete { return "\(group.total) reviews complete" }
        if group.missing > 0 { return "\(group.finished) of \(group.total) complete · \(group.missing) unavailable" }
        return "\(group.finished) of \(group.total) reviews complete"
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if expanded != nil {
                Group {
                    if group.state == "failed" || group.missing > 0 {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                    } else if complete {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Image(systemName: "magnifyingglass").foregroundStyle(.tint)
                    }
                }
                .accessibilityHidden(true)
            }
            if group.state == "collecting" && !paused {
                TimelineView(.everyMinute) { tick in
                    if tick.date < group.returnAt {
                        if Calendar.current.isDate(group.returnAt, inSameDayAs: tick.date) {
                            label("Summary at \(group.returnAt.formatted(date: .omitted, time: .shortened))")
                        } else {
                            label("Summary \(group.returnAt.dayAndTime)")
                        }
                    } else {
                        label(settled ? "Awaiting summary" : "In progress")
                    }
                }
            } else {
                switch group.state {
                case "completed": label(nil)
                case "failed": label("Summary failed")
                case "running": label("Combining findings…")
                default: label(paused ? "Paused" : "Summary queued")
                }
            }
            if let expanded {
                Image(systemName: expanded ? "chevron.down" : "chevron.forward")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
        #if os(macOS)
        .font(.callout)
        #else
        .font(.footnote)
        #endif
        .monospacedDigit()
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func label(_ timing: String?) -> some View {
        let title = Text(count).fontWeight(.medium)
        if let timing {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    title
                    Text("·").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(timing).foregroundStyle(.secondary)
                }.fixedSize()
                VStack(alignment: .leading, spacing: 2) {
                    title
                    Text(timing).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        } else { title }
    }
}

struct ReviewDetails: View {
    let chat: ServerChat
    let message: String
    @State private var parts: [PrivateReview] = []
    @State private var failed = false
    @State private var direction = ""
    @State private var cancelling = false
    @State private var drafts = [String: String]()
    @State private var stopping: PrivateReview?
    @State private var expanded: String?
    @State private var attempt = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var group: Investigation? {
        chat.workspace?.investigations?.first { $0.messageId == message }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            #if os(macOS)
            Text("Private reviews").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            #endif
            if let id = group?.topicId {
                Text(verbatim: chat.topicTitle(id)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var header: some View {
        if let group {
            let status = ReviewStatus(group: group, paused: chat.reviewsPaused)
            AdaptivePair(spacing: 20, stacked: 6) { heading } trailing: { status }
        } else { heading }
    }

    var body: some View {
        ProjectSheet(title: "Private reviews", width: 680, preferredHeight: group?.total == 4 ? 510 : 410, resizable: true) { scroll in
            VStack(alignment: .leading, spacing: 0) {
                header.fixedSize(horizontal: false, vertical: true).padding(.bottom, 16)
                if let issue = chat.readProblem {
                    Label(issue.localizedDescription, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 12)
                }
                if let group, group.state == "collecting", let rev = group.rev {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Instructions for all active reviews", text: $direction, axis: .vertical)
                            .softField().lineLimit(1...4)
                        if direction.unicodeScalars.count > 512 {
                            Text("Use up to 512 characters.").font(.footnote).foregroundStyle(.secondary)
                        }
                        ReviewActions {
                            Button("Send to all") {
                                let text = direction
                                Task {
                                    if await chat.perform("steer_reviews", target: message, rev: rev, answer: text) != nil,
                                       text == direction { direction = "" }
                                }
                            }.disabled(direction.trimmed.isEmpty ||
                                       direction.unicodeScalars.count > 512 || group.missing == group.total)
                        } trailing: {
                            Button("Cancel all…", role: .destructive) { cancelling = true }
                        }
                    }
                    .disabled(chat.locked)
                    .padding(.bottom, 12)
                    .confirmationDialog("Cancel all reviews and discard their private findings?", isPresented: $cancelling, titleVisibility: .visible) {
                        Button("Cancel all reviews", role: .destructive) {
                            Task { await chat.perform("cancel_reviews", target: message, rev: rev) }
                        }
                    }
                }
                if failed {
                    ContentUnavailableView {
                        Label("Reviews unavailable", systemImage: "exclamationmark.circle")
                    } actions: {
                        Button("Refresh") { attempt += 1 }
                    }
                } else if parts.isEmpty {
                    ProgressView("Loading reviews…").frame(maxWidth: .infinity).padding()
                }
                ForEach(parts) { item in
                    Divider()
                    ReviewRow(chat: chat, item: item, expanded: expanded == item.id,
                              draft: Binding(get: { drafts[item.id] ?? "" }, set: { drafts[item.id] = $0 }),
                              stopping: $stopping) {
                        let next = expanded == item.id ? nil : item.id
                        withAnimation(reduceMotion ? nil : .snappy, completionCriteria: .removed) {
                            expanded = next
                        } completion: {
                            if expanded == item.id { scroll.scrollTo(item.id, anchor: .top) }
                        }
                    }
                    .id(item.id)
                }
                if let problem = chat.workProblem {
                    Text(problem.localizedDescription).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                }
            }
        } actions: { EmptyView() }
        .task(id: [chat.workspace?.version ?? 0, attempt]) {
            failed = false
            do {
                let latest = try await chat.api.reviewParts(message)
                guard !Task.isCancelled else { return }
                parts = latest
            } catch {
                if !Task.isCancelled { parts = []; failed = true }
            }
        }
        .confirmationDialog("Exclude this review from the summary?", isPresented: $stopping.isPresent(), titleVisibility: .visible, presenting: stopping) { item in
            Button("Exclude review", role: .destructive) {
                Task { await chat.perform("cancel_review_part", target: item.id, rev: item.rev) }
            }
        }
    }
}

private extension PrivateReview {
    var reviewStatus: String {
        switch state {
        case "done": finding?.isEmpty == false ? "Completed" : "Finding unavailable"
        case "queued": prioritized == true ? "Queued · Priority" : "Queued"
        case "running": "Reviewing…"
        case "cancelled": "Excluded from summary"
        case "failed": "Review failed"
        default: state.capitalized
        }
    }

    @ViewBuilder var reviewSymbol: some View {
        switch state {
        case "done": Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case "queued": Image(systemName: "clock").foregroundStyle(.secondary)
        case "failed": Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
        case "cancelled": Image(systemName: "minus.circle").foregroundStyle(.secondary)
        default: Image(systemName: "magnifyingglass").foregroundStyle(.tint)
        }
    }
}

private struct ReviewRow: View {
    let chat: ServerChat
    let item: PrivateReview
    let expanded: Bool
    @Binding var draft: String
    @Binding var stopping: PrivateReview?
    let toggle: () -> Void
    @State private var editing = false
    @FocusState private var focused: Bool

    private var finding: String? {
        guard item.state == "done", let value = item.finding, !value.isEmpty else { return nil }
        return value
    }

    private func preview(_ body: String) -> Text {
        let line = body.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnly)
        guard var text = try? AttributedString(markdown: line, options: options) else { return Text(verbatim: line) }
        text.link = nil
        return Text(text)
    }

    private var canRetry: Bool {
        item.retryable == true
    }

    private var canExpand: Bool {
        item.editable || canRetry || finding != nil || !draft.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let heading =
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    item.reviewSymbol.frame(minWidth: 16).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: item.name).fontWeight(.medium).lineLimit(expanded || !canExpand ? nil : 2)
                        if let finding {
                            if !expanded {
                                preview(finding)
                                    .foregroundStyle(.secondary).lineLimit(2)
                            }
                        } else {
                            Text(item.reviewStatus).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    if canExpand {
                        Image(systemName: expanded ? "chevron.down" : "chevron.forward")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                }
                #if os(iOS)
                .frame(minHeight: 44)
                #endif
                .multilineTextAlignment(.leading).contentShape(.rect)
            if canExpand {
                Button(action: toggle) { heading }
                    .buttonStyle(.plain)
                    .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                    .accessibilityHint(expanded ? "Collapse review" : "Show full review")
            } else {
                heading.accessibilityElement(children: .combine)
            }
            if expanded && canExpand {
                VStack(alignment: .leading, spacing: 12) {
                    if let finding {
                        DocumentBody(source: finding, inChat: true)
                            .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        if let sources = item.sources, !sources.isEmpty {
                            Label("Saved notes · \(sources.joined(separator: ", "))", systemImage: "book")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if canRetry {
                        Button("Retry review", systemImage: "arrow.clockwise") {
                            Task { await chat.perform("retry_review_part", target: item.id, rev: item.rev) }
                        }.disabled(chat.locked)
                    }
                    if item.editable {
                        controls.disabled(chat.locked)
                    } else if !draft.isEmpty {
                        Text("Unsent correction").font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: draft).textSelection(.enabled)
                    }
                }
                #if os(macOS)
                .padding(.leading, 26)
                #endif
            }
        }
        .padding(.vertical, 15)
    }

    @ViewBuilder private var controls: some View {
        if editing {
            TextField("What should this review reconsider?", text: $draft, axis: .vertical)
                .lineLimit(2...5).softField().focused($focused)
                .onAppear { focused = true }
            let text = draft.trimmed
            let valid = text.unicodeScalars.count <= 512 && !text.unicodeScalars.contains { $0.properties.generalCategory == .control }
            if !valid { Text("Use a single line of up to 512 characters.").font(.caption).foregroundStyle(.secondary) }
            ReviewActions {
                Button("Back") { editing = false }
            } trailing: {
                Button("Send correction") {
                    Task {
                        if await chat.perform("steer_review_part", target: item.id, rev: item.rev, answer: text) != nil,
                           draft.trimmed == text {
                            draft = ""
                            editing = false
                        }
                    }
                }.buttonStyle(.borderedProminent).disabled(text.isEmpty || !valid)
            }
        } else {
            ReviewActions {
                Button(draft.isEmpty ? "Add correction" : "Resume correction", systemImage: "pencil") { editing = true }
            } trailing: {
                Menu("Review actions", systemImage: "ellipsis.circle") {
                    if item.state == "queued" {
                        Button(item.prioritized == true ? "Reset priority" : "Prioritize", systemImage: "arrow.up") {
                            Task {
                                await chat.perform(item.prioritized == true ? "reset_review_priority" : "prioritize_review_part",
                                                   target: item.id, rev: item.rev)
                            }
                        }
                    }
                    Button("Exclude from summary…", systemImage: "minus.circle", role: .destructive) { stopping = item }
                }
                .labelStyle(.iconOnly)
                #if os(macOS)
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                #endif
            }
        }
    }
}
