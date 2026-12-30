import Charts
import MapKit
import SwiftUI

struct WidgetBars: View {
    let bars: [WidgetChart.Bar]
    let clock: WidgetClock
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let most = bars.map { abs($0.size) }.max() ?? 0
        Group {
            if type.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(bars.enumerated(), id: \.offset) { _, bar in
                        VStack(alignment: .leading, spacing: 4) { name(bar); amount(bar); track(bar, most) }.accessibilityElement(children: .combine)
                    }
                }
            } else {
                Grid(alignment: .leading, horizontalSpacing: 11, verticalSpacing: 8) {
                    ForEach(bars.enumerated(), id: \.offset) { _, bar in
                        GridRow { name(bar); track(bar, most).frame(minWidth: 60); amount(bar).fixedSize().gridColumnAlignment(.trailing) }
                            .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .font(.subheadline)
    }

    private func name(_ bar: WidgetChart.Bar) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: bar.label)
            if let detail = bar.detail { Text(verbatim: detail).font(.footnote).quietWords() }
        }
    }
    private func amount(_ bar: WidgetChart.Bar) -> some View {
        Text(verbatim: clock.text(bar.value) ?? "").fontWeight(.semibold).monospacedDigit()
    }
    private func track(_ bar: WidgetChart.Bar, _ most: Double) -> some View {
        GeometryReader { box in
            Capsule().fill(.quaternary).overlay(alignment: .leading) { Capsule().fill(.tint).frame(width: most > 0 ? box.size.width * abs(bar.size) / most : 0) }
        }
        .frame(height: 10).accessibilityHidden(true)
    }
}

struct WidgetLine: View {
    let chart: WidgetChart
    let clock: WidgetClock

    private struct Reading { let at: Date; let value: Double; let part: Int }
    var body: some View {
        let points = chart.points ?? [], known = points.filter { $0.value != nil }
        let low = known.compactMap { $0.low ?? $0.value }.min() ?? 0, high = known.compactMap { $0.high ?? $0.value }.max() ?? 0
        let room = max((high - low) * 0.08, 0.01)
        if let last = known.last, let value = last.value, let from = points.first?.at, let to = points.last?.at {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Chart {
                        ForEach([low, high], id: \.self) { RuleMark(y: .value("Limit", $0)).foregroundStyle(.quaternary).lineStyle(.init(lineWidth: 1, dash: [3, 4])) }
                        ForEach(readings(points), id: \.at) { reading in
                            AreaMark(x: .value("Time", reading.at), yStart: .value("Base", low - room), yEnd: .value("Value", reading.value),
                                     series: .value("Part", reading.part))
                                .foregroundStyle(.tint.opacity(0.12))
                            LineMark(x: .value("Time", reading.at), y: .value("Value", reading.value), series: .value("Part", reading.part))
                                .foregroundStyle(.tint).lineStyle(.init(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        }
                        PointMark(x: .value("Time", last.at), y: .value("Value", value)).foregroundStyle(.tint).symbolSize(60)
                    }
                    .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
                    .chartYScale(domain: low - room...high + room).chartXScale(domain: from...to)
                    .frame(height: 104)
                    VStack(alignment: .trailing) {
                        Text(verbatim: text(high))
                        Spacer(minLength: 0)
                        Text(verbatim: text(low))
                    }
                    .frame(height: 104).fixedSize(horizontal: true, vertical: false)
                }
                TimeAxis(from: from, to: to, clock: clock)
            }
            .font(.footnote).monospacedDigit().quietWords()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Last \(text(value)) at \(clock.moment(last.at)), lowest \(text(low)), highest \(text(high))")
        }
    }
    private func text(_ value: Double) -> String { WidgetClock.number(value, chart.unit, chart.digits) }
    /// A missing reading starts a new part, so the gap stays a gap.
    private func readings(_ points: [WidgetChart.Moment]) -> [Reading] {
        var part = 0
        return points.compactMap { point in
            guard let value = point.value else { part += 1; return nil }
            return Reading(at: point.at, value: value, part: part)
        }
    }
}

private struct TimeAxis: View {
    let from, to: Date
    let clock: WidgetClock
    var body: some View {
        HStack {
            Text(verbatim: clock.moment(from))
            Spacer()
            if abs(to.timeIntervalSinceNow) < 120 { Text("Now") } else { Text(verbatim: clock.moment(to)) }
        }
    }
}

struct WidgetSpans: View {
    let chart: WidgetChart
    let clock: WidgetClock
    @Environment(\.colorScheme) private var scheme
    @Environment(\.cardPlace) private var place

    /// Dark enough to stand out from the bar behind it.
    private func color(_ tone: String?) -> AnyShapeStyle {
        guard let color = toneColor(tone), tone != "info" else { return AnyShapeStyle(.tint) }
        return AnyShapeStyle(scheme == .light && place == .chat ? color.mix(with: .black, by: 0.25) : color)
    }
    var body: some View {
        let spans = chart.spans ?? []
        if let from = chart.from, let to = chart.to {
            let length = to.timeIntervalSince(from)
            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { box in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.quaternary)
                        ForEach(spans.enumerated(), id: \.offset) { _, span in
                            RoundedRectangle(cornerRadius: 3).fill(color(span.tone))
                                .frame(width: max(3, box.size.width * span.to.timeIntervalSince(span.from) / length))
                                .offset(x: box.size.width * span.from.timeIntervalSince(from) / length)
                        }
                    }
                }
                .frame(height: 24).clipShape(.rect(cornerRadius: 7))
                TimeAxis(from: from, to: to, clock: clock)
                HStack(spacing: 14) {
                    ForEach(names(spans), id: \.0) { name, tone in key(name, color(tone)) }
                    if let rest = chart.rest { key(rest, AnyShapeStyle(.quaternary)) }
                }
            }
            .font(.footnote).monospacedDigit().quietWords()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(spans))
        }
    }
    private func spoken(_ spans: [WidgetChart.Span]) -> String {
        if spans.isEmpty { return "\(chart.rest ?? "") all the time" }
        return spans.map { "\($0.label) from \(clock.time($0.from)) to \(clock.time($0.to))" }.joined(separator: ", ")
    }
    private func names(_ spans: [WidgetChart.Span]) -> [(String, String?)] {
        var seen: [(String, String?)] = []
        for span in spans where !seen.contains(where: { $0.0 == span.label }) { seen.append((span.label, span.tone)) }
        return seen
    }
    private func key(_ name: String, _ style: AnyShapeStyle) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 3).fill(style).stroke(.tertiary, lineWidth: 0.5).frame(width: 10, height: 10); Text(verbatim: name) }
    }
}

/// A route on a map you can move. The button below continues in Apple Maps.
struct RouteMap: View {
    let route: WidgetRoute
    @Environment(\.cardPlace) private var place

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Map(interactionModes: [.pan, .zoom]) {
                if let path = route.path, path.count > 1 {
                    MapPolyline(coordinates: path.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) })
                        .stroke(.blue, style: .init(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
                Marker(route.from.name, systemImage: "circle.fill", coordinate: route.from.coordinate).tint(.gray)
                Marker(route.to.name, coordinate: route.to.coordinate).tint(.red)
            }
            .mapStyle(.standard(elevation: .flat))
            .frame(height: place == .call ? 140 : 170)
            .accessibilityLabel("Map from \(route.from.name) to \(route.to.name)")
            if route.provider == "openrouteservice", let url = URL(string: "https://www.openstreetmap.org/copyright") {
                Link("OpenStreetMap contributors", destination: url).font(.caption).quietWords().padding(.horizontal, cardInset).padding(.top, 6)
            }
        }
    }
}
