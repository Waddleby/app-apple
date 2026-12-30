import Foundation

extension WebMonitor {
    var live: Bool { status == "active" || status == "paused" }
    var numeric: Bool { threshold != nil && compare != "changed" && compare != "available" }

    var condition: String {
        let amount = formatted(threshold)
        return switch compare {
        case "below": "Below " + amount
        case "at_most": "At most " + amount
        case "above": "Above " + amount
        case "at_least": "At least " + amount
        case "available": "When available"
        default: "When the value changes"
        }
    }

    var label: String {
        if running { return "Checking now" }
        return switch status {
        case "active": "Watching"
        case "paused": "Paused"
        case "stopped": "Stopped"
        case "expired": "Ended"
        case "resolved": "Task closed"
        case "met": "Target reached"
        default: "Waiting"
        }
    }

    var unverified: Bool { history?.first?.reason == "unverified" || reason == "unverified" }

    var policy: String {
        if !self.repeat { return "Stop after the first match" }
        if compare == "changed" { return "Notify on each change" }
        return "Notify when the condition becomes true again"
    }

    func formatted(_ amount: String?) -> String {
        guard let amount, !amount.isEmpty else { return "No verified reading" }
        if compare == "available" {
            return switch amount {
            case "yes": "Available"
            case "no": "Unavailable"
            default: "No verified reading"
            }
        }
        guard numeric, let unit, !unit.isEmpty else { return amount }
        let number = Decimal(sent: amount)?.formatted(.number.precision(.fractionLength(0...4))) ?? amount
        if unit.count == 3 && unit == unit.uppercased() { return unit + " " + number }
        return number + (unit == "%" ? "" : " ") + unit
    }

    /// An unverified check must not turn a previous value into a new quote.
    var lastVerified: Reading? {
        history?.first { $0.reason != "unverified" && $0.value?.isEmpty == false }
    }

    struct Point: Identifiable {
        let id: String
        let at: Date
        let amount: Double
        let formatted: String
        let segment: Int
    }

    var points: [Point] {
        guard numeric else { return [] }
        var segment = 0
        return (history ?? []).reversed().compactMap { row in
            guard row.reason != "unverified", let value = row.value, let amount = Double(value), amount.isFinite else {
                segment += 1
                return nil
            }
            return Point(id: row.id, at: row.at, amount: amount, formatted: formatted(value), segment: segment)
        }
    }
}
