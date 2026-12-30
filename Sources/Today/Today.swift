import SwiftUI

struct DayPlanButton: View {
    let chat: ServerChat
    let plan: DayPlan?
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            if let plan {
                PlanSummary(plan: plan)
            } else {
                Label("Open today’s plan", systemImage: "calendar.day.timeline.left")
                    .foregroundStyle(.tint).font(.callout)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .rowTapTarget()
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("View priorities, open tasks or change their order")
        .sheet(isPresented: $showing) { TodayView(chat: chat, initial: plan) }
    }
}

private extension DayPlan.Item {
    var needsAction: Bool {
        group == "needs" && kind != "calendar" && kind != "schedule"
    }

    var planNote: String {
        [project, when].compactMap { $0?.nonEmpty }.joined(separator: " · ")
    }
}

private struct PlanSummary: View {
    let plan: DayPlan
    @Environment(\.dynamicTypeSize) private var typeSize

    private var summary: String {
        let count = plan.items.count
        let needs = plan.items.count { $0.needsAction }
        let total = count == 1 ? "1 item" : "\(count) items"
        if needs == 0 { return total }
        return needs == count ? "\(total) to review" : "\(needs) to review, \(total) total"
    }

    var body: some View {
        let title = Text("Today’s plan").font(.title3.weight(.semibold))
        let date = Text(plan.ends.addingTimeInterval(-1), format: .dateTime.month(.abbreviated).day())
            .environment(\.timeZone, TimeZone(identifier: plan.zone) ?? .current)
            .font(.subheadline).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    AdaptivePair(alignment: .firstTextBaseline, spacing: 10, stacked: 4) { title } trailing: { date }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.forward").font(.caption.weight(.medium))
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }
                Text(summary).font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
            if let first = plan.items.first(where: { $0.group == "first" }) {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Do first").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                    Text(verbatim: first.title).font(.body.weight(.medium))
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                    if !first.planNote.isEmpty {
                        Text(verbatim: first.planNote).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: .rect(cornerRadius: 16, style: .continuous))
        .contentShape(.rect(cornerRadius: 16))
    }
}

extension EnvironmentValues {
    @Entry var dismissDayPlan: DismissAction?
}

private struct TodayView: View {
    let chat: ServerChat
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @State private var plan: DayPlan?
    @State private var selectedTask: String?
    @State private var failed = false
    @State private var reload = 0
    @State private var changed = false

    init(chat: ServerChat, initial: DayPlan?) {
        self.chat = chat
        _plan = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Group {
                if failed {
                    ContentUnavailableView {
                        Label("Plan unavailable", systemImage: "calendar.badge.exclamationmark")
                    } description: {
                        if let problem = chat.readProblem { Text(problem.localizedDescription) }
                    } actions: {
                        Button("Try Again") { reload += 1 }
                    }
                } else if let plan {
                    if plan.items.isEmpty && plan.focus == nil && !DayPlanFocus.hasContent(plan) {
                        ContentUnavailableView("You’re caught up", systemImage: "checkmark.circle")
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 20) {
                                if let problem = chat.readProblem {
                                    Label(problem.localizedDescription, systemImage: "exclamationmark.triangle")
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if changed {
                                    Label("Couldn’t move that task. Check the latest plan and try again.", systemImage: "exclamationmark.circle")
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if let focus = plan.focus {
                                    ProjectRow(title: focus.title, note: "Suggested focus · " + focus.detail, icon: "scope")
                                }
                                section("Needs you", "needs", plan)
                                section("On the calendar", "timed", plan)
                                section("Do first", "first", plan)
                                section("With \(model.name)", "pip", plan)
                                section("Can wait", "later", plan)
                                DayPlanFocus(chat: chat, plan: plan) { reload += 1 }
                                Text("Priorities reset at midnight.")
                                    .font(.callout).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(20)
                            .frame(maxWidth: 720, alignment: .leading)
                            .frame(maxWidth: .infinity)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .background(Color.panel.ignoresSafeArea())
                    }
                } else {
                    ProgressView("Loading today’s plan…")
                }
            }
            .navigationTitle("Today’s plan").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .navigationDestination(item: $selectedTask) { id in
                ServerTaskDetail(chat: chat, id: id)
            }
        }
        .environment(\.dismissDayPlan, dismiss)
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 640, maxWidth: .infinity,
               minHeight: 400, idealHeight: 660, maxHeight: .infinity)
        .presentationSizing(.fitted)
        #else
        .withinDisplayRegion()
        #endif
        .task(id: [chat.workspace?.version ?? 0, reload, chat.readProblem == nil ? 1 : 0]) {
            do {
                let next = try await chat.api.today()
                try Task.checkCancellation()
                plan = next
                failed = false
                if next.ends > .now {
                    try await Task.sleep(for: .seconds(max(1, next.ends.timeIntervalSinceNow)))
                    reload += 1
                }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ group: String, _ plan: DayPlan) -> some View {
        let rows = plan.items.filter { item in
            let timed = item.group == "needs" && !item.needsAction
            return timed ? group == "timed" : item.group == group
        }
        if !rows.isEmpty {
            ProjectSection(title, note: rows.count.formatted()) {
                ForEach(rows, id: \.key) { item in
                    planItem(item, day: plan.day)
                }
            }
        }
    }

    private var rowLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    @ViewBuilder private func planItem(_ item: DayPlan.Item, day: String) -> some View {
        if item.kind == "commitment", let promise = chat.workspace?.commitments?.first(where: { $0.id == item.id }) {
            rowLayout {
                CommitmentButton(chat: chat, item: promise)
                SnoozeMenu(chat: chat, kind: item.kind, target: item.id)
                    .accessibilityLabel("Snooze \(item.title)")
            }
        } else if item.kind == "decision", chat.openPrompts.contains(where: { $0.id == item.id }) {
            // Everything that waits is in For You, where cards keep their place.
            Button {
                dismiss()
                model.select(.forYou)
            } label: {
                ProjectRow(title: item.title, note: "Answer in For You", icon: "tray")
            }.buttonStyle(.plain)
        } else if item.kind == "schedule", let schedule = chat.workspace?.schedules?.first(where: { $0.id == item.id }) {
            ScheduleButton(chat: chat, link: schedule.link, showTopic: true)
        } else if item.kind == "calendar" {
            HStack {
                Label {
                    Text(verbatim: item.title).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "calendar").foregroundStyle(.secondary)
                }
                #if os(macOS)
                Spacer(minLength: 8)
                Button("Take notes") {
                    if model.meetingNotes.phase == .idle { model.meetingNotes.title = item.title }
                    openWindow(id: "meeting-notes")
                }.buttonStyle(.borderless)
                #endif
            }
            .frame(minHeight: ProjectRow.minimumHeight)
        } else {
            VStack(alignment: .leading, spacing: 7) {
                row(item, day: day)
                if let starter = item.starter {
                    Label("Prepared for you", systemImage: "pencil.and.list.clipboard")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    Text(verbatim: starter).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true).padding(.bottom, 6)
                }
            }
        }
    }

    private func row(_ item: DayPlan.Item, day: String) -> some View {
        rowLayout {
            Button {
                if item.kind == "task" {
                    selectedTask = item.id
                } else {
                    dismiss()
                    model.open(conversation: item.topicId)
                }
            } label: {
                ProjectRow(title: item.title, note: item.planNote, icon: item.group == "pip" ? "clock" : "checklist",
                           showsDisclosure: item.moves?.isEmpty != false)
                    .contentShape(.rect)
            }.buttonStyle(.plain)
            .accessibilityHint(item.kind == "task" ? "Open task details" : "Open conversation")
            if item.kind == "task" && item.needsAction {
                SnoozeMenu(chat: chat, kind: item.kind, target: item.id)
                    .accessibilityLabel("Snooze \(item.title)")
            }
            if let moves = item.moves, let rev = item.rev, !moves.isEmpty {
                Menu {
                    ForEach(moves, id: \.self) { move in
                        Button {
                            Task {
                                changed = await chat.perform("prioritize_today", target: item.id, rev: rev,
                                                             status: move, day: day) == nil
                                reload += 1
                            }
                        } label: {
                            switch move {
                            case "first": Label("Move to top", systemImage: "arrow.up.to.line")
                            case "later": Label("Move to later", systemImage: "clock")
                            case "undo": Label("Undo last move", systemImage: "arrow.uturn.backward")
                            default: Label("Reset priority", systemImage: "arrow.counterclockwise")
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .frame(minWidth: ProjectRow.minimumHeight, minHeight: ProjectRow.minimumHeight)
                        .contentShape(.rect)
                }
                #if os(macOS)
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                #endif
                .fixedSize()
                .accessibilityLabel("Change priority for \(item.title)")
                .help("Change priority for today")
                .disabled(chat.locked)
            }
        }
    }
}

/// The original task or approval stays actionable in its conversation.
/// Only the attention surfaces and pending notification are deferred.
struct SnoozeMenu: View {
    let chat: ServerChat
    let kind: String
    let target: String
    @State private var failed = false

    var body: some View {
        Menu {
            Button("In 1 hour") { snooze(until: Date.now.addingTimeInterval(3600)) }
            Button("In 3 hours") { snooze(until: Date.now.addingTimeInterval(10800)) }
            Button("Tomorrow at 9 AM") { morning(inDays: 1) }
            Button("In a week at 9 AM") { morning(inDays: 7) }
            Divider()
            Text("Deadlines and approval windows stay the same.")
        } label: {
            Image(systemName: "clock")
                .frame(minWidth: ProjectRow.minimumHeight, minHeight: ProjectRow.minimumHeight)
                .contentShape(.rect)
                .accessibilityLabel("Snooze")
        }
        #if os(macOS)
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .fixedSize()
        #else
        .buttonStyle(.borderless)
        .fixedSize(horizontal: true, vertical: false)
        #endif
        .help("Snooze in For You and today’s plan")
        .disabled(chat.locked)
        .alert("Couldn’t snooze this item", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Refresh and try again.")
        }
    }

    private func morning(inDays days: Int) {
        let calendar = Calendar.current
        guard let day = calendar.date(byAdding: .day, value: days, to: .now),
              let date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) else { return }
        snooze(until: date)
    }

    private func snooze(until: Date) {
        let version = chat.workspace?.version
        Task {
            failed = await chat.perform("snooze", target: target, rev: version, status: kind, at: until) == nil
        }
    }
}
