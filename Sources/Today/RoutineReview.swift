import SwiftUI

/// A routine Pip noticed in what the owner asks for. The owner adjusts and schedules it, or dismisses it.
struct RoutineReview: View {
    let chat: ServerChat
    let idea: RoutineIdea
    @State private var detail: String
    @State private var cadence: String
    @State private var first: Date

    init(chat: ServerChat, idea: RoutineIdea) {
        self.chat = chat
        self.idea = idea
        _detail = State(initialValue: idea.detail)
        _cadence = State(initialValue: idea.cadence)
        _first = State(initialValue: idea.nextRun)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chat.topicTitle(idea.topicId)).font(.headline)
            DisclosureGroup("Why this routine?") {
                ForEach(idea.examples.enumerated(), id: \.offset) { _, example in
                    VStack(alignment: .leading) {
                        Text(example.at, format: .dateTime.month().day().hour().minute()).foregroundStyle(.secondary)
                        Text(example.request)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(.caption)
            TextField("Task", text: $detail, axis: .vertical).softField()
            Picker("Repeat", selection: $cadence) {
                Text("Daily").tag("daily")
                Text("Weekly").tag("weekly")
            }
            DatePicker("First run", selection: $first, in: Date.now...)
            HStack {
                Button("Dismiss") {
                    Task { await chat.perform("routine_idea", target: idea.id, rev: idea.rev, status: "dismiss") }
                }
                Button("Schedule") {
                    Task { await chat.perform("routine_idea", target: idea.id, rev: idea.rev, status: cadence, answer: detail, at: first) }
                }
                .disabled(detail.isBlank || detail.count > 240 || first <= .now)
            }
        }
        .disabled(chat.changingWork).padding(.vertical, 6)
    }
}

private extension RoutineIdea {
    /// The next time of the day, or of the week, at which the owner asked last.
    var nextRun: Date {
        let calendar = Calendar.current
        let latest = examples.last?.at ?? .now
        var match = calendar.dateComponents([.hour, .minute], from: latest)
        if cadence == "weekly" { match.weekday = calendar.component(.weekday, from: latest) }
        return calendar.nextDate(after: .now, matching: match, matchingPolicy: .nextTime) ?? .now.addingTimeInterval(86400)
    }
}
