import Foundation

/// What a connector or Pip shows under a reply, made of a few blocks. It carries no command.
struct Widget: Decodable, Equatable {
    struct Status: Decodable, Equatable {
        let text: String
        var tone: String?
        var since, until: Date?
    }
    struct Source: Decodable, Equatable {
        let name: String
        var account: String?
        var checkedAt: Date?
    }
    let key, symbol, title, summary: String
    var detail, zone: String?
    var lead: WidgetValue?
    var status: Status?
    var blocks: [WidgetBlock] = []
    /// A newer server sent something this app can't draw.
    var incomplete = false
    var links: [WidgetLink] = []
    var source: Source?
    var text: [String] = []

    private enum Keys: CodingKey { case key, symbol, title, summary, detail, zone, lead, status, blocks, links, source, text }
    init(from decoder: Decoder) throws {
        let box = try? decoder.container(keyedBy: Keys.self)
        func words(_ name: Keys) -> String { (try? box?.decode(String.self, forKey: name)) ?? "" }
        key = words(.key)
        title = words(.title)
        summary = words(.summary)
        symbol = words(.symbol)
        detail = try? box?.decode(String.self, forKey: .detail)
        zone = try? box?.decode(String.self, forKey: .zone)
        lead = try? box?.decode(WidgetValue.self, forKey: .lead)
        status = try? box?.decode(Status.self, forKey: .status)
        source = try? box?.decode(Source.self, forKey: .source)
        text = (try? box?.decode([String].self, forKey: .text)) ?? []
        links = ((try? box?.decode([Loose<WidgetLink>].self, forKey: .links)) ?? []).compactMap(\.part)
        let parts = (try? box?.decode([Loose<WidgetBlock>].self, forKey: .blocks)) ?? []
        blocks = parts.compactMap(\.part)
        incomplete = blocks.count < parts.count
    }

    var valid: Bool { !key.isEmpty && !title.isEmpty && !summary.isEmpty }
    /// The newest state the server knows.
    func current(in workspace: ChatWorkspace?) -> Widget { workspace?.widgets?.first { $0.key == key } ?? self }
}

enum WidgetBlock: Decodable, Equatable {
    case text(String), facts([WidgetFact]), list(WidgetList), chart(WidgetChart), map(WidgetMap), forecast(Forecast), trips(Journeys), pictures([WidgetPicture])

    private enum Keys: CodingKey { case type, text, items }
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        let type = try box.decode(String.self, forKey: .type)
        func invalid() -> DecodingError { .dataCorruptedError(forKey: .type, in: box, debugDescription: "Unknown or incomplete block " + type) }
        switch type {
        case "text": self = .text(try box.decode(String.self, forKey: .text))
        case "facts": self = .facts(try box.decode([WidgetFact].self, forKey: .items))
        case "list": self = .list(try WidgetList(from: decoder))
        case "chart":
            let chart = try WidgetChart(from: decoder)
            let ready = switch chart.style {
            case "bars": chart.bars?.isEmpty == false
            case "line": chart.points?.contains { $0.value?.isFinite == true } == true
            case "spans": chart.from.map { from in chart.to.map { from < $0 } ?? false } == true && chart.rest != nil
            default: false
            }
            guard ready else { throw invalid() }
            self = .chart(chart)
        case "map":
            let map = try WidgetMap(from: decoder)
            guard map.valid else { throw invalid() }
            self = .map(map)
        case "forecast": self = .forecast(try Forecast(from: decoder))
        case "trips":
            let trips = try Journeys(from: decoder)
            guard trips.valid else { throw invalid() }
            self = .trips(trips)
        case "pictures":
            let pictures = try box.decode([WidgetPicture].self, forKey: .items)
            guard !pictures.isEmpty else { throw invalid() }
            self = .pictures(pictures)
        default: throw invalid()
        }
    }
}

/// A time, an amount or a few words. The app formats it.
struct WidgetValue: Decodable, Equatable {
    let kind: String
    var at: Date?
    var date, amount, currency, unit, text: String?
    var seconds, meters, digits: Int?
    var number: Double?
}

struct WidgetBadge: Decodable, Equatable {
    let text: String
    var tone: String?
}

struct WidgetPoint: Decodable, Equatable {
    let name: String
    let latitude, longitude: Double
    var valid: Bool { (-90...90).contains(latitude) && (-180...180).contains(longitude) }
}

/// Where a link leads. Only a web address comes from the server as it is.
struct WidgetLink: Decodable, Equatable {
    let kind: String
    var label, mode, environment, thread, topicId, documentId: String?
    var url: URL?
    var own: Bool?
    var from, to: WidgetPoint?

    var address: URL? {
        switch kind {
        case "web": return url.flatMap { $0.isWebPage ? $0 : nil }
        case "maps":
            guard let to, to.valid else { return nil }
            func text(_ point: WidgetPoint) -> String { "\(point.latitude),\(point.longitude)" }
            var link = URLComponents(string: "https://maps.apple.com/directions")
            link?.queryItems = [from.map { .init(name: "source", value: text($0)) }, .init(name: "destination", value: text(to)), mode.map { .init(name: "mode", value: $0) }].compactMap(\.self)
            return link?.url
        default: return nil
        }
    }
    /// The host of a page that isn't the source's own.
    var foreignSite: String? { kind == "web" && own != true ? address?.site : nil }
}

struct WidgetItem: Decodable, Equatable {
    let title: String
    var detail, date, endDate: String?
    var start, end: Date?
    var value: WidgetValue?
    var badge: WidgetBadge?
    var link: WidgetLink?
}

struct WidgetList: Decodable, Equatable {
    var style: String?
    let items: [WidgetItem]
    var omitted: Int?
}

struct WidgetChart: Decodable, Equatable {
    struct Bar: Decodable, Equatable {
        let label: String
        var detail: String?
        let value: WidgetValue
        var size: Double { value.amount.flatMap(Double.init) ?? value.number ?? 0 }
    }
    /// Without a value it is a gap.
    struct Moment: Decodable, Equatable {
        let at: Date
        var value, low, high: Double?
    }
    struct Span: Decodable, Equatable {
        let from, to: Date
        let label: String
        var tone: String?
    }
    let style: String
    var bars: [Bar]?
    var points: [Moment]?
    var unit, rest: String?
    var digits: Int?
    var from, to: Date?
    var spans: [Span]?
}

struct WidgetRoute: Decodable, Equatable {
    let mode, provider: String
    let from, to: WidgetPoint
    let meters, seconds: Int
    var path: [[Double]]?
}

struct WidgetMap: Decodable, Equatable {
    var places: [WidgetPoint]?
    var route: WidgetRoute?
    var valid: Bool {
        if let route {
            return route.from.valid && route.to.valid && (route.path ?? []).allSatisfy { $0.count == 2 && (-90...90).contains($0[0]) && (-180...180).contains($0[1]) }
        }
        return places?.isEmpty == false && places?.allSatisfy(\.valid) == true
    }
}

struct WidgetFact: Decodable, Equatable { let label, text: String }

/// An image the owner sent before.
struct WidgetPicture: Decodable, Equatable {
    let file: SharedFile
    var caption: String?
}

/// A provider's forecast. An unknown sky is shown as cloudy.
struct Forecast: Decodable, Equatable {
    struct Point: Decodable, Equatable {
        let at: Date
        let celsius: Double
        let sky: String
        let rainPercent: Int
        var night: Bool?
    }
    struct Day: Decodable, Equatable {
        let date, sky: String
        let low, high: Double
        let rainPercent: Int
    }
    struct Alert: Decodable, Equatable {
        let title: String
        var until: Date?
        var link: URL?
    }
    let place, zone, provider: String
    var now: Point?
    var hours: [Point]?
    var days: [Day]?
    var alerts: [Alert]?
}

/// The next connections between two stops, from the timetable.
struct Journeys: Decodable, Equatable {
    struct Trip: Decodable, Equatable {
        let departure, arrival: Date
        var expected, boardAt: Date?
        var platform, line, board, warning: String?
        let transfers: Int
        var delayMinutes: Int?
        var cancelled: Bool?
        /// When it really leaves today.
        var leaves: Date { departure.addingTimeInterval(Double(delayMinutes ?? 0) * 60) }
    }
    let from, to, zone, provider: String
    let trips: [Trip]
    var valid: Bool { !trips.isEmpty && trips.allSatisfy { $0.arrival > $0.departure && (0...20).contains($0.transfers) } }
}

/// Something Pip showed during the call. The ID is that of the reply it came with.
struct ShownCard: Identifiable, Equatable {
    let id: String
    let widget: Widget
    let said: String

    /// What there is to know, short enough for a minimized call.
    var line: String { widget.summary }
}

/// One part that can't be read never hides the rest, or the message around it.
struct Loose<Part: Decodable>: Decodable {
    let part: Part?
    init(from decoder: Decoder) throws { part = try? Part(from: decoder) }
}
