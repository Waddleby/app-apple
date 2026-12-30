import SwiftUI

extension ContainerValues {
    /// A row with its own surface needs no line around it. The Mac list rebuilds its rows, so it has to be told.
    @Entry var isCard = false
}

struct WorkList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        #if os(macOS)
            // Cards on a grey page, the way iPhone and iPad group a list. Only the reading column is capped.
            GeometryReader { bounds in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(sections: content) { section in
                            if !section.header.isEmpty {
                                section.header.font(.headline)
                                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                                    .accessibilityAddTraits(.isHeader)
                                    .padding(.horizontal, 14).padding(.bottom, 7)
                            }
                            let rows = section.content
                            ForEach(rows) { row in
                                if row.containerValues.isCard {
                                    row.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
                                } else {
                                    row.modifier(CardRow(first: row.id == rows.first?.id, last: row.id == rows.last?.id))
                                }
                            }
                            if !section.footer.isEmpty {
                                section.footer.font(.subheadline).foregroundStyle(.secondary)
                                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 14).padding(.top, 7)
                            }
                            Color.clear.frame(height: 20)
                        }
                    }
                    .padding(.horizontal, max(16, (bounds.size.width - 624) / 2)).padding(.vertical, 12)
                }
            }
            .background(Color.panel.ignoresSafeArea())
        #else
            GeometryReader { bounds in
                List { content }
                    .listStyle(.insetGrouped)
                    .listSectionSpacing(.compact)
                    .contentMargins(.horizontal, max(16, (bounds.size.width - 624) / 2), for: .scrollContent)
            }
        #endif
    }
}

#if os(macOS)
/// One row of a grouped card. Each row draws its own part, so a long section stays lazy.
private struct CardRow: ViewModifier {
    let first, last: Bool

    func body(content: Content) -> some View {
        let top: CGFloat = first ? 14 : 0, bottom: CGFloat = last ? 14 : 0
        content
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: .rect(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom,
                                              topTrailingRadius: top, style: .continuous))
            .overlay(alignment: .bottom) { if !last { Divider().padding(.leading, 14) } }
    }
}
#endif
