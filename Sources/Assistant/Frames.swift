import SwiftUI

/// Moves something small, for example Pip or the dots of a reply that is being written.
/// On Mac, SwiftUI's own schedule for animations evaluates the whole window with every refresh of the display and only then
/// skips frames, so a picture of 32 points took more than half a processor. A plain timer has no work in between.
struct Frames<Content: View>: View {
    let interval: Double
    let paused: Bool
    @ViewBuilder let content: (Date) -> Content
    #if os(macOS)
    /// Whether any part of its window is on screen. A timer doesn't find out by itself.
    @State private var visible = false

    var body: some View {
        let moving = !paused && visible
        content(moving ? FrameClock.shared.now : .now)
            .background { WindowVisibility { visible = $0 } }
            .task(id: moving ? interval : nil) { if moving { await FrameClock.shared.run(every: interval) } }
    }
    #else
    var body: some View {
        TimelineView(.animation(minimumInterval: interval, paused: paused)) { content($0.date) }
    }
    #endif
}

#if os(macOS)
/// One timer for everything that moves. Each change lays out the window, so what moves together has to change together.
/// It is as fast as the fastest of them needs, and stops with the last one.
@MainActor @Observable private final class FrameClock {
    static let shared = FrameClock()
    private(set) var now = Date.now
    @ObservationIgnored private var wanted: [UUID: Double] = [:]
    @ObservationIgnored private var pace: Double?
    @ObservationIgnored private var timer: Task<Void, Never>?

    /// Until the caller is cancelled.
    func run(every interval: Double) async {
        let id = UUID()
        wanted[id] = interval
        adjust()
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(86_400)) }
        wanted[id] = nil
        adjust()
    }

    private func adjust() {
        let interval = wanted.values.min()
        guard interval != pace else { return }
        pace = interval
        timer?.cancel()
        timer = interval.map { interval in
            Task {
                let start = ContinuousClock.now
                var frame = 0
                while !Task.isCancelled {
                    now = .now
                    // Late frames are left out, never made up for.
                    frame = max(frame, Int((ContinuousClock.now - start) / .seconds(interval))) + 1
                    try? await Task.sleep(until: start + .seconds(interval) * frame, tolerance: .milliseconds(2))
                }
            }
        }
    }
}

/// Reports whether the window around it is on screen, now and with every change.
private struct WindowVisibility: NSViewRepresentable {
    let changed: (Bool) -> Void

    final class Probe: NSView {
        var changed: ((Bool) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            if let window { center.addObserver(self, selector: #selector(report), name: NSWindow.didChangeOcclusionStateNotification, object: window) }
            // SwiftUI may be in the middle of an update.
            Task { report() }
        }
        @objc private func report() { changed?(window?.occlusionState.contains(.visible) == true) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.changed = changed
        return view
    }
    func updateNSView(_ view: Probe, context: Context) {}
}
#endif
