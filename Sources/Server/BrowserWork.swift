import Foundation

/// One job of the assistant in the shared browser.
struct BrowserWork: Decodable, Equatable, Identifiable {
    struct Question: Decodable, Equatable {
        let id, text: String
        var choices: [String]?
    }
    let id, state, step: String
    let updated: Date
    var title: String?
    var link: URL?
    /// The latest step with a picture.
    var shot: Int?
    var form: BrowserForm?
    var question: Question?
    /// What the job told the owner last, while it waits for them.
    var said: String?
    /// The owner uses the page, and the job waits until they hand it back.
    var yours: Bool?
    /// What the step is for, in words of the model. It only describes and never explains a form.
    var doing: String?
    /// The main color of the page, such as #1d5262. It is dark enough for white words.
    var tint: String?
    /// The page can show details of the owner, so the card hides it.
    var `private`: Bool?
    /// What the owner decided last, in one line.
    var decided: String?
    /// Nobody answered in time. The page is closed and nothing was sent.
    var expired: Date?
    /// Missing for a job the owner asked for. Otherwise research, a worker or a task needed a website.
    var `for`: String?
    /// How long a finished session took. Only the message with its result has it.
    var seconds: Int?
    /// The websites a finished session read. Only the message with its result has them.
    var sites: [String]?
    /// A page without encryption has no link to open, but its job counts all the same.
    var page: URL? { link.flatMap { $0.isWebPage ? $0 : nil } }
    var going: Bool { state == "working" || state == "waiting" }
    /// What the job waits for, in a few words.
    var need: String? {
        guard state == "waiting", yours != true, expired == nil else { return nil }
        if let form { return form.signIn ? "Needs you to sign in" : "Needs your approval" }
        return question != nil ? "Has a question" : "Needs you on the page"
    }
    /// What happens now: the purpose, or else the step itself.
    var now: String { doing ?? step }

    /// The newest state the server has. A card in an old message keeps up.
    func current(in workspace: ChatWorkspace?) -> BrowserWork {
        workspace?.browserWork?.first { $0.id == id } ?? self
    }
}

/// A form of a website that waits for the owner. The server reads it from the page, never from the model.
struct BrowserForm: Decodable, Equatable, Identifiable {
    struct Field: Decodable, Equatable, Identifiable {
        let id, label, kind: String
        let required: Bool
        var autocomplete: String?
        var options: [String]?
    }
    struct Detail: Decodable, Equatable { let label, value: String }
    let id, site, button: String
    let secure, signIn: Bool
    let fields: [Field]
    let details: [Detail]
    var summary: [String]?
    /// Confirming opens an address on another site and presses nothing.
    var opens: Bool?
}

/// What happened in a job, step by step, and what was said about it.
struct BrowserRun: Decodable, Equatable {
    struct Box: Decodable, Equatable { let x, y, width, height: Double }
    struct Step: Decodable, Equatable, Identifiable {
        let n: Int
        let kind, state, label, site: String
        /// The tab of the job, such as t2.
        var tab: String?
        var box: Box?
        let picture: Bool
        let at: Date
        var id: Int { n }
    }
    /// A question or a form that the owner settled. The form is as it stood on the page, without what they entered.
    struct Decision: Decodable, Equatable {
        let kind: String
        var button: String?
        var details: [BrowserForm.Detail]?
        var summary: [String]?
        var unsure: Bool?
        var lines: [String] {
            if kind == "answer" { return [] }
            let facts = (details ?? []).map { $0.label.isEmpty ? $0.value : $0.label + ": " + $0.value }
            return (button.map { ["“\($0)”"] } ?? []) + (summary ?? []) + facts + (unsure == true ? ["It’s unclear whether this was sent."] : [])
        }
    }
    struct Message: Decodable, Equatable {
        let author, body: String
        let at: Date
        var decision: Decision?
    }
    let id, title, state: String
    let steps: [Step]
    var messages: [Message]?
}
