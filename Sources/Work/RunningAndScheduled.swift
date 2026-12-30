import SwiftUI

struct RunningAndScheduled: View {
    let chat: ServerChat
    let workspace: ChatWorkspace
    let topicID: String
    @State private var selected: ScheduleLink?

    var body: some View {
        let briefs = (workspace.activeBriefs ?? []).filter { $0.topicId == topicID }
        let jobs = (workspace.schedules ?? []).filter { $0.topicId == topicID }
        let active = jobs.filter { $0.running || $0.kind == "research" }
        let later = jobs.filter { !$0.running && $0.kind != "research" }
        let plans = (workspace.briefPlans ?? []).filter { $0.topicId == topicID }
        let tasks = workspace.tasks.filter { $0.topicId == topicID && ["queued", "running"].contains($0.state) }
        let messages = chat.visibleMessages.filter { $0.waiting && ($0.topicId ?? chat.account.chatId) == topicID }
        ProjectSection("In progress") {
            if active.isEmpty && messages.isEmpty && briefs.isEmpty && tasks.isEmpty { Text("Nothing running").foregroundStyle(.secondary) }
            ForEach(briefs) { brief in
                Label(brief.kind == "morning" ? "Preparing morning brief" : "Preparing meeting brief", systemImage: "calendar")
            }
            ForEach(tasks) { task in
                Label(task.title, systemImage: "clock")
            }
            ForEach(messages) { message in
                Label(message.state == .queued ? "Reply queued" : "Preparing a reply", systemImage: "bubble.left")
            }
            ForEach(active) { job in
                if job.kind == "research" {
                    ResearchRow(chat: chat, link: job.link) { selected = job.link }
                } else {
                    ScheduleButton(chat: chat, link: job.link, inOverview: true)
                }
            }
        }
        .sheet(item: $selected) { ResearchDetail(chat: chat, link: $0) }
        ProjectSection("Scheduled") {
            if workspace.paused == true { Text("Background work is paused").foregroundStyle(.secondary) }
            if later.isEmpty && plans.isEmpty { Text("Ask for a reminder or recurring brief in this chat.").foregroundStyle(.secondary) }
            ForEach(plans) { BriefPlanRow(chat: chat, plan: $0) }
            ForEach(later) { ScheduleButton(chat: chat, link: $0.link, inOverview: true) }
        }
    }
}
