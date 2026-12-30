import SwiftUI

/// A page of settings. On Mac it looks like Settings in Messages and Mail: what a group is about on
/// the left, with a colon, and its checkboxes and buttons on the right. Notes go below in grey.
struct SettingsForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        #if os(macOS)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(sections: content) { section in
                    HStack(alignment: .firstTextBaseline, spacing: SettingsColumn.gap) {
                        HStack(spacing: 0) {
                            if !section.header.isEmpty {
                                section.header
                                Text(":")
                            }
                        }
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: SettingsColumn.label, alignment: .trailing)
                        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                        VStack(alignment: .leading, spacing: 9) {
                            section.content
                            if !section.footer.isEmpty {
                                section.footer.font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(24)
        }
        .toggleStyle(.checkbox)
        #else
        Form { content }.formStyle(.grouped)
        #endif
    }
}

#if os(macOS)
/// A named value takes its name to the left column, next to the names of the groups.
/// Not for a page with checkboxes: they draw their own label with this style.
struct SettingsColumn: LabeledContentStyle {
    static let label: CGFloat = 138, gap: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Self.gap) {
            HStack(spacing: 0) { configuration.label; Text(":") }
                .frame(width: Self.label, alignment: .trailing)
            configuration.content.foregroundStyle(.primary)
        }
        .padding(.leading, -(Self.label + Self.gap))
        .accessibilityElement(children: .combine)
    }
}
#endif
