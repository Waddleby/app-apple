import SwiftUI

struct BriefPlanRow: View {
    let chat: ServerChat
    let plan: BriefPlan
    @State private var editing = false
    @State private var deleting = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: plan.title).fontWeight(.medium)
                if plan.nextAt == nil {
                    Label("Paused", systemImage: "pause.circle").font(.subheadline.weight(.medium))
                }
                Text(verbatim: timing).font(.subheadline).monospacedDigit()
                Text(verbatim: chat.topicTitle(plan.topicId))
                    .foregroundStyle(.secondary).font(.subheadline)
                if let area = plan.area, !area.isEmpty {
                    Label(areaTitle(area), systemImage: LifeArea(rawValue: area)?.symbol ?? "tag").font(.caption).foregroundStyle(.secondary)
                }
                if let next = plan.nextAt, plan.trigger == "schedule" {
                    Text("Next check \(next.formatted(date: .abbreviated, time: .shortened)) local time")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Menu {
                Button("Edit & Preview…", systemImage: "pencil") { editing = true }
                if plan.nextAt == nil {
                    Button("Resume Brief", systemImage: "play") { change("resume") }
                } else {
                    Button("Pause Brief", systemImage: "pause") { change("pause") }
                }
                Button("Delete Brief…", systemImage: "trash", role: .destructive) { deleting = true }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(minWidth: ProjectRow.minimumHeight, minHeight: ProjectRow.minimumHeight)
                    .contentShape(.rect)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Manage \(plan.title)")
            .disabled(chat.changingWork)
        }
        .sheet(isPresented: $editing) { RoutineEditor(chat: chat, plan: plan) }
        .confirmationDialog("Delete \(plan.title)?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete Brief", role: .destructive) { change("delete") }
        } message: {
            Text("Previous briefs will stay in the conversation.")
        }
    }

    private var timing: String {
        if plan.trigger == "meeting" { return "\(chat.workspace?.attention?.meetingLead ?? 15) minutes before meetings" }
        if plan.trigger == "change" { return "When items change" }
        let days = plan.days.count == 7 ? "Daily" :
            Set(plan.days) == ["mon", "tue", "wed", "thu", "fri"] ? "Weekdays" :
            plan.days.map { $0.capitalized }.joined(separator: ", ")
        return "\(days) at \(plan.at) server time"
    }

    private func change(_ action: String) {
        Task { await chat.perform("brief_status", target: plan.id, rev: plan.rev, status: action) }
    }
}
