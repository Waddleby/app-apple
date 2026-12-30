import SwiftUI

enum GestureStateName: String, CaseIterable {
    case idle = "Idle"
    case listening = "Listening"
    case thinking = "Thinking"
    case working = "Working in the background"
    case needs = "Needs you"
    case speaking = "Speaking"
    case sleeping = "Paused"

    var symbol: String {
        switch self {
        case .sleeping: "moon.zzz.fill"
        case .idle: "moon"
        case .listening: "mic.fill"
        case .thinking: "ellipsis"
        case .working: "laptopcomputer"
        case .needs: "hand.raised.fill"
        case .speaking: "waveform"
        }
    }
}

/// The lake bird. Its head, eyes, bill and wings move independently.
/// It moves for a moment when its state changes and then rests, because a bird that never rests keeps the processor busy,
/// even behind other windows. Only in a call it keeps moving, for as long as it speaks or listens.
struct Companion: View {
    let palette: Plumage
    var custom: Image? = nil
    var state: GestureStateName = .idle
    var size: CGFloat = 64
    var frozen = false
    /// Stands for the running call on screen.
    var inCall = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase

    /// When the current movement began. Nil at rest.
    @State private var started: Date?
    private static let movement = 2.5
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private struct Movement: Equatable {
        let state: GestureStateName
        let still, talking: Bool
    }
    private var still: Bool { reduced || phase != .active || frozen || lowPower }
    private var talking: Bool { inCall && (state == .speaking || state == .listening) }

    var body: some View {
        let began = still ? nil : started
        let interval = state == .idle || state == .sleeping ? 1.0 / 12 : 1.0 / 24
        Frames(interval: interval, paused: began == nil) { picture(at: $0, since: began) }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task(id: Movement(state: state, still: still, talking: talking)) {
            guard !still else { started = nil; return }
            let began = Date.now
            started = began
            try? await Task.sleep(for: .seconds(talking ? 86_400 : Self.movement))
            // Also when something covers this view. The next movement has begun at another time.
            if started == began { started = nil }
        }
    }

    private func picture(at date: Date, since began: Date?) -> some View {
        let t = began.map { max(0, date.timeIntervalSince($0)) } ?? 0
        // Fades into the resting pose.
        let life = began == nil ? 0 : talking ? 1 : min(1, max(0, (Self.movement - t) / 0.5))
        let breath = life * sin(t * (state == .sleeping ? 1.2 : 1.85))
        return ZStack {
            if let custom {
                custom.resizable().scaledToFill().frame(width: size * 0.85, height: size * 0.85).clipShape(
                    Circle())
                if state != .idle {
                    Image(systemName: state.symbol).font(.system(size: size * 0.18, weight: .bold))
                        .foregroundStyle(.white).frame(width: size * 0.32, height: size * 0.32)
                        .background(state == .needs ? Color.orange : .blue, in: .circle).offset(
                            x: size * 0.31, y: size * (0.25 + breath * 0.018))
                }
            } else {
                Canvas { context, canvas in
                    // A raised wing reaches past the square. It shows once Pip fills a phone.
                    context.scaleBy(x: canvas.width / 112, y: canvas.height / 112)
                    context.translateBy(x: 6, y: 6)
                    drawBird(&context, t: t, life: life, breath: breath)
                }
                .frame(width: size * 1.12, height: size * 1.12)
            }
        }
        .offset(y: custom == nil ? breath * size * 0.018 : 0)
    }

    private func drawBird(_ c: inout GraphicsContext, t: Double, life: Double, breath: Double) {
        let (blue, ink, highlight) = palette.colors
        func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Path {
            Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h))
        }
        func gradient(_ a: Color, _ b: Color) -> GraphicsContext.Shading {
            .linearGradient(
                Gradient(colors: [a, b]), startPoint: CGPoint(x: 25, y: 12), endPoint: CGPoint(x: 75, y: 90))
        }
        // Keep the feet planted while the wings and face follow different beats.
        let tap = life * sin(t * 10)
        let wave = life * sin(t * 10) * pow(max(0, cos(t * 1.35)), 2)
        let glance = life * sin(t * 2.1)
        let orange = Color(red: 1, green: 0.59, blue: 0.12)
        for x in [33.0, 53.0] { c.fill(oval(x, 83, 15, 7), with: .color(orange)) }
        for side in [-1.0, 1.0] {
            var wing = c
            wing.translateBy(x: 50 + side * 23, y: 56)
            wing.scaleBy(x: side, y: 1)
            let angle: Double =
                switch state {
                case .needs: side == 1 ? -70 + wave * 20 : 18
                case .working: 22 + side * tap * 9
                case .thinking: side == -1 ? 20 : 5 + glance * 10
                case .listening: side == -1 ? -60 + breath * 4 : 18
                case .speaking: 4 + breath * 11
                default: 16 + breath * 3
                }
            wing.rotate(by: .degrees(angle))
            var p = Path()
            p.move(to: .init(x: 0, y: -7))
            p.addQuadCurve(to: .init(x: 21, y: 23), control: .init(x: 20, y: -8))
            p.addQuadCurve(to: .init(x: 0, y: -7), control: .init(x: -8, y: 20))
            wing.fill(p, with: .color(ink))
        }
        c.fill(oval(21, 30, 58, 58), with: gradient(blue, ink))
        c.fill(oval(28, 41, 44, 44), with: gradient(.white, Color(white: 0.90)))
        var head = c
        let tilt: Double = switch state {
        case .thinking: -9 + glance * 5
        case .listening: -13 + breath * 3
        case .working: 3 * tap
        case .needs: 6 + wave * 4
        case .sleeping: 11 + breath * 2
        case .speaking, .idle: -2
        }
        let nod: Double = switch state {
        case .working: 3 + 1.5 * life * cos(t * 10)
        case .needs: -abs(wave) * 3
        case .sleeping: 6 + breath
        default: 0
        }
        head.translateBy(x: 50, y: 42 + nod)
        head.rotate(by: .degrees(tilt))
        head.translateBy(x: -50, y: -42)
        var tuft = Path()
        tuft.move(to: .init(x: 39, y: 18))
        tuft.addQuadCurve(to: .init(x: 27, y: 4), control: .init(x: 40, y: 12))
        tuft.addQuadCurve(to: .init(x: 56, y: 15), control: .init(x: 44, y: 1))
        tuft.addQuadCurve(to: .init(x: 49, y: 4), control: .init(x: 54, y: 9))
        tuft.addQuadCurve(to: .init(x: 65, y: 23), control: .init(x: 66, y: 7))
        head.fill(tuft, with: .color(blue))
        head.fill(oval(13, 13, 74, 56), with: gradient(blue, ink))
        head.fill(oval(19, 30, 39, 33), with: .color(.white))
        head.fill(oval(42, 30, 39, 33), with: .color(.white))
        head.fill(oval(29, 43, 42, 21), with: .color(.white))
        let blink = life > 0 && t.truncatingRemainder(dividingBy: 5.3) < 0.15
        if state != .sleeping {
            for x in [29.0, 55.0] { head.fill(oval(x, 50, 12, 4), with: .color(orange.opacity(0.32))) }
        }
        for x in [33.0, 59.0] {
            if state == .sleeping {
                var lid = Path()
                lid.move(to: CGPoint(x: x - 1, y: 43))
                lid.addQuadCurve(to: CGPoint(x: x + 9, y: 43), control: CGPoint(x: x + 4, y: 49))
                head.stroke(lid, with: .color(ink), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                continue
            }
            let y = state == .thinking ? 34.0 : state == .working ? 42 : 38.5
            let xx = x + (state == .thinking ? 3 + glance * 2 : state == .working ? tap * 2 : 0)
            head.fill(oval(xx, blink ? y + 5 : y, 8, blink ? 1.7 : 11), with: .color(.black))
            if !blink { head.fill(oval(xx + 1, y + 1, 3, 3), with: .color(.white)) }
        }
        let gape = state == .speaking ? (6 + life * sin(t * 11) * 3) : 0
        head.fill(oval(44, 49, 12, 7 + gape), with: .color(.brown))
        var bill = Path()
        bill.move(to: .init(x: 41, y: 51))
        bill.addQuadCurve(to: .init(x: 59, y: 51), control: .init(x: 50, y: 40))
        bill.addLine(to: .init(x: 50, y: 57))
        bill.closeSubpath()
        head.fill(bill, with: .color(orange))
        switch state {
        case .working:
            // The flippers alternate over the keys behind a tiny open laptop.
            for side in [-1.0, 1.0] {
                c.fill(oval(41 + side * 20, 67 + side * tap * 4, 18, 13), with: .color(ink))
            }
            let lid = Path(roundedRect: CGRect(x: 30, y: 68, width: 40, height: 23), cornerRadius: 5)
            c.fill(lid, with: .color(Color(red: 0.15, green: 0.21, blue: 0.32)))
            c.stroke(lid, with: .color(.white.opacity(0.85)), lineWidth: 2)
            c.fill(oval(46, 75, 8, 8), with: .color(highlight))
            c.fill(Path(roundedRect: CGRect(x: 25, y: 91, width: 50, height: 4), cornerRadius: 2),
                   with: .color(.gray))
        case .thinking:
            for i in 0...2 {
                let step = Double(i)
                let lift = life * max(0, sin(t * 4 - step * 0.9))
                let r = 3 + step * 0.75 + lift
                let dot = oval(72 + step * 10 - r, 16 - step * 2 - lift * 5 - r, r * 2, r * 2)
                c.stroke(dot, with: .color(ink), lineWidth: 2)
                c.fill(dot, with: .color(highlight))
            }
        case .needs:
            var badge = c
            badge.translateBy(x: 83, y: 15 - abs(wave) * 3)
            badge.rotate(by: .degrees(9 + wave * 8))
            badge.fill(oval(-11, -11, 22, 22), with: .color(.yellow))
            badge.fill(Path(roundedRect: CGRect(x: -2, y: -7, width: 4, height: 9), cornerRadius: 2),
                       with: .color(ink))
            badge.fill(oval(-2, 4, 4, 4), with: .color(ink))
        case .sleeping:
            for i in 0...1 {
                var z = c
                z.translateBy(x: 71 + Double(i) * 16, y: 21 - Double(i) * 10 + breath * 2)
                let w = 7.0 + Double(i) * 3
                var mark = Path()
                mark.addLines([CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: 0, y: w), CGPoint(x: w, y: w)])
                z.stroke(mark, with: .color(blue), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            }
        case .listening:
            for i in 0...1 {
                var arc = Path()
                arc.addArc(center: CGPoint(x: 24, y: 25), radius: 12 + CGFloat(i) * 9,
                           startAngle: .degrees(186), endAngle: .degrees(235), clockwise: false)
                c.stroke(arc, with: .color(blue.opacity(0.75 + 0.25 * life * sin(t * 5 - Double(i)))),
                         style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
        case .idle, .speaking: break
        }
    }
}
