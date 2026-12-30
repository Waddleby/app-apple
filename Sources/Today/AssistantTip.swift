import SwiftUI

/// One thing to try, shown in For You when nothing is waiting.
struct AssistantTip: View {
    @Environment(Model.self) private var model
    let chat: ServerChat
    let work: ChatWorkspace

    private var due: Bool {
        (work.commitments ?? []).contains { $0.state == "due" && $0.notice != nil && !work.snoozed("commitment", $0.id) }
    }
    @State private var hidden: String?
    private var example: WorkTask? {
        work.tasks.first { $0.state == "open" && $0.plan == nil }
    }
    private var promise: Commitment? {
        work.commitments?.first { $0.state == "waiting" && $0.goal?.isEmpty == false }
    }
    private var tip: String? {
        guard chat.readProblem == nil, work.paused != true,
              chat.openPrompts.isEmpty, !due, hidden == nil else { return nil }
        let seen = work.hiddenTips ?? []
        if !seen.contains("home"), let home = work.connections?.first(where: { $0.id == "homeassistant" }),
           home.status == "online", home.seenAt != nil { return "home" }
        if !seen.contains("plan"), example != nil { return "plan" }
        if !seen.contains("promise"), promise != nil { return "promise" }
        return nil
    }

    private func setTip(_ name: String, hide: Bool) {
        Task {
            if await chat.perform("tip", title: name, status: hide ? "hide" : "restore") != nil {
                hidden = hide ? name : nil
            }
        }
    }

    @ViewBuilder var body: some View {
        if let tip {
            Section("Try with " + model.name) {
                if tip == "home" {
                    NavigationLink(value: ActivityPage.decisions) {
                        ProjectRow(title: "See which updates didn’t notify you", note: "See what \(model.name) did with your Home Assistant updates.", icon: "bell.slash", showsDisclosure: false)
                    }
                } else if tip == "plan", let item = example {
                    NavigationLink { ServerTaskDetail(chat: chat, id: item.id) } label: {
                        ProjectRow(title: item.title, note: "Choose what needs to happen before this task can start.", icon: "list.bullet.indent", showsDisclosure: false)
                    }
                } else if let promise {
                    CommitmentButton(chat: chat, item: promise, inOverview: true)
                    Text("See what counts as done and which tasks depend on it.").font(.callout).foregroundStyle(.secondary)
                }
                Button("Dismiss suggestion") { setTip(tip, hide: true) }
                    .disabled(chat.changingWork)
            }
        } else if let hidden {
            Section {
                HStack {
                    Text("Suggestion dismissed").foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Undo") { setTip(hidden, hide: false) }
                        .fixedSize().disabled(chat.changingWork)
                }
            }
        }
    }
}
