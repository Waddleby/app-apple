import MapKit
import SwiftUI

/// Places on a map, numbered like the list below it. A tap in the list moves the map there.
struct PlacesCard: View {
    let widget: Widget
    let places: [WidgetPoint]
    private var title: String { widget.title }
    /// The list below the map says more about the same places.
    private var rows: [(point: WidgetPoint, detail: String?, directions: URL?)] {
        var items: [WidgetItem] = []
        for case .list(let list) in widget.blocks { items = list.items }
        return places.enumerated().map { index, point in
            let item = items.indices.contains(index) ? items[index] : nil
            return (point, item?.detail, item?.link?.address)
        }
    }
    @State private var camera = MapCameraPosition.automatic
    @State private var picked: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                ForEach(rows.enumerated(), id: \.offset) { index, row in
                    Marker(row.point.name, monogram: Text("\(index + 1)"), coordinate: row.point.coordinate).tint(index == picked ? .orange : .blue)
                }
            }
            .mapStyle(.standard(elevation: .flat))
            .frame(height: 200)
            .accessibilityLabel("Map of \(title)")
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(rows.enumerated(), id: \.offset) { index, row in
                    PlaceRow(number: index + 1, name: row.point.name, detail: row.detail, directions: row.directions, picked: index == picked) { show(index) }
                    if index < rows.count - 1 { Divider() }
                }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
        }
        .cardSurface()
        .onAppear {
            // One place alone would fill the map with a single house.
            if places.count == 1 { camera = .region(near(places[0].coordinate)) }
        }
    }

    private func near(_ point: CLLocationCoordinate2D) -> MKCoordinateRegion {
        MKCoordinateRegion(center: point, latitudinalMeters: 900, longitudinalMeters: 900)
    }

    private func show(_ index: Int) {
        let point = places[index].coordinate
        withAnimation(reduceMotion ? nil : .default) {
            picked = picked == index ? nil : index
            camera = picked == nil && places.count > 1 ? .automatic : .region(near(point))
        }
    }
}

private struct PlaceRow: View {
    let number: Int
    let name: String
    let detail: String?
    let directions: URL?
    let picked: Bool
    @ScaledMetric(relativeTo: .footnote) private var badge: CGFloat = 26
    let show: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: show) {
                HStack(spacing: 10) {
                    Text("\(number)").font(.footnote.bold()).monospacedDigit().foregroundStyle(.white)
                        .frame(width: badge, height: badge).background(picked ? .orange : .blue, in: .circle).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: name).fontWeight(.semibold)
                        if let detail { Text(verbatim: detail).font(.subheadline).quietWords() }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .multilineTextAlignment(.leading)
                #if os(iOS)
                .frame(minHeight: 44)
                #endif
                .contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityHint("Shows it on the map").accessibilityAddTraits(picked ? .isSelected : [])
            if let directions {
                Link(destination: directions) { Label("Directions to \(name)", systemImage: "arrow.triangle.turn.up.right.diamond.fill").labelStyle(.iconOnly) }
                    .buttonStyle(CardButtonStyle(round: true)).help("Directions in Apple Maps")
            }
        }
        .padding(.vertical, 6)
    }
}

extension WidgetPoint {
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
