import Foundation
import Observation

/// What For You has shown since it opened. Until it closes, everything keeps its place and height and new
/// prompts join at the end, so a tap can’t land on another one.
@Observable final class InboxSession {
    /// One prompt, or the approvals of one group.
    struct Row: Identifiable {
        let id: String
        let prompts: [Prompt]
    }
    private(set) var order: [String] = []
    private var latest: [Prompt] = []
    var heights: [String: CGFloat] = [:]

    func update(_ prompts: [Prompt]) {
        // Approvals have a deadline, so they go first when the page opens. Later ones never push anything down.
        let open = prompts.filter { $0.waits() }
        for prompt in order.isEmpty ? open.filter(\.isApproval) + open.filter({ !$0.isApproval }) : open where !order.contains(prompt.group) {
            order.append(prompt.group)
        }
        for prompt in prompts where order.contains(prompt.group) {
            if let index = latest.firstIndex(where: { $0.id == prompt.id }) { latest[index] = prompt } else { latest.append(prompt) }
        }
    }

    /// What the server dropped stays readable. It isn’t in the list anymore, so it can’t be decided.
    var rows: [Row] { order.map { id in Row(id: id, prompts: latest.filter { $0.group == id }) } }
}

/// The cards of a conversation that are on screen. One that needs the owner and isn't gets a hint.
@Observable final class CardsInView {
    /// A timeline can build a row twice when it opens, and the first one leaves after the second is there. So each counts.
    var views: [String: Set<UUID>] = [:]
    func shows(_ job: String) -> Bool { views[job]?.isEmpty == false }
    /// The cards that are further down.
    var below: Set<String> = []
}
