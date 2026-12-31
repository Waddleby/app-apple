import SwiftUI

private struct FeedbackRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control

    var body: some View {
        let label = Text(verbatim: title).accessibilityHidden(true)
        AdaptivePair(spacing: 12, stacked: 2) { label } trailing: { control }
            .lineLimit(nil)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct NotificationFeedback: View {
    let chat: ServerChat
    let rule: NotificationRule
    /// On a page of its own the reason is open.
    var explains = false
    @State private var confirmMute = false
    @State private var failed = false

    private var app: String? { chat.workspace?.connections?.first { $0.id == rule.source }?.name }
    /// What a choice applies to. That is never all of an app.
    private var scope: String {
        guard let name = rule.name else { return "this source" + (app.map { " in " + $0 } ?? "") }
        return [app, name].compactMap(\.self).joined(separator: " · ")
    }

    private var selection: String {
        switch rule.choice {
        case "helpful": "Useful"
        case "less": "At most once a day"
        case "quiet": "Morning brief"
        case "repeat": "Repeats only"
        case "mute": "Muted"
        case _ where rule.learned == true: "Brief · learned"
        case _ where rule.rating == "helpful": "Useful"
        case _ where rule.rating == "dismissed": "Not useful"
        default: "Feedback"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FeedbackRow(title: rule.name == nil ? app ?? "This source" : scope) { feedbackMenu }
            if failed {
                Label("Couldn’t save this. Try again.", systemImage: "exclamationmark.triangle")
                    .font(.callout)
            }
            if rule.learned == true {
                Text("You dismissed two of these, so routine ones now go to your brief. Reset the feedback to change that.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            context
        }
        .fixedSize(horizontal: false, vertical: true)
        .confirmationDialog("Mute updates for this source?", isPresented: $confirmMute, titleVisibility: .visible) {
            Button("Mute updates", role: .destructive) { choose("mute") }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("No more alerts for \(scope), not even urgent ones. You can undo this in Notifications.")
        }
    }

    @ViewBuilder private var context: some View {
        if let evidence = rule.evidence?.nonEmpty {
            Label { Text(verbatim: evidence).fixedSize(horizontal: false, vertical: true) } icon: {
                Image(systemName: "link")
            }.font(.callout).foregroundStyle(.secondary)
        } else if let issue = rule.related?.nonEmpty {
            Label("Related Linear issue · \(issue)", systemImage: "link")
                .font(.caption).foregroundStyle(.secondary)
        }
        if let why = rule.why, !why.isEmpty {
            let reason = VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: why)
                if let idea = rule.suggestion, !idea.isEmpty {
                    Label(idea, systemImage: "lightbulb")
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if explains {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Why this update?").fontWeight(.medium).accessibilityAddTraits(.isHeader)
                    reason.foregroundStyle(.secondary)
                }.font(.callout)
            } else {
                DisclosureGroup("Why this update?") { reason }.font(.callout)
            }
        }
    }

    private var feedbackMenu: some View {
        Menu {
            if let rev = rule.ratingRev {
                Section("This update") {
                    RatingButtons(chat: chat, action: "rate_update", id: rule.id,
                                  rev: rev, value: rule.rating ?? "")
                }
            }
            Section("Delivery for \(scope)") {
                if rule.ratingRev == nil {
                    option("Useful", "helpful", "hand.thumbsup")
                }
                option("Include in morning brief", "quiet", "sunrise")
                option("At most once a day", "less", "clock.badge")
                option("Only if repeated in 24 hours", "repeat", "repeat")
                if rule.choice != "mute" {
                    Button("Mute updates…", systemImage: "bell.slash") { confirmMute = true }
                }
            }
            if !rule.choice.isEmpty || rule.learned == true {
                Divider()
                option("Reset preference and feedback", "reset", "arrow.counterclockwise")
            }
        } label: {
            Label(selection, systemImage: rule.choice == "mute" ? "bell.slash" : "bell")
                .font(.callout)
                .rowTapTarget()
        }
        .menuStyle(.borderlessButton).menuIndicator(.visible)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel("Feedback for \(scope)")
        .accessibilityValue(selection)
        .accessibilityHint("Change feedback and delivery for this source.")
        .disabled(chat.locked)
    }

    private func choose(_ choice: String) {
        let snapshot = rule
        Task {
            failed = await chat.perform("notification_feedback", target: snapshot.id,
                                        rev: snapshot.revision, status: choice) == nil
        }
    }

    private func option(_ name: String, _ choice: String, _ icon: String) -> some View {
        Button(name, systemImage: choice == rule.choice ? "checkmark" : icon) {
            choose(choice)
        }
        .accessibilityAddTraits(choice == rule.choice ? .isSelected : [])
    }
}

/// Why the updates of one message came, and what the owner thinks of them. The menu of the message opens it.
struct UpdateDetails: View {
    let chat: ServerChat
    let message: ServerMessage

    var body: some View {
        let lines = (message.brief?.sections ?? []).flatMap(\.items), order = lines.flatMap { $0.updates ?? [] }
        /// In the order of the brief. What it doesn't name comes last, as from an older server.
        let rules = chat.updates(in: message).sorted { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
        let title = rules.count > 1 ? "About These Updates" : "About This Update"
        ProjectSheet(title: title, width: 460, preferredHeight: 180) { _ in
            VStack(alignment: .leading, spacing: 14) {
                #if os(macOS)
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                #endif
                if rules.isEmpty { Text("This isn’t available anymore.").foregroundStyle(.secondary) }
                ForEach(rules) { rule in
                    if rule.id != rules.first?.id { Divider() }
                    if let line = lines.first(where: { $0.updates?.contains(rule.id) == true }) {
                        DocumentBody(source: line.drawn, inChat: true, links: .open).fixedSize(horizontal: false, vertical: true)
                            .modifier(LinkMenu(text: line.drawn))
                    }
                    NotificationFeedback(chat: chat, rule: rule, explains: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } actions: {}
    }
}

struct UpdatePreferences: View {
    let chat: ServerChat

    var body: some View {
        let choices = (chat.workspace?.notifications ?? []).filter { $0.preference == true }
        let explicit = choices.filter { $0.learned != true }
        let learned = choices.filter { $0.learned == true }
        if !explicit.isEmpty || chat.readProblem != nil || chat.workspace == nil {
            Section {
                if let problem = chat.readProblem {
                    ReadProblem(title: chat.workspace == nil ? "Preferences unavailable" : "Preferences may be out of date", problem: problem, font: .callout)
                } else if chat.workspace == nil {
                    ProgressView("Loading alert preferences…")
                }
                ForEach(explicit) { item in
                    NotificationFeedback(chat: chat, rule: item)
                }
            } header: {
                Text("Source preferences")
            } footer: {
                if !explicit.isEmpty {
                    Text("After the daily limit, routine alerts go to your brief. Urgent ones still come through unless you mute the source.")
                }
            }
        }
        if !learned.isEmpty {
            Section("Learned from dismissals") {
                ForEach(learned) { item in
                    NotificationFeedback(chat: chat, rule: item)
                }
            }
        }
        let rated = (chat.workspace?.researchRatings ?? []).filter { !$0.rating.isEmpty }
        if !rated.isEmpty {
            Section {
                ForEach(rated) { result in
                    ResearchFeedback(chat: chat, result: result, showTitle: true)
                }
            } header: {
                Text("Research feedback")
            } footer: {
                Text("Counts for 30 days in its topic. After two bad ratings, optional reviews go to your brief.")
            }
        }
    }
}

private struct RatingButtons: View {
    let chat: ServerChat
    let action, id: String
    let rev: Int
    let value: String

    var body: some View {
        rate("Useful", "helpful", "hand.thumbsup")
        rate("Not useful", "dismissed", "hand.thumbsdown")
        if !value.isEmpty { rate("Clear rating", "reset", "arrow.counterclockwise") }
    }

    private func rate(_ title: String, _ rating: String, _ symbol: String) -> some View {
        Button(title, systemImage: rating == value ? "checkmark" : symbol) {
            Task { await chat.perform(action, target: id, rev: rev, status: rating) }
        }
        .accessibilityAddTraits(rating == value ? .isSelected : [])
        .disabled(chat.locked || rating == value)
    }
}

struct ResearchFeedback: View {
    let chat: ServerChat
    let result: ResearchRating
    let showTitle: Bool

    private var rating: String {
        switch result.rating {
        case "helpful": "Useful"
        case "dismissed": "Not useful"
        default: "Rate research"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if showTitle && !result.detail.isEmpty {
                FeedbackRow(title: result.detail) { ratingMenu }
            } else {
                ratingMenu
            }
            if result.brief && result.rating == "dismissed" {
                Label("Optional reviews go to your brief", systemImage: "sunrise")
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var ratingMenu: some View {
        Menu {
            Text("Only affects suggestions in this topic")
            RatingButtons(chat: chat, action: "rate_research", id: result.id,
                          rev: result.rev, value: result.rating)
        } label: {
            Label(rating, systemImage: result.rating == "dismissed" ? "hand.thumbsdown" : "hand.thumbsup")
                .font(.callout)
                .multilineTextAlignment(.leading)
                .rowTapTarget()
        }
        .menuStyle(.borderlessButton).menuIndicator(.visible)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel(result.detail.isEmpty ? "Research feedback" : "Research feedback for \(result.detail)")
        .accessibilityValue(rating)
        .accessibilityHint(result.rating.isEmpty ? "Rate these findings." : "Change or clear your rating.")
        .disabled(chat.locked)
    }
}
