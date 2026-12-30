import SwiftUI

/// A search field inside a page.
struct SearchField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String
    @FocusState private var focused: Bool

    init(_ prompt: LocalizedStringKey, text: Binding<String>) {
        self.prompt = prompt
        _text = text
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text).textFieldStyle(.plain).focused($focused)
            if !text.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 11)
        .frame(minHeight: ProjectRow.minimumHeight)
        .background(.fill.tertiary, in: .capsule)
        .overlay { if focused { Capsule().strokeBorder(.tint, lineWidth: 2).allowsHitTesting(false) } }
    }
}

private struct SoftField: ViewModifier {
    @FocusState private var focused: Bool
    #if os(iOS)
    private static let inset: CGFloat = 11
    #else
    private static let inset: CGFloat = 7
    #endif

    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).focused($focused)
            .padding(.horizontal, 10).padding(.vertical, Self.inset)
            .background(.fill.tertiary, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.tint, lineWidth: 2).allowsHitTesting(false)
                }
            }
    }
}

extension View {
    /// Search for a page beside the conversation. On Mac the window's toolbar already searches chats.
    func pageSearch(text: Binding<String>, prompt: LocalizedStringKey) -> some View {
        #if os(iOS)
        searchable(text: text, prompt: Text(prompt))
        #else
        safeAreaBar(edge: .top) {
            SearchField(prompt, text: text).padding(.horizontal, 16).padding(.bottom, 8)
        }
        #endif
    }

    /// A filled field without a hard border.
    func softField() -> some View { modifier(SoftField()) }
}

extension String {
    /// What was typed, without the space around it.
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
