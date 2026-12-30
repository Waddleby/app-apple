import SwiftUI

/// The Mac sheet fits short content and keeps its controls outside the
/// scrolling area. On iPhone the same actions live in the system toolbar.
struct ProjectSheet<Content: View, Actions: View>: View {
    let title: String
    var width: CGFloat = 540
    var preferredHeight: CGFloat = 320
    var resizable = false
    var place = DetailPlace.sheet
    /// False when the item has its own message field, or takes no messages.
    var composes = true
    @ViewBuilder let content: (ScrollViewProxy) -> Content
    @ViewBuilder let actions: () -> Actions
    @Environment(\.dismiss) private var dismiss
    @Environment(Model.self) private var model: Model?
    @Environment(\.hidesConversation) private var hidesConversation
    #if os(macOS)
    @State private var height: CGFloat = 430
    #endif

    private var page: some View {
        ScrollViewReader { proxy in
            ScrollView {
                content(proxy)
                    .frame(maxWidth: resizable ? 960 : 620, alignment: .leading)
                    .padding(22)
                    #if os(macOS)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = ceil($0) }
                    #endif
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .disclosureGroupStyle(RowDisclosure())
        .background { if place != .overChat { Color.panel.ignoresSafeArea() } }
    }

    var body: some View {
        if place == .beside { pane } else { sheet }
    }

    /// Next to the conversation there is no sheet to close. The conversation's toolbar does that.
    @ViewBuilder private var pane: some View {
        #if os(macOS)
        if Actions.self == EmptyView.self {
            page
        } else {
            page.safeAreaBar(edge: .bottom) {
                HStack(spacing: 10) { actions(); Spacer(minLength: 0) }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        #else
        page.toolbar { ToolbarItemGroup(placement: .primaryAction) { actions() } }
        #endif
    }

    @ViewBuilder private var sheet: some View {
        #if os(macOS)
        // A document can finish loading or change editions while the sheet
        // is presented. Keep the viewport flexible and the footer reachable.
        page
            .safeAreaBar(edge: .bottom) {
                HStack(spacing: 10) {
                    actions()
                    Spacer(minLength: 12)
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                .controlSize(.large)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20).padding(.vertical, 14)
            }
        .frame(minHeight: resizable ? 360 : 220, idealHeight: resizable ? preferredHeight + 60 : min(546, max(preferredHeight, height) + 60),
               maxHeight: resizable ? .infinity : 546)
        .frame(minWidth: resizable ? 440 : width, idealWidth: width, maxWidth: resizable ? .infinity : width)
        .modifier(SheetSizing(resizable: resizable))
        #else
        NavigationStack {
            page
                .safeAreaBar(edge: .bottom) {
                    VStack(spacing: 0) {
                        #if os(iOS)
                        if place == .overChat && hidesConversation { CallDock() }
                        #endif
                        if place == .overChat, composes, let model, let server = model.server, model.canCompose {
                            MessageComposer(server: server).chatColumn().padding(.vertical, 8)
                        }
                    }
                }
                .navigationTitle(title).inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                    ToolbarItemGroup(placement: .primaryAction) { actions() }
                }
        }
        .withinDisplayRegion()
        #endif
    }
}

#if os(macOS)
private struct SheetSizing: ViewModifier {
    let resizable: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if resizable { content }
        else { content.presentationSizing(.fitted.sticky(horizontal: false, vertical: true)) }
    }
}
#endif

/// Let the disclosure finish laying out its children before scrolling.
/// A short sheet may otherwise leave all of the new rows below the footer.
struct ProjectDisclosure<Title: View, Content: View>: View {
    let scroll: ScrollViewProxy
    @ViewBuilder let content: () -> Content
    @ViewBuilder let label: () -> Title
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @Namespace private var location

    var body: some View {
        DisclosureGroup(isExpanded: Binding(get: { expanded }, set: setExpanded), content: content) {
            label()
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                #if os(iOS)
                .frame(maxWidth: .infinity, minHeight: ProjectRow.minimumHeight, alignment: .leading)
                .contentShape(.rect)
                #endif
        }
        .padding(.top, 5)
        .id(location)
        .onDisappear { expanded = false }
    }

    private func setExpanded(_ next: Bool) {
        let motion: Animation? = reduceMotion ? nil : .snappy
        withAnimation(motion, completionCriteria: .removed) {
            expanded = next
        } completion: {
            if next && expanded {
                withAnimation(motion) { scroll.scrollTo(location, anchor: .top) }
            }
        }
    }
}

struct ProjectField: View {
    let name: String
    let value: String

    private let emphasizeValue: Bool

    init(_ name: String, _ value: String, emphasizeValue: Bool = true) {
        self.emphasizeValue = emphasizeValue
        self.name = name
        self.value = value
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: name).foregroundStyle(emphasizeValue ? .secondary : .primary).fixedSize()
                Spacer(minLength: 14)
                Text(verbatim: value).foregroundStyle(emphasizeValue ? .primary : .secondary).fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: name).fontWeight(.medium).foregroundStyle(emphasizeValue ? .secondary : .primary)
                Text(verbatim: value).foregroundStyle(emphasizeValue ? .primary : .secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}
