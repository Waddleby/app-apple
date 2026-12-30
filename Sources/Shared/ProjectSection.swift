import SwiftUI

struct ProjectSection<Content: View>: View {
    let title: String
    let note: String?
    @ViewBuilder let content: () -> Content

    init(_ title: String, note: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.note = note
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptivePair(alignment: .firstTextBaseline, stacked: 3, gap: 8) {
                Text(title).font(.headline)
            } trailing: {
                if let note { Text(note).font(.subheadline).foregroundStyle(.secondary) }
            }
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: content()) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Divider() }
                        row.padding(.vertical, 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .modifier(InspectorCard())
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
