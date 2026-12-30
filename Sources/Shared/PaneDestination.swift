import SwiftUI

extension EnvironmentValues {
    /// True in the Mac pane beside a conversation. Its toolbar already has a Back button.
    @Entry var inPane = false
}

extension View {
    /// A page opened inside For You, Tasks, Activity, Artifacts or details.
    func paneDestination() -> some View { modifier(PaneDestination()) }
}

private struct PaneDestination: ViewModifier {
    @Environment(\.inPane) private var inPane

    func body(content: Content) -> some View {
        #if os(macOS)
        content.navigationBarBackButtonHidden(inPane)
        #else
        content
        #endif
    }
}
