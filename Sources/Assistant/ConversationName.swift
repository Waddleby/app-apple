import SwiftUI

struct StepLine: View {
    let step: WorkStep
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: step.symbol).imageScale(.small)
            Text(verbatim: step.text)
        }
        .fontWeight(.regular)
        // One line has to stay useful. Larger, only its first words would fit.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .id(step.text).transition(.opacity)
    }
}

/// The step as it is shown. It starts after a second, because a quick answer needs no sign of work, and each one then
/// stays for at least a second. It goes at once.
@Observable final class SteadyStep {
    fileprivate(set) var shown: WorkStep?
    fileprivate var place: String?
    fileprivate var changed = Date.distantPast
}

/// Drives the one line from a view that is always there. A conversation can build its header twice when it opens.
struct Steps: ViewModifier {
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var steady: SteadyStep { model.steps }

    private struct Now: Equatable {
        let place: String?
        let step: WorkStep?
    }

    func body(content: Content) -> some View {
        let now = Now(place: model.server?.selectedTopicID, step: model.server?.step)
        content.task(id: now) {
            if now.step == nil || now.place != steady.place { show(nil) }
            steady.place = now.place
            guard let step = now.step, step != steady.shown else { return }
            if steady.shown == nil { steady.changed = .now }
            try? await Task.sleep(for: .seconds(max(0, 1 + steady.changed.timeIntervalSinceNow)))
            if Task.isCancelled { return }
            show(step)
            steady.changed = .now
        }
    }

    private func show(_ step: WorkStep?) {
        guard step != steady.shown else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { steady.shown = step }
    }
}

#if os(macOS)
/// Who the conversation is with, in the middle of the toolbar. Opens its details.
struct ConversationTitle: View {
    @Environment(Model.self) private var model
    let topic: String?
    /// Below a running call the name is outside the toolbar and needs its own glass.
    var floating = false
    private var steps: SteadyStep { model.steps }

    var body: some View {
        Button { model.toggleDetails() } label: {
            HStack(spacing: 7) {
                HeaderPicture(size: 24)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 5) {
                        Text(topic ?? model.name).font(.body.weight(.semibold))
                        Image(systemName: "chevron.forward").font(.caption2.bold()).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(model.pane == .details ? 90 : 0))
                    }
                    if let step = steps.shown { StepLine(step: step).font(.caption) }
                }
                .lineLimit(1).truncationMode(.tail)
                // The name keeps its place when one step follows another. A toolbar gives no more than this asks for.
                .frame(width: steps.shown == nil ? nil : 190, alignment: .leading)
            }
            .padding(.horizontal, floating ? 10 : 6).padding(.vertical, floating ? 4 : 0)
            .contentShape(.capsule)
            .glassEffect(floating ? .regular.interactive() : .identity, in: .capsule)
            .frame(maxWidth: 240)
        }
        .buttonStyle(.plain)
        .help(model.pane == .details ? "Hide details" : "Show details for \(topic ?? model.name)")
        .accessibilityLabel(topic.map { "\($0), topic details" } ?? "\(model.name), assistant profile")
        .accessibilityValue(steps.shown?.text ?? model.stateName)
    }
}
#else
struct FloatingName: View {
    @Environment(Model.self) private var model
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 192
    @ScaledMetric(relativeTo: .caption2) private var stepWidth: CGFloat = 216
    private var steps: SteadyStep { model.steps }
    @State private var line: CGFloat = 0
    let topic: String?
    var body: some View {
        Button {
            if topic == nil { model.sheet = .profile } else { model.openOverview() }
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    Text(topic ?? model.name)
                    Image(systemName: "chevron.forward").font(.caption2.bold()).foregroundStyle(.secondary)
                }
                if let step = steps.shown {
                    StepLine(step: step).font(.caption2)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { line = $0 }
                }
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .lineLimit(1).truncationMode(.tail)
            // One width for all steps, so the glass doesn't twitch from one to the next.
            .frame(maxWidth: steps.shown == nil ? nil : .infinity)
            .glassEffect(.regular.interactive(), in: .capsule)
            .frame(maxWidth: steps.shown == nil ? width : stepWidth, alignment: .center)
            .padding(.horizontal, 16)
            // The second line hangs over the conversation, which stays where it is.
            .padding(.bottom, steps.shown == nil ? 0 : -line)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(topic.map { "\($0), topic details" } ?? "\(model.name), assistant profile")
        .accessibilityValue(steps.shown?.text ?? model.stateName)
    }
}
#endif
