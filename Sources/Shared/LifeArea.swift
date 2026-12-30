import SwiftUI

enum LifeArea: String {
    case work, personal, openSource = "open_source"

    var title: String {
        switch self {
        case .work: "Work"
        case .personal: "Personal"
        case .openSource: "Open source"
        }
    }

    var symbol: String {
        switch self {
        case .work: "briefcase"
        case .personal: "person"
        case .openSource: "chevron.left.forwardslash.chevron.right"
        }
    }
}

func areaTitle(_ key: String) -> String {
    LifeArea(rawValue: key)?.title ?? key.replacing("_", with: " ").capitalized
}

extension ServerChat {
    var areaKeys: [String] { workspace?.attention?.areas.keys.sorted() ?? [] }
}

func areaNameIssue(_ name: String) -> String? {
    if name.isEmpty { return "Enter an area name." }
    if name.unicodeScalars.count > 48 { return "Shorten the area name to 48 characters or fewer." }
    if !name.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0) || "_- ".unicodeScalars.contains($0) }) {
        return "Use letters, numbers, spaces, hyphens or underscores."
    }
    return nil
}
