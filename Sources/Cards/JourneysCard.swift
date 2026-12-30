import SwiftUI

/// The next trains, at the times they really run. The first one still to come is large, and a tap on another one takes its place.
struct JourneysCard: View {
    let journeys: Journeys
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: Int?

    var body: some View {
        // The next train changes while the conversation stays open.
        TimelineView(.everyMinute) { tick in content(now: tick.date) }
            .padding(16)
            .cardSurface()
    }

    private func content(now: Date) -> some View {
        let clock = TripClock(zone: TimeZone(identifier: journeys.zone) ?? .current)
        let runs = journeys.trips.indices.filter { journeys.trips[$0].cancelled != true }
        let next = runs.first { journeys.trips[$0].leaves > now }
        let shown = picked ?? next ?? runs.last ?? 0
        let trip = journeys.trips[shown]
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "\(journeys.from) to \(journeys.to)").font(.headline).accessibilityAddTraits(.isHeader)
                if clock.day(trip.leaves) != clock.day(now) { Text(verbatim: clock.day(trip.leaves)).font(.subheadline).quietWords() }
            }
            if next == nil {
                let ahead = journeys.trips.contains { $0.leaves > now }
                Label(ahead ? "None of these trains runs." : "These trains have left. Ask again for the next ones.",
                      systemImage: "clock.arrow.circlepath")
                    .font(.subheadline)
            }
            LeadTrip(trip: trip, clock: clock)
            if journeys.trips.count > 1 {
                VStack(spacing: 0) {
                    ForEach(journeys.trips.enumerated(), id: \.offset) { index, trip in
                        Button { withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { picked = index } } label: {
                            TripRow(trip: trip, clock: clock, gone: trip.leaves <= now)
                                .padding(.horizontal, 8)
                                .background(index == shown ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 11))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(index == shown ? .isSelected : [])
                    }
                }
                .padding(.horizontal, -8)
            }
            Text(verbatim: "Timetable from \(journeys.provider)").font(.caption).quietWords()
        }
    }
}

/// Times and days as they are at the station, not on this device.
private struct TripClock {
    let zone: TimeZone
    private func text(_ date: Date, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = zone
        return date.formatted(style)
    }
    func callAsFunction(_ date: Date) -> String { text(date, .dateTime.hour().minute()) }
    func day(_ date: Date) -> String { text(date, .dateTime.weekday(.wide).day().month(.wide)) }
}

private extension Journeys.Trip {
    var arrives: Date { expected ?? arrival }
    var duration: String { max(0, Int(arrives.timeIntervalSince(leaves))).travelTime }
    var changes: String {
        transfers == 0 ? String(localized: "direct") : String(AttributedString(localized: "^[\(transfers) change](inflect: true)").characters)
    }
}

private struct LeadTrip: View {
    let trip: Journeys.Trip
    let clock: TripClock

    private var delay: String? {
        guard trip.leaves != trip.departure || trip.arrives != trip.arrival else { return nil }
        let late = trip.delayMinutes ?? 0
        return (late > 0 ? "\(late) min late, " : "") + "planned \(clock(trip.departure)) to \(clock(trip.arrival))"
    }
    private var nextDay: Bool { clock.day(trip.leaves) != clock.day(trip.arrives) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    time(trip.leaves).fixedSize()
                    VStack(spacing: 4) {
                        Text(verbatim: trip.duration)
                        TripTrack(changes: trip.transfers)
                        Text(verbatim: trip.changes)
                    }
                    .font(.footnote).quietWords().frame(minWidth: 84)
                    time(trip.arrives).fixedSize()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(time(trip.leaves)) to \(time(trip.arrives))")
                    Text(verbatim: "\(trip.duration), \(trip.changes)").quietWords()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Leaves \(clock(trip.leaves)), arrives \(clock(trip.arrives)), \(trip.duration), \(trip.changes)")
            VStack(alignment: .leading, spacing: 2) {
                if nextDay { Text("Arrives the next day").quietWords() }
                if let board = trip.board {
                    Text(verbatim: "Walk to \(board)" + (trip.boardAt.map { " by \(clock($0))" } ?? "")).quietWords()
                }
                HStack(spacing: 14) {
                    if let line = trip.line { Text(verbatim: line).fontWeight(.semibold) }
                    if let platform = trip.platform { Text("Platform \(platform)") }
                }
                if trip.cancelled == true {
                    Label("Cancelled", systemImage: "xmark.octagon.fill").foregroundStyle(WordColor(.red)).fontWeight(.semibold)
                } else if let delay {
                    Label(delay, systemImage: "clock.badge.exclamationmark").foregroundStyle(WordColor(.orange)).fontWeight(.semibold)
                }
                if let warning = trip.warning, trip.cancelled != true {
                    Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(WordColor(.orange))
                }
            }
            .font(.subheadline)
        }
    }

    private func time(_ date: Date) -> Text {
        Text(verbatim: clock(date)).font(.title.scaled(by: 1.15).weight(.semibold)).monospacedDigit().strikethrough(trip.cancelled == true)
    }
}

/// A line from start to end, with a ring for every change.
private struct TripTrack: View {
    let changes: Int
    var body: some View {
        HStack(spacing: 0) {
            Circle().frame(width: 8, height: 8)
            // More rings than this run into each other. The words below have the number.
            ForEach(0..<min(changes, 4), id: \.self) { _ in
                Capsule().frame(height: 2)
                Circle().strokeBorder(lineWidth: 2).frame(width: 9, height: 9)
            }
            Capsule().frame(height: 2)
            Circle().frame(width: 8, height: 8)
        }
        .foregroundStyle(.tint).accessibilityHidden(true)
    }
}

private struct TripRow: View {
    let trip: Journeys.Trip
    let clock: TripClock
    let gone: Bool
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        // Every row has the same shape, also when one of them would fit on a line.
        Group {
            if type < .xxLarge { HStack(spacing: 10) {
                times.fixedSize()
                Text(verbatim: "\(trip.duration), \(trip.changes)").quietWords().fixedSize()
                Spacer(minLength: 4)
                state.fixedSize()
            } } else { VStack(alignment: .leading, spacing: 1) {
                HStack { times; Spacer(minLength: 4); state }
                Text(verbatim: "\(trip.duration), \(trip.changes)").quietWords()
            }
            .padding(.vertical, 6) }
        }
        .font(.subheadline)
        #if os(iOS)
        .frame(minHeight: 44)
        #else
        .frame(minHeight: 32)
        #endif
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var times: some View {
        let words = HStack(spacing: 10) {
            Text(verbatim: clock(trip.leaves)).fontWeight(.semibold)
            Text(verbatim: clock(trip.arrives))
        }
        .monospacedDigit().strikethrough(trip.cancelled == true)
        if gone || trip.cancelled == true { words.quietWords() } else { words }
    }

    @ViewBuilder private var state: some View {
        if trip.cancelled == true {
            Text("Cancelled").fontWeight(.semibold).foregroundStyle(WordColor(.red))
        } else if gone {
            Text("Left").quietWords()
        } else if let late = trip.delayMinutes, late > 0 {
            Text("+\(late) min").fontWeight(.semibold).foregroundStyle(WordColor(.orange)).accessibilityLabel("\(late) minutes late")
        }
    }
}
