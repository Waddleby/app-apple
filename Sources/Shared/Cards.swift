import SwiftUI

/// The colors of a grey page with white cards.
extension Color {
    #if os(iOS)
    static let panel = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let bubble = Color(uiColor: .systemGray5)
    #else
    // Increase Contrast sets the cards further apart from the page.
    static let panel = shade(light: 0.95, dark: 0.12, strong: (0.84, 0))
    static let card = shade(light: 1, dark: 0.18)
    static let bubble = shade(light: 0.914, dark: 0.23)
    private static func shade(light: CGFloat, dark: CGFloat, strong: (light: CGFloat, dark: CGFloat)? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { look in
            let white = switch look.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .darkAqua: dark
            case .accessibilityHighContrastAqua: strong?.light ?? light
            case .accessibilityHighContrastDarkAqua: strong?.dark ?? dark
            default: light
            }
            return NSColor(white: white, alpha: 1)
        })
    }
    #endif
}

extension View {
    func onCard() -> some View {
        padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: .rect(cornerRadius: 16, style: .continuous))
    }

    /// A white card for an item's content. Over a chat the content sits on the glass sheet itself.
    @ViewBuilder func itemCard(_ place: DetailPlace) -> some View {
        if place != .overChat { onCard() } else { self }
    }
}
