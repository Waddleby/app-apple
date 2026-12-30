import SwiftUI

struct ProjectRow: View {
    let title, note, icon: String
    var warning = false
    var value: String?
    var showsDisclosure = true
    var highlight: String?
    @Environment(\.accessibilityShowBorders) private var showBorders
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 20
    @State private var hovered = false

    #if os(macOS)
    static let minimumHeight: CGFloat = 32
    static let linksNeedChevron = true
    #else
    static let minimumHeight: CGFloat = 44
    /// A list on iPhone and iPad adds its own chevron to a link.
    static let linksNeedChevron = false
    #endif

    private var contents: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let highlight {
                Text(verbatim: highlight).font(.caption.weight(.semibold)).foregroundStyle(.tint)
            }
            let name = Text(verbatim: title).fontWeight(.medium)
            if let value {
                let amount = Text(verbatim: value).fontWeight(.medium).monospacedDigit()
                ViewThatFits(in: .horizontal) {
                    if !textSize.isAccessibilitySize {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            name.fixedSize()
                            Spacer(minLength: 0)
                            amount.fixedSize()
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) { name; amount }
                }
            } else {
                name
            }
            if !note.isEmpty { Text(verbatim: note).foregroundStyle(.secondary).font(.subheadline) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(warning ? Color.orange : (highlight != nil ? Color.accentColor : Color.secondary))
                .frame(width: symbolWidth).accessibilityHidden(true)
            contents.frame(maxWidth: .infinity, alignment: .leading)
            if showsDisclosure {
                Image(systemName: "chevron.forward").foregroundStyle(.secondary)
                    .font(.caption.weight(.medium)).accessibilityHidden(true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: Self.minimumHeight)
        #if os(iOS)
        .padding(.vertical, 6)
        #else
        .padding(.vertical, 2)
        #endif
        .multilineTextAlignment(.leading)
        .contentShape(.rect)
        .padding(.horizontal, showBorders ? 6 : 0)
        .overlay {
            if showBorders {
                RoundedRectangle(cornerRadius: 8).stroke(.secondary).allowsHitTesting(false)
            }
        }
        #if os(macOS)
        .background(.primary.opacity(hovered ? 0.055 : 0), in: .rect(cornerRadius: 7).inset(by: -3))
        .onHover { hovered = $0 }
        #endif
    }
}

extension View {
    func rowTapTarget() -> some View {
        frame(minHeight: ProjectRow.minimumHeight).contentShape(.rect)
    }

    /// A link that is a whole row. A Mac draws a plain link as a push button outside a list.
    @ViewBuilder func rowLink() -> some View {
        #if os(macOS)
        buttonStyle(.plain)
        #else
        self
        #endif
    }
}

/// A button without a border that takes the height of a row and wraps long text.
struct TextRowStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            configuration.label
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .rowTapTarget()
        }
        .buttonStyle(.borderless)
    }
}

extension PrimitiveButtonStyle where Self == TextRowStyle {
    static var textRow: TextRowStyle { TextRowStyle() }
}

/// A web page something comes from, shown by its real host.
struct SourceLink: View {
    let url: URL
    let host: String

    init?(_ address: String?) {
        guard let address, let url = URL.externalHTTPS(address), let host = url.host() else { return nil }
        self.url = url
        self.host = host
    }

    var body: some View {
        Link(destination: url) {
            Label(host, systemImage: "arrow.up.right").labelStyle(.titleAndIcon)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .rowTapTarget()
        }
    }
}
