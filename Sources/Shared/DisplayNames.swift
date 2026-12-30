import Foundation

/// The name of a connector the server knows by one word.
func sourceName(_ source: String) -> String {
    switch source {
    case "homeassistant": "Home Assistant"
    case "github": "GitHub"
    case "history": "Earlier conversation"
    default: source.capitalized
    }
}

/// Pip is the only name the owner meets. The server describes the work itself, but older ones send the internal name of
/// the role. The web client has the same list.
func workName(_ role: String) -> String {
    switch role {
    case "pip": "Main Chat"
    case "robin": "Topics"
    case "wren": "Sorting updates"
    case "kite": "Research and checks"
    case "owl": "Memory"
    case "lark": "Briefs"
    case "jay": "Browser"
    default: role
    }
}

extension Date {
    var dayAndTime: String { formatted(date: .abbreviated, time: .shortened) }
}
