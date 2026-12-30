import Foundation

extension Widget {
    var clock: WidgetClock { .init(zone: zone.flatMap { TimeZone(identifier: $0) } ?? .current) }
}

/// Times and days as they are where the thing happens, not on this device.
struct WidgetClock {
    let zone: TimeZone
    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.timeZone = zone
        return calendar
    }
    func time(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = zone
        return date.formatted(style)
    }
    func isToday(_ date: Date) -> Bool { calendar.isDate(date, inSameDayAs: .now) }
    func day(_ date: Date) -> String {
        for (offset, name) in [(-1, "Yesterday"), (0, "Today"), (1, "Tomorrow")] {
            guard let other = calendar.date(byAdding: .day, value: offset, to: .now), calendar.isDate(date, inSameDayAs: other) else { continue }
            return String(localized: String.LocalizationValue(name))
        }
        var style = Date.FormatStyle.dateTime.weekday().day().month()
        style.timeZone = zone
        return date.formatted(style)
    }
    /// A day without a time, at noon in this zone.
    func day(_ text: String) -> String {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) else { return text }
        return day(date)
    }
    func moment(_ date: Date) -> String { isToday(date) ? time(date) : day(date) + " " + time(date) }

    static func number(_ value: Double, _ unit: String?, _ digits: Int?) -> String {
        [value.formatted(.number.precision(.fractionLength(digits ?? 0))), unit].compactMap(\.self).joined(separator: " ")
    }
    /// Nothing for a kind that a newer server sends.
    func text(_ value: WidgetValue?) -> String? {
        guard let value else { return nil }
        switch value.kind {
        case "time": return value.at.map { isToday($0) ? time($0) : day($0) }
        case "date": return value.date.map { day($0) }
        case "duration": return (value.seconds ?? 0).travelTime
        case "distance": return Measurement(value: Double(value.meters ?? 0), unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
        case "money":
            guard let currency = value.currency, let text = value.amount,
                  let amount = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
            let style = Decimal.FormatStyle.Currency(code: currency).presentation(.isoCode)
            return amount.formatted(style.precision(.fractionLength(amount.exponent >= 0 ? 0 : max(2, -amount.exponent))))
        case "number": return value.number.map { Self.number($0, value.unit, value.digits) }
        case "text": return value.text
        default: return nil
        }
    }
}

extension Int {
    /// "1 hr 6 min", and never less than a minute.
    var travelTime: String {
        Duration.seconds(Swift.max(60, self)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
