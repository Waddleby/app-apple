import SwiftUI

/// Instead of what a page needs a server for.
struct NotConnected: View {
    let hint: String
    @Environment(Model.self) private var model

    var body: some View {
        Section {
            Text(model.restoreProblem?.localizedDescription ?? hint)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Model {
    var readOnlyNote: String {
        let words = "You can’t change this while reconnecting."
        return server?.waiting(words) ?? words
    }
}

/// What the last read could not refresh, and why.
struct ReadProblem: View {
    let title: String
    let problem: any Error
    var font = Font.subheadline

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(problem.localizedDescription).font(font).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// How a change goes: no connection, on its way, or failed.
struct ChangeStatus: View {
    let chat: ServerChat
    let failure: String?
    var size = ControlSize.small

    var body: some View {
        if let problem = chat.readProblem {
            Label(problem.localizedDescription, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true)
        } else if chat.changingWork {
            ProgressView("Updating…").controlSize(size)
        } else if let failure {
            Label(failure, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension ServerChat {
    /// Why something has to wait for the server. Reconnecting doesn't help if the server is too old.
    func waiting(_ words: String) -> String { readProblem == .outdated ? "Your server needs an update." : words }
    /// Nothing can be changed right now.
    var locked: Bool { changingWork || readProblem != nil }
    /// Pip works by itself only while nothing is paused and it may do more than answer.
    var reviewsPaused: Bool { workspace?.paused == true || workspace?.initiative == "Quiet" }
}
