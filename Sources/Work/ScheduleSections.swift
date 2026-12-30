import SwiftUI

struct Schedule: View {
    var body: some View {
        WorkList { ScheduleSections() }.navigationTitle("Schedules").inlineTitle()
    }
}

struct ScheduleSections: View {
    @Environment(Model.self) private var model

    var body: some View {
        if let chat = model.server {
            if let problem = chat.readProblem {
                Section {
                    ReadProblem(title: chat.workspace == nil ? "Schedules unavailable" : "Schedules may be out of date", problem: problem)
                }
            }
            if chat.workspace != nil {
                ServerSchedules(chat: chat)
            } else if chat.readProblem == nil {
                Section { ProgressView("Loading schedules…") }
            }
        } else {
            NotConnected(hint: "Connect to a server to see schedules.")
        }
    }
}
