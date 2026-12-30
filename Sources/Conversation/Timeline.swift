import SwiftUI

struct MessageDivider: View {
    let date: Date
    @Environment(\.calendar) private var calendar

    var body: some View {
        let day = dayLabel.fontWeight(.semibold)
        let time = Text(date, style: .time).monospacedDigit()
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 5) { day; time }
            VStack(spacing: 2) { day; time }
        }
        .font(.caption).foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var dayLabel: some View {
        if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) {
            Text(calendar.isDateInToday(date) ? "Today" : "Yesterday")
        } else if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                                     to: calendar.startOfDay(for: .now)).day, (2...6).contains(days) {
            Text(date, format: .dateTime.weekday(.wide))
        } else if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            Text(date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
        } else {
            Text(date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        }
    }
}

extension EnvironmentValues {
    @Entry var timeReveal: CGFloat = 0
}

#if os(iOS)
struct SwipeForTimes: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var drag: CGFloat?
    func body(content: Content) -> some View {
        let reveal = max(0, drag ?? 0)
        content.environment(\.timeReveal, reveal)
            .animation(reduceMotion || drag != nil ? nil : .snappy(duration: 0.2), value: reveal)
            .simultaneousGesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .updating($drag) { value, state, _ in
                    let delta = value.translation
                    // Lock the initial direction so vertical scrolling never reveals times.
                    if state == nil && -delta.width <= abs(delta.height) { state = -1 }
                    guard state != -1 else { return }
                    state = min(1, max(0, -delta.width / 68))
                })
    }
}
#endif

extension VerticalAlignment {
    private enum BubbleCenter: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }

    // Align the time with the bubble, excluding receipts, links and cards.
    static let bubbleCenter = VerticalAlignment(BubbleCenter.self)
}

struct MessageTimestamp: ViewModifier {
    let date: Date
    @Environment(\.timeReveal) private var reveal
    @ScaledMetric(relativeTo: .caption) private var slide: CGFloat = 66

    private var time: some View {
        Text(date, format: .dateTime.hour(.twoDigits(amPM: .abbreviated)).minute())
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            .fixedSize().allowsHitTesting(false)
    }

    func body(content: Content) -> some View {
        #if os(macOS)
        HStack(alignment: .bubbleCenter, spacing: 9) {
            content
            if reveal > 0 { time.frame(minWidth: 29, alignment: .trailing) }
        }
        #else
        // Move the viewport without changing line breaks during the drag.
        content.offset(x: -slide * reveal)
            .overlay(alignment: Alignment(horizontal: .trailing, vertical: .bubbleCenter)) {
                if reveal > 0 {
                    time.offset(x: slide * (1 - reveal)).opacity(reveal)
                }
            }
        #endif
    }
}

nonisolated struct BubbleShape: Shape {
    var outgoing: Bool
    var tail: Bool

    func path(in rect: CGRect) -> Path {
        let path = Path(roundedRect: rect, cornerRadius: 15)
        guard tail else { return path }
        let x = outgoing ? rect.maxX : rect.minX
        let y = rect.maxY
        let sign: CGFloat = outgoing ? -1 : 1
        func point(_ inset: CGFloat, _ dy: CGFloat) -> CGPoint {
            CGPoint(x: x + sign * inset, y: y + dy)
        }
        var tip = Path()
        tip.move(to: point(8, -12))
        tip.addQuadCurve(to: point(6, 4), control: point(10, 0))
        tip.addQuadCurve(to: point(18, -2), control: point(12, 4))
        tip.closeSubpath()
        return path.union(tip)
    }
}

/// Stands for the reply while it is being written, without a text. Only the dots redraw.
struct TypingBubble: View {
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .body) private var scaledDot: CGFloat = 8

    // Fractional row heights can make a bottom-anchored Mac scroll view
    // toggle its scrollbar indefinitely as the first reply appears.
    private var dot: CGFloat { scaledDot.rounded() }

    var body: some View {
        let animate = !reduceMotion && phase == .active
        Frames(interval: 1.0 / 30, paused: !animate) { now in
            HStack(spacing: dot * 0.5) {
                ForEach(0..<3) { index in
                    let lift = animate ? pulse(now, index: index) : 0
                    Circle()
                        .fill(.secondary)
                        .frame(width: dot, height: dot)
                        .opacity(animate ? 0.52 + 0.48 * lift : 1)
                        .offset(y: -dot * 0.32 * lift)
                }
            }
        }
        .padding(.horizontal, dot * 1.6)
        .padding(.vertical, (dot * 1.65).rounded())
        .background {
            ZStack(alignment: .bottomLeading) {
                Capsule()
                Circle().frame(width: dot, height: dot).offset(y: dot * 0.15)
                Circle().frame(width: dot * 0.5, height: dot * 0.5)
                    .offset(x: -dot * 0.65, y: dot * 0.8)
            }
            .foregroundStyle(.quaternary)
            .compositingGroup().opacity(0.6)
        }
        .padding(.bottom, (dot * 0.8).rounded())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.name) is writing")
    }

    private func pulse(_ date: Date, index: Int) -> Double {
        let elapsed = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.3)
        let progress = (elapsed - Double(index) * 0.16) / 0.52
        guard progress > 0, progress < 1 else { return 0 }
        return (1 - cos(2 * .pi * progress)) / 2
    }
}

extension View {
    func timelineActionLabel() -> some View {
        self
            .fixedSize(horizontal: false, vertical: true)
            #if os(iOS)
            .frame(minWidth: 44, minHeight: 44)
            #else
            .frame(minHeight: 22)
            #endif
            .contentShape(.rect)
    }

    // Pin messages to the pane edges. Limit line length inside the bubbles.
    func chatColumn(alignment: Alignment = .leading) -> some View {
        self
            .frame(maxWidth: .infinity, alignment: alignment)
            #if os(macOS)
            .padding(.horizontal, 20)
            #else
            .frame(maxWidth: 618).padding(.horizontal, 15)
            #endif
            .frame(maxWidth: .infinity)
    }

    func assistantBubble(tail: Bool = true) -> some View {
        self
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(.quaternary.opacity(0.8), in: BubbleShape(outgoing: false, tail: tail))
            .alignmentGuide(.bubbleCenter) { $0[VerticalAlignment.center] }
    }

    func assistantBubblePosition() -> some View {
        self.frame(maxWidth: 660, alignment: .leading)
            .padding(.trailing, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension ServerMessage {
    func startsGroup(after previous: ServerMessage?, calendar: Calendar = .current) -> Bool {
        guard let previous else { return true }
        return !calendar.isDate(previous.createdAt, inSameDayAs: createdAt)
            || createdAt.timeIntervalSince(previous.createdAt) >= 3600
    }
}
