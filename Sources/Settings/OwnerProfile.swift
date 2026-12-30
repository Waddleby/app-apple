import Foundation

/// What the owner says about themselves, or how Pip should write. It is one memory note with a line for each field,
/// and the web editor reads and writes the same text.
struct OwnerProfile {
    enum Kind: String, Identifiable {
        case account, assistant
        var id: String { rawValue }
    }

    struct Field: Identifiable {
        /// What the line starts with.
        let id: String
        let label: String
        /// Without options the owner writes the value.
        var options: [String] = []
        var multiline = false
        var advanced = false
    }

    private static let heading = "Written replies\n"

    let kind: Kind
    var values: [String: String] = [:]

    init(kind: Kind) { self.kind = kind }

    /// Fails for text that would come out differently, such as a note somebody wrote by hand.
    init?(kind: Kind, text: String) {
        self.kind = kind
        var rest = text[...]
        if kind == .assistant, rest.hasPrefix(Self.heading) { rest = rest.dropFirst(Self.heading.count) }
        for field in fields where rest.hasPrefix(field.id) {
            rest = rest.dropFirst(field.id.count)
            let line = field.multiline ? rest : rest.prefix { $0 != "\n" }
            let value = String(field.multiline ? line : line.dropLast())
            guard field.options.isEmpty || field.options.contains(value) else { return nil }
            values[field.id] = value
            rest = rest.dropFirst(line.count + 1)
        }
        guard self.text == text else { return nil }
    }

    var text: String {
        let lines = fields.compactMap { field in
            value(field).nonEmpty.map { field.id + $0 + (field.multiline ? "" : ".") }
        }.joined(separator: "\n")
        return kind == .assistant && !lines.isEmpty ? Self.heading + lines : lines
    }

    func value(_ field: Field) -> String {
        (values[field.id] ?? "").trimmed
    }

    /// The fields with the owner's own words, not a choice from a list.
    var written: [Field] { fields.filter { $0.options.isEmpty && values[$0.id] != nil } }

    var fields: [Field] { kind == .account ? Self.account : Self.assistant }

    private static let account = [
        Field(id: "My full name is ", label: "Full name"),
        Field(id: "Call me ", label: "Preferred name"),
        Field(id: "My occupation is ", label: "Occupation"),
        Field(id: "My home base is ", label: "Home base"),
        Field(id: "More about me: ", label: "More about you", multiline: true)
    ]
    private static let assistant = [
        Field(id: "Base style and tone: ", label: "Base style and tone", options: ["Professional", "Friendly", "Candid", "Quirky", "Efficient", "Cynical"]),
        Field(id: "Warmth: ", label: "Warmth", options: ["More", "Less"], advanced: true),
        Field(id: "Enthusiasm: ", label: "Enthusiasm", options: ["More", "Less"], advanced: true),
        Field(id: "Emoji: ", label: "Emoji", options: ["More", "Less"], advanced: true),
        Field(id: "Visual answers: ", label: "Visual answers", options: ["Simple"], advanced: true),
        Field(id: "Headings and lists: ", label: "Headings and lists", options: ["More", "Less"], advanced: true),
        Field(id: "Start replies with: ", label: "Start replies with", options: ["The answer", "A recommendation", "What changed", "The trade-offs"], advanced: true),
        Field(id: "Level of detail: ", label: "Level of detail", options: ["Brief", "Summary and next steps", "Detailed"]),
        Field(id: "Reply instructions: ", label: "Custom instructions", multiline: true)
    ]
}
