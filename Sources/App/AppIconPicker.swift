import SwiftUI

/// The icons in the app. Each raw value is the name of an Icon Composer file next to this one.
enum AppIcon: String, CaseIterable, Identifiable {
    case face = "AppIcon", sunrise = "Sunrise", ice = "Ice"

    var id: Self { self }
    var title: String {
        switch self {
        case .face: "Face"
        case .sunrise: "Sunrise"
        case .ice: "Ice"
        }
    }

    #if os(macOS)
    private static let key = "appIcon"

    static var current: AppIcon { UserDefaults.standard.string(forKey: key).flatMap(Self.init) ?? .face }

    /// macOS has no alternate icons. An app can only replace its Dock icon while it is running, so this
    /// runs again at every launch. The default icon stays with the system, which adapts it to the Dock.
    static func restore() {
        NSApplication.shared.applicationIconImage = current == .face ? nil : NSImage(named: current.rawValue)
    }

    func use() async throws {
        UserDefaults.standard.set(rawValue, forKey: Self.key)
        Self.restore()
    }
    #else
    static var current: AppIcon { UIApplication.shared.alternateIconName.flatMap(Self.init) ?? .face }

    func use() async throws {
        try await UIApplication.shared.setAlternateIconName(self == .face ? nil : rawValue)
    }
    #endif
}

struct AppIconPicker: View {
    @State private var selected = AppIcon.current
    @State private var changing = false
    @State private var failed = false
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row {
                ForEach(AppIcon.allCases) { icon in
                    Button { choose(icon) } label: { choice(icon) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(icon.title)
                        .accessibilityAddTraits(icon == selected ? .isSelected : [])
                }
            }
            if failed {
                Text("Couldn’t change the icon. Try again.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("App icon")
    }

    /// Large text needs the full width for a name, so the icons go below each other.
    private var stacked: Bool { textSize.isAccessibilitySize }
    private var row: AnyLayout {
        stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
    }

    private func choice(_ icon: AppIcon) -> some View {
        let layout = stacked ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 8))
        return layout {
            Image(icon.rawValue + "Preview")
                .resizable().scaledToFit()
                .frame(width: 64, height: 64)
            HStack(spacing: 4) {
                Image(systemName: icon == selected ? "checkmark.circle.fill" : "circle")
                Text(icon.title)
            }
            .font(.subheadline)
            .foregroundStyle(icon == selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
        .frame(maxWidth: .infinity, alignment: stacked ? .leading : .center)
        .contentShape(.rect)
    }

    private func choose(_ icon: AppIcon) {
        guard icon != selected, !changing else { return }
        changing = true
        Task {
            do {
                try await icon.use()
                failed = false
            } catch {
                failed = true
            }
            selected = .current
            changing = false
        }
    }
}
