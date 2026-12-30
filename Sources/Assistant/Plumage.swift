import SwiftUI

enum Plumage: RawRepresentable, Hashable {
    case lake, moss, ember, custom(UInt32)
    static let presets: [Self] = [.lake, .moss, .ember]

    init?(rawValue value: String) {
        switch value {
        case "Lake": self = .lake
        case "Moss": self = .moss
        case "Ember": self = .ember
        default:
            guard value.utf8.count == 7, value.first == "#", value.dropFirst().allSatisfy({ $0.isHexDigit }),
                  let rgb = UInt32(value.dropFirst(), radix: 16) else { return nil }
            self = .custom(rgb)
        }
    }
    var rawValue: String {
        switch self {
        case .lake: "Lake"
        case .moss: "Moss"
        case .ember: "Ember"
        case .custom(let rgb): String(format: "#%06X", rgb)
        }
    }
    var hex: String {
        switch self {
        case .lake: "#0038EE"
        case .moss: "#009D80"
        case .ember: "#EF5026"
        case .custom: rawValue
        }
    }
    var colors: (Color, Color, Color) {
        switch self {
        case .custom(let rgb):
            let base = Color(.sRGB, red: Double(rgb >> 16) / 255,
                green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
            return (base, base.mix(with: .black, by: 0.48), base.mix(with: .white, by: 0.38))
        case .lake: return (Color(red: 0.16, green: 0.51, blue: 0.94), Color(red: 0.02, green: 0.16, blue: 0.44), .cyan)
        case .moss: return (Color(red: 0.12, green: 0.69, blue: 0.54), Color(red: 0.01, green: 0.26, blue: 0.24), .mint)
        case .ember: return (Color(red: 0.98, green: 0.36, blue: 0.22), Color(red: 0.52, green: 0.10, blue: 0.19), .yellow)
        }
    }
}

extension Plumage {
    /// The color of a call. White text has to stay readable on it, whatever color someone picked for Pip.
    var stage: Color {
        let shade = colors.1, c = shade.resolve(in: EnvironmentValues())
        let light = 0.2126 * Double(c.linearRed) + 0.7152 * Double(c.linearGreen) + 0.0722 * Double(c.linearBlue)
        return light > 0.06 ? shade.mix(with: .black, by: 1 - (0.06 / light).squareRoot()) : shade
    }
    /// A minimized call on top of other content.
    var dock: Color { stage.mix(with: .white, by: 0.1) }
}
