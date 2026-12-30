import Foundation

/// Anything that waits for the owner, and what became of it. Chat, For You, Tasks, calls and notifications
/// all show the same one by its ID.
struct Prompt: Decodable, Identifiable, Equatable {
    struct Question: Decodable, Equatable {
        struct Option: Decodable, Equatable, Identifiable { let id, label: String }
        let mode: String
        var input, note: String?
        var options: [Option]?
        /// What the owner chose. Only once it is done.
        var selected: [String]?

        var choices: [Option] { options ?? [] }
        var multiple: Bool { mode == "multiple" }
        var chosen: [String] { choices.filter { selected?.contains($0.id) == true }.map(\.label) }

        /// Offered in the order of the server, whatever was tapped first. Nil if it isn't an answer to this question.
        func ordered(_ picked: Set<String>) -> [String]? {
            let ids = choices.map(\.id).filter(picked.contains)
            return ids.count == picked.count && (multiple || ids.count < 2) ? ids : nil
        }
        fileprivate func valid(_ done: Bool) -> Bool {
            let ids = selected ?? []
            guard done || ids.isEmpty, note == nil || !ids.isEmpty else { return false }
            if mode == "text" { return choices.isEmpty && ids.isEmpty }
            return (mode == "single" || multiple) && (2...6).contains(choices.count) && Set(ids).count == ids.count
                && ordered(Set(ids)) != nil && choices.enumerated().allSatisfy { index, option in
                    option.id == String(index + 1) && (1...80).contains(option.label.unicodeScalars.count)
                        && option.label.rangeOfCharacter(from: .newlines) == nil
                }
        }
    }

    /// Everything the owner approves. A part this app can't read leaves `complete` false, and then nothing can be approved.
    struct Details: Decodable, Equatable {
        struct Field: Equatable { let label, value: String }
        struct Exact: Equatable { let account, tool, arguments: String }
        struct Button: Decodable, Equatable {
            let label: String
            var destructive: Bool?
        }
        private(set) var fields: [Field] = []
        private(set) var effect = ""
        private(set) var edit: Field?
        private(set) var exact: Exact?
        private(set) var approve, decline: Button?
        private(set) var complete = true

        private enum Keys: CodingKey { case fields, effect, edit, exact, approve, decline }
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: Keys.self)
            /// Exactly these texts. One more could be something the owner has to see.
            func texts(_ raw: [String: String]?, _ names: Set<String>) -> [String: String]? { raw.flatMap { Set($0.keys) == names ? $0 : nil } }
            func field(_ raw: [String: String]?) -> Field? { texts(raw, ["label", "value"]).map { Field(label: $0["label"]!, value: $0["value"]!) } }
            let rows = try? box.decode([Loose<[String: String]>].self, forKey: .fields)
            fields = (rows ?? []).compactMap { field($0.part) }
            effect = (try? box.decode(String.self, forKey: .effect)) ?? ""
            edit = field(try? box.decode([String: String].self, forKey: .edit))
            exact = texts(try? box.decode([String: String].self, forKey: .exact), ["account", "tool", "arguments"]).flatMap {
                $0["account"]!.isEmpty || $0["tool"]!.isEmpty ? nil : Exact(account: $0["account"]!, tool: $0["tool"]!, arguments: $0["arguments"]!)
            }
            approve = try? box.decode(Button.self, forKey: .approve)
            decline = try? box.decode(Button.self, forKey: .decline)
            complete = rows.map { $0.count == fields.count } == true && !effect.isEmpty && exact != nil && approve?.label.isEmpty == false
                && decline?.label.isEmpty == false && (edit != nil || !box.contains(.edit))
        }
    }

    /// Something unusual that a fixed rule on the server found. It informs and blocks nothing.
    struct Warning: Decodable, Equatable { let code, text: String }
    /// The server repeats its warnings in this field for an app that doesn't know them.
    static let warningField = "Check first"

    let id, kind, topicId, title: String
    let version: Int
    var state: String
    var messageId, groupId, taskId, symbol, line, account, result: String?
    var expiresAt: Date?
    var links: [WidgetLink] = []
    var continuation: ServerMessage.State?
    var workflow = false
    /// It ended and did nothing, and the server can make a new request of it.
    var again = false
    var warnings: [Warning] = []
    var question: Question?
    var thread: CodingThread?
    var questions: [CodingQuestion] = []
    /// Only from `prompt.get`, and only for a pending approval.
    var details: Details?

    private enum Keys: CodingKey {
        case id, kind, topicId, title, version, state, messageId, groupId, taskId, symbol, line, account, result, expiresAt
        case links, continuation, workflow, again, warnings, question, thread, questions, details
    }
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        func text(_ key: Keys) -> String? { try? box.decode(String.self, forKey: key) }
        id = try box.decode(String.self, forKey: .id)
        kind = try box.decode(String.self, forKey: .kind)
        topicId = try box.decode(String.self, forKey: .topicId)
        title = try box.decode(String.self, forKey: .title)
        version = try box.decode(Int.self, forKey: .version)
        state = try box.decode(String.self, forKey: .state)
        guard !id.isEmpty, !title.isEmpty else { throw DecodingError.dataCorruptedError(forKey: .title, in: box, debugDescription: "Nothing to show") }
        messageId = text(.messageId)
        groupId = text(.groupId)
        taskId = text(.taskId)
        symbol = text(.symbol)
        line = text(.line)
        account = text(.account)
        result = text(.result)
        expiresAt = try? box.decode(Date.self, forKey: .expiresAt)
        links = ((try? box.decode([Loose<WidgetLink>].self, forKey: .links)) ?? []).compactMap(\.part)
        continuation = try? box.decode(ServerMessage.State.self, forKey: .continuation)
        workflow = (try? box.decode(Bool.self, forKey: .workflow)) ?? false
        again = (try? box.decode(Bool.self, forKey: .again)) ?? false
        warnings = ((try? box.decode([Loose<Warning>].self, forKey: .warnings)) ?? []).compactMap(\.part)
        question = try? box.decode(Question.self, forKey: .question)
        thread = try? box.decode(CodingThread.self, forKey: .thread)
        questions = ((try? box.decode([Loose<CodingQuestion>].self, forKey: .questions)) ?? []).compactMap(\.part)
        details = try? box.decode(Details.self, forKey: .details)
    }

    /// What this app can show with its actions. Anything else stays readable.
    var known: Bool {
        guard version == 1 else { return false }
        return switch kind {
        case "question": messageId != nil && question?.valid(state == "done") == true
        case "approval": state != "pending" || account != nil && expiresAt != nil
        case "elsewhere": true
        default: false
        }
    }
    var isQuestion: Bool { kind == "question" && known }
    var isApproval: Bool { kind == "approval" }
    var isElsewhere: Bool { kind == "elsewhere" && known }

    /// The state when the owner looks. The server refuses every decision after the deadline.
    func state(at now: Date) -> String { state == "pending" && expiresAt.map { $0 <= now } == true ? "expired" : state }
    func waits(at now: Date = .now) -> Bool { state(at: now) == "pending" }

    /// Short enough for a list of conversations.
    var short: String { isElsewhere ? questions.first?.prompt ?? title : title }
    /// Approvals of one owner message are decided together. Everything else stands alone.
    var group: String { isApproval ? groupId ?? id : id }
}

/// A list of prompts. One that can't be read never hides the others, or the page around them.
struct Prompts: Decodable, Equatable {
    var items: [Prompt] = []
    /// The gateway did not answer, so approvals are missing.
    var partial = false

    private enum Keys: CodingKey { case items, partial }
    init(_ items: [Prompt], partial: Bool = false) {
        self.items = items
        self.partial = partial
    }
    init(from decoder: Decoder) throws {
        let box = try? decoder.container(keyedBy: Keys.self)
        let parts = box == nil ? try? [Loose<Prompt>](from: decoder) : try? box?.decode([Loose<Prompt>].self, forKey: .items)
        partial = parts == nil || (try? box?.decode(Bool.self, forKey: .partial)) == true
        var seen = Set<String>()
        items = (parts ?? []).compactMap(\.part).filter { seen.insert($0.id).inserted }
    }
}

struct PromptDecision: Encodable, Equatable {
    let id, action: String
    var selections: [String]?
    var text: String?
}

/// One request to decide. A retry repeats it with the same ID, so nothing runs twice.
struct PromptCommand: Encodable, Equatable {
    var commandId = UUID().uuidString.lowercased()
    let decisions: [PromptDecision]
}

struct PromptOutcome: Decodable, Equatable {
    let id, state: String
    var result: String?
    /// The new request after asking again.
    var next: String?
}

/// What the owner entered and has not sent yet.
struct PromptDraft: Equatable {
    var selected: Set<String> = []
    var text: String?
    var words: String { (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// A coding thread as T3 Code reported it. The model never fills it in.
struct CodingThread: Decodable, Equatable {
    struct PullRequest: Decodable, Equatable {
        let number: Int
        var state: String?
        let url: URL
    }
    let account, environment, id, title, project, state: String
    var model, said: String?
    var since, until: Date?
    var pullRequest: PullRequest?

    var address: ThreadAddress { .init(environment: environment, id: id) }
}

/// Where a coding thread is in T3 Code. Every link is built from the two IDs, so nothing else can choose where a button leads.
struct ThreadAddress: Equatable {
    let environment, id: String

    private func link(_ base: String) -> URL? {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let path = [environment, id].compactMap { $0.addingPercentEncoding(withAllowedCharacters: plain) }.joined(separator: "/")
        return URL(string: base + path)
    }
    var desktop: URL? { link("t3code://threads/") }
    var web: URL? { link("https://app.t3.codes/") }
    /// Opens the app on an iPhone or iPad that has it.
    var universal: URL? { link("https://app.t3.codes/threads/") }
}

/// What a coding agent asked, in its own words.
struct CodingQuestion: Decodable, Equatable {
    struct Option: Decodable, Equatable {
        let label: String
        var detail: String?
    }
    let prompt: String
    var options: [Option]?
}
