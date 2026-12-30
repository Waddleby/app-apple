import SwiftUI

/// A label with its value at the other end of the line, or below it when they don't fit.
struct DetailFieldStyle: LabeledContentStyle {
    var spacing: CGFloat = 12
    /// How strong the label is. Without a style it looks like the text around it.
    var label: HierarchicalShapeStyle? = .secondary
    var stackedLabel: HierarchicalShapeStyle? = .secondary

    func makeBody(configuration: Configuration) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: spacing) {
                styled(configuration.label, label)
                Spacer(minLength: 0)
                configuration.content
            }
            VStack(alignment: .leading, spacing: 3) {
                styled(configuration.label, stackedLabel)
                configuration.content
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func styled(_ label: some View, _ style: HierarchicalShapeStyle?) -> some View {
        if let style { label.foregroundStyle(style) } else { label }
    }
}
