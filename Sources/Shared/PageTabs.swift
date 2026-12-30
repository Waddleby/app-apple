import SwiftUI

/// Switches between views of a page. One look for all of them on Mac, and the system's on iPhone and iPad.
struct PageTabs<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, name: String)]
    /// Marks a tab with something waiting in it.
    var badge: Value?

    init(_ title: String, selection: Binding<Value>, badge: Value? = nil, _ options: [(value: Value, name: String)]) {
        self.title = title
        _selection = selection
        self.badge = badge
        self.options = options
    }

    var body: some View {
        #if os(macOS)
        ViewThatFits(in: .horizontal) {
            bar(compact: false).fixedSize()
            bar(compact: true).fixedSize()
            ScrollViewReader { proxy in
                ScrollView(.horizontal) { bar(compact: true) }
                    .scrollIndicators(.hidden)
                    .onChange(of: selection, initial: true) { _, tab in proxy.scrollTo(tab, anchor: .center) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .accessibilityLabel(title)
        #else
        Picker(title, selection: $selection) {
            ForEach(options, id: \.value) { Text($0.name).tag($0.value) }
        }
        .pickerStyle(.tabs).labelsHidden()
        #endif
    }

    #if os(macOS)
    private func bar(compact: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { tab in
                let selected = selection == tab.value
                Button { selection = tab.value } label: {
                    HStack(spacing: 4) {
                        Text(tab.name).font((compact ? Font.caption : .callout).weight(.semibold))
                        if badge == tab.value { Circle().fill(.tint).frame(width: 6, height: 6) }
                    }
                    .foregroundStyle(selected ? .primary : .secondary)
                    .fixedSize()
                    .padding(.horizontal, compact ? 6 : 11).frame(minHeight: 28)
                    .contentShape(.capsule)
                    .background {
                        if selected {
                            Capsule().fill(Color(nsColor: .labelColor).opacity(0.17)).glassEffect(.regular, in: .capsule)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityValue(badge == tab.value ? "Needs you" : "")
                .id(tab.value)
            }
        }
    }
    #endif
}

/// Tabs where they fit, or else a menu with the same choices.
struct TabsOrMenu<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, name: String)]
    var menuOnly = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !menuOnly && !typeSize.isAccessibilitySize {
                PageTabs(title, selection: $selection, options)
            }
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.name).tag($0.value) }
            }
            .labelsHidden().pickerStyle(.menu)
        }
    }
}
