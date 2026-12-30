import SwiftUI

/// Where a card is shown. In a call it sits on Pip's color and has less room. A page has white cards on grey.
enum CardPlace { case chat, call, page }

extension EnvironmentValues {
    @Entry var cardPlace = CardPlace.chat
}

/// What belongs to a reply. A forecast, trains and places on a map have a card of their own, everything else is made of blocks.
struct AnswerCard: View {
    let chat: ServerChat
    let shown: Widget

    var body: some View {
        let widget = shown.current(in: chat.workspace)
        VStack(alignment: .leading, spacing: 0) {
            switch widget.blocks.first {
            case .forecast(let forecast): WeatherCard(forecast: forecast)
            case .trips(let trips): JourneysCard(journeys: trips)
            case .map(let map) where map.route == nil: PlacesCard(widget: widget, places: map.places ?? [])
            default: WidgetCard(chat: chat, widget: widget)
            }
        }
        .opensPages()
    }
}

/// The surface and size every card shares.
struct CardSurface: ViewModifier {
    @Environment(\.cardPlace) private var place

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(place == .call ? AnyShapeStyle(.black.opacity(0.3)) : place == .page ? AnyShapeStyle(Color.card) : AnyShapeStyle(.quaternary.opacity(0.55)))
            .cardWidth()
    }
}

extension View {
    /// A page opens over the app, so it doesn't end a call.
    func opensPages() -> some View {
        #if os(iOS)
        environment(\.openURL, OpenURLAction { .systemAction($0, prefersInApp: $0.host() != "maps.apple.com" && $0.isWebPage) })
        #else
        self
        #endif
    }
    func cardSurface() -> some View { modifier(CardSurface()) }
    func cardWidth() -> some View { modifier(CardWidth()) }
}

/// In chat, as wide as a phone allows and no wider than reads well on a Mac. In a call, as wide as the call.
struct CardWidth: ViewModifier {
    @Environment(\.cardPlace) private var place

    func body(content: Content) -> some View {
        #if os(macOS)
        // The bar around it has a radius of 22 and a margin of 6.
        let corner: CGFloat = place == .call ? 16 : 20
        #else
        let corner: CGFloat = 20
        #endif
        content
            .clipShape(.rect(cornerRadius: corner))
            .frame(maxWidth: place == .chat ? 400 : .infinity).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, place == .chat ? 6 : 0)
    }
}

/// A signal color for words. System orange and green are made for symbols and too pale for text on a light card.
struct WordColor: ShapeStyle {
    let color: Color
    init(_ color: Color) { self.color = color }
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.colorScheme == .light ? color.mix(with: .black, by: 0.42) : color.mix(with: .white, by: 0.25)
    }
}

/// Smaller words and links. The system's gray and blue are too pale at this size on a card in light mode, and in a call.
struct QuietWords: ViewModifier {
    var link = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.cardPlace) private var place

    func body(content: Content) -> some View {
        let light = scheme == .light
        let color: Color = switch (place, link) {
        case (.call, true): .white
        case (.call, false): .white.opacity(0.78)
        case (_, true): light ? Color(red: 0, green: 0.31, blue: 0.68) : Color(red: 0.35, green: 0.66, blue: 1)
        case (_, false): light ? Color(white: 0.32) : Color(white: 0.68)
        }
        content.foregroundStyle(color)
    }
}

extension View {
    func quietWords() -> some View { modifier(QuietWords()) }
    func linkWords() -> some View { modifier(QuietWords(link: true)) }
}

/// The one action of a card. It is easy to hit on a phone and quiet on a Mac.
struct CardButtonStyle: ButtonStyle {
    /// For a symbol without words.
    var round = false
    /// The one step that is due. Only one button of a card has it.
    var prominent = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
            .padding(.horizontal, round ? 0 : 14).padding(.vertical, round ? 0 : 4)
            #if os(iOS)
            .frame(minWidth: round ? 44 : nil, minHeight: 44)
            #else
            .frame(minWidth: round ? 30 : nil, minHeight: 30)
            #endif
            .background(.tint.opacity(prominent ? (configuration.isPressed ? 0.8 : 1) : configuration.isPressed ? 0.28 : 0.16), in: .capsule)
            .modifier(CardButtonWords(prominent: prominent, quiet: configuration.role == .destructive))
            .contentShape(.capsule)
            .opacity(enabled ? 1 : 0.5)
    }
}

private struct CardButtonWords: ViewModifier {
    let prominent: Bool
    /// Stopping is always possible and never the suggested step.
    let quiet: Bool
    func body(content: Content) -> some View {
        if prominent { content.foregroundStyle(.white) } else if quiet { content.foregroundStyle(.primary) } else { content.linkWords() }
    }
}
