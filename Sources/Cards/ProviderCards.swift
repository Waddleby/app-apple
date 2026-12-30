import MapKit
import SwiftUI

private extension Forecast {
    static func symbol(_ sky: String, night: Bool = false) -> String {
        switch sky {
        case "clear": night ? "moon.stars.fill" : "sun.max.fill"
        case "partly_cloudy": night ? "cloud.moon.fill" : "cloud.sun.fill"
        case "fog": "cloud.fog.fill"
        case "drizzle": "cloud.drizzle.fill"
        case "rain": "cloud.rain.fill"
        case "sleet": "cloud.sleet.fill"
        case "snow": "cloud.snow.fill"
        case "thunderstorm": "cloud.bolt.rain.fill"
        case "wind": "wind"
        default: "cloud.fill"
        }
    }

    static func name(_ sky: String) -> String {
        ["clear": "Clear", "partly_cloudy": "Partly cloudy", "fog": "Fog", "drizzle": "Drizzle", "rain": "Rain", "sleet": "Sleet",
         "snow": "Snow", "thunderstorm": "Thunderstorm", "wind": "Windy"][sky] ?? "Cloudy"
    }

    var timeZone: TimeZone { TimeZone(identifier: zone) ?? .current }

    func clock(_ date: Date, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = timeZone
        return date.formatted(style)
    }
}

private func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }

/// The sky behind a forecast. Its colors are the same in light and dark mode, and white words stay readable on all of them.
private struct SkyBackdrop: View {
    let sky: String
    let night: Bool

    private var colors: [Color] {
        func shade(_ rgb: Int) -> Color {
            Color(.sRGB, red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
        }
        let open = ["clear", "partly_cloudy"].contains(sky)
        let pair = switch sky {
        case _ where night: open ? (0x0B1433, 0x293A70) : (0x171E2D, 0x333F57)
        case "clear", "partly_cloudy": (0x1C5599, 0x35659E)
        case "thunderstorm": (0x26283F, 0x4A4B6D)
        case "rain", "drizzle", "sleet": (0x2B3D56, 0x45607E)
        default: (0x3D4E63, 0x50657C)
        }
        return [shade(pair.0), shade(pair.1)]
    }
    var body: some View { LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom) }
}

/// A forecast as the provider reported it. The model chooses only whether to show it.
struct WeatherCard: View {
    let forecast: Forecast
    @Environment(\.openURL) private var openURL
    @Environment(\.cardPlace) private var place
    @Environment(\.dynamicTypeSize) private var type
    @State private var week = false
    @State private var hasMore = true
    private var first: Forecast.Point? { forecast.now ?? forecast.hours?.first }
    private let quiet = Color.white.opacity(0.86)

    var body: some View {
        let hours = forecast.hours ?? [], days = Array((forecast.days ?? []).prefix(7))
        // A call has room for one of the two.
        let choice = place == .call && !hours.isEmpty && days.count > 1
        VStack(alignment: .leading, spacing: 14) {
            // Apple Weather has no documented link to a place, so the app opens where it was.
            Button { if let url = URL(string: "weather://") { openURL(url) } } label: { header }
                .buttonStyle(.plain)
                .accessibilityHint("Opens Apple Weather")
            ForEach(Array((forecast.alerts ?? []).enumerated()), id: \.offset) { _, alert in warning(alert) }
            if choice {
                Picker("Forecast", selection: $week) {
                    Text("Next hours").tag(false)
                    Text("Next days").tag(true)
                }
                .pickerStyle(.segmented).buttonSizing(.flexible).labelsHidden()
            }
            if !hours.isEmpty && !(choice && week) {
                if !choice { Divider().overlay(.white.opacity(0.25)) }
                hourly(hours)
            }
            if days.count > 1 && (!choice || week) {
                if !choice { Divider().overlay(.white.opacity(0.25)) }
                daily(days)
            }
            credit
        }
        .padding(16)
        .foregroundStyle(.white)
        .background { SkyBackdrop(sky: first?.sky ?? day?.sky ?? "cloudy", night: first?.night == true) }
        .environment(\.colorScheme, .dark)
        .cardWidth()
    }

    private func hourly(_ hours: [Forecast.Point]) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 20) {
                ForEach(Array(hours.enumerated()), id: \.offset) { _, hour in
                    VStack(spacing: 6) {
                        Text(forecast.clock(hour.at, .dateTime.hour())).font(.footnote).foregroundStyle(quiet)
                        icon(hour.sky, night: hour.night == true).font(.title3).frame(minHeight: 26)
                        Text(degrees(hour.celsius)).font(.body.weight(.semibold)).monospacedDigit()
                        Text(hour.rainPercent >= 10 ? "\(hour.rainPercent)%" : " ").font(.footnote.weight(.semibold)).foregroundStyle(rain)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.never)
        .onScrollGeometryChange(for: Bool.self) { $0.contentSize.width - $0.visibleRect.maxX > 4 } action: { _, more in hasMore = more }
        // The edge fades while there is more to see.
        .mask {
            LinearGradient(stops: [.init(color: .black, location: 0.88), .init(color: hasMore ? .clear : .black, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .padding(.horizontal, -16)
    }

    private var rain: Color { Color(red: 0.8, green: 0.92, blue: 1) }

    private var header: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: forecast.place).font(.title3.bold())
                // Without current conditions the card is about another day.
                if forecast.now == nil, let date = first?.at ?? day.flatMap({ try? Date($0.date + "T12:00:00Z", strategy: .iso8601) }) {
                    Text(forecast.clock(date, .dateTime.weekday(.wide).day().month())).foregroundStyle(quiet)
                }
                if let sky = first?.sky ?? day?.sky { Text(verbatim: Forecast.name(sky)).foregroundStyle(quiet) }
                if let day { Text("High \(degrees(day.high)), low \(degrees(day.low))").font(.subheadline).foregroundStyle(quiet) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12) {
                if let sky = first?.sky ?? day?.sky { icon(sky, night: first?.night == true).font(.largeTitle) }
                if let lead = forecast.now?.celsius ?? (first == nil ? day?.high : nil) {
                    Text(degrees(lead)).font(.largeTitle.scaled(by: 1.6).weight(.medium)).monospacedDigit().fixedSize()
                }
            }
        }
        .contentShape(.rect)
    }

    /// The day the card is about, on the calendar of that place.
    private var day: Forecast.Day? {
        guard let first else { return forecast.days?.first }
        let date = first.at.formatted(Date.ISO8601FormatStyle(timeZone: forecast.timeZone).year().month().day())
        return forecast.days?.first { $0.date == date } ?? forecast.days?.first
    }

    private func icon(_ sky: String, night: Bool = false) -> some View {
        Image(systemName: Forecast.symbol(sky, night: night)).symbolRenderingMode(.multicolor)
            .foregroundStyle(.white).accessibilityLabel(Forecast.name(sky))
    }

    @ViewBuilder private func warning(_ alert: Forecast.Alert) -> some View {
        let label = Label {
            Text(verbatim: alert.title + (alert.until.map { " until " + forecast.clock($0, .dateTime.weekday().hour().minute()) } ?? ""))
        } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            .font(.callout.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 10).background(.black.opacity(0.2), in: .rect(cornerRadius: 12))
        if let link = alert.link, link.scheme == "https", let host = link.host(), host == "apple.com" || host.hasSuffix(".apple.com") {
            Link(destination: link) { label }.buttonStyle(.plain)
        } else {
            label
        }
    }

    private func daily(_ days: [Forecast.Day]) -> some View {
        let low = days.map(\.low).min() ?? 0, span = max(1, (days.map(\.high).max() ?? 1) - low)
        return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
            ForEach(days, id: \.date) { day in
                GridRow {
                    Text(verbatim: weekday(day.date)).fontWeight(.medium)
                    icon(day.sky).frame(width: 30)
                    Text(day.rainPercent >= 10 ? "\(day.rainPercent)%" : "").font(.footnote.weight(.semibold)).foregroundStyle(rain).fixedSize()
                    Text(degrees(day.low)).foregroundStyle(quiet).gridColumnAlignment(.trailing).frame(maxWidth: type < .xxLarge ? nil : .infinity, alignment: .trailing)
                    // Large numbers need the room, and they say the same.
                    if type < .xxLarge {
                        let now = day == days.first ? forecast.now?.celsius : nil
                        TemperatureRange(start: (day.low - low) / span, end: (day.high - low) / span, now: now.map { ($0 - low) / span })
                    }
                    Text(degrees(day.high)).fontWeight(.medium).gridColumnAlignment(.trailing)
                }
                .monospacedDigit()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(weekday(day.date)), \(Forecast.name(day.sky)), \(day.rainPercent) percent chance of rain, low \(degrees(day.low)), high \(degrees(day.high))")
            }
        }
    }

    private func weekday(_ date: String) -> String {
        guard let day = try? Date(date + "T12:00:00Z", strategy: .iso8601) else { return date }
        var style = Date.FormatStyle.dateTime.weekday()
        style.timeZone = .gmt
        return day.formatted(style)
    }

    // Apple requires its mark and the link to its sources beside the data.
    @ViewBuilder private var credit: some View {
        if forecast.provider == "apple", let url = URL(string: "https://weatherkit.apple.com/legal-attribution.html") {
            Link(destination: url) { Text("\(Image(systemName: "apple.logo")) Weather") }.font(.footnote).foregroundStyle(.white)
                .accessibilityLabel("Apple Weather, data sources")
        } else if let url = URL(string: "https://open-meteo.com/") {
            Link("Open-Meteo", destination: url).font(.footnote).foregroundStyle(quiet)
        }
    }
}

/// One day's temperatures on the scale of the whole week. The dot is the temperature now.
private struct TemperatureRange: View {
    let start, end: Double
    let now: Double?

    var body: some View {
        GeometryReader { box in
            let width = box.size.width
            Capsule().fill(.black.opacity(0.22))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(.linearGradient(colors: [Color(red: 0.56, green: 0.82, blue: 1), Color(red: 1, green: 0.83, blue: 0.42)],
                                              startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(5, width * (end - start))).padding(.leading, width * start)
                }
                .overlay(alignment: .leading) {
                    if let now {
                        Circle().fill(.white).stroke(.black.opacity(0.35), lineWidth: 1.5).frame(width: 9, height: 9)
                            .padding(.leading, max(0, width * min(1, max(0, now)) - 4.5))
                    }
                }
        }
        .frame(height: 5).accessibilityHidden(true)
    }
}
