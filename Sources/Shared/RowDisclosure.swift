import SwiftUI

/// The whole row opens it, with the chevron at the end like every other row.
struct RowDisclosure: DisclosureGroupStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { configuration.isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    configuration.label.fontWeight(.medium).foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.forward").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0)).accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .rowTapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
            if configuration.isExpanded { configuration.content }
        }
    }
}
