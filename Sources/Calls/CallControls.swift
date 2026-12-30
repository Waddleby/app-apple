import SwiftUI

/// A tap starts a voice call. Holding it offers video, like the call button in Messages.
struct CallButton: View {
    @Environment(Model.self) private var model
    var body: some View {
        #if os(iOS)
        if LiveCall.sendsVideo {
            Menu("Call \(model.name)", systemImage: "phone") {
                Button("Voice call", systemImage: "phone") { model.call.open(model) }
                Button("Video call", systemImage: "video") { model.call.open(model, video: true) }
            } primaryAction: { model.call.open(model) }
        } else {
            voice
        }
        #else
        voice
        #endif
    }

    private var voice: some View {
        Button("Call \(model.name)", systemImage: "phone") { model.call.open(model) }
    }
}

struct CaptionsOnly: View {
    let live: LiveCall
    @Environment(Model.self) private var model
    var body: some View {
        Toggle("Captions only", systemImage: "captions.bubble",
               isOn: Binding { live.captionsOnly } set: { live.setCaptionsOnly($0) })
            .accessibilityHint("Mutes \(model.name), not your microphone.")
    }
}

extension View {
    /// Asks before a call cancels what Pip is working on.
    func cancelWorkDialog(_ target: Binding<LiveCall.Cancellation?>, live: LiveCall?) -> some View {
        confirmationDialog("Cancel this work?", isPresented: target.isPresent(),
                           titleVisibility: .visible, presenting: target.wrappedValue) { target in
            Button("Cancel work", role: .destructive) { Task { await live?.cancelWork(target) } }
            Button("Keep working", role: .cancel) {}
        } message: { Text(verbatim: $0.detail) }
    }
}
