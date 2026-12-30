import SwiftUI

/// Side by side where there is room, or else below each other.
struct AdaptiveRow<Content: View>: View {
    var spacing, stacked: CGFloat?
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing) { content }.fixedSize()
            VStack(alignment: .leading, spacing: stacked) { content }
        }
    }
}

/// Two parts at the ends of a line, or below each other when they don't fit.
struct AdaptivePair<Leading: View, Trailing: View>: View {
    var alignment = VerticalAlignment.center
    var spacing, stacked: CGFloat?
    /// The least space between them, next to the spacing.
    var gap: CGFloat = 0
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: alignment, spacing: spacing) {
                leading.fixedSize()
                Spacer(minLength: gap)
                trailing.fixedSize()
            }
            VStack(alignment: .leading, spacing: stacked) { leading; trailing }
        }
    }
}
