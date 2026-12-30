import SwiftUI

struct Pause: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var failedAction: String?
    #if os(macOS)
    // A short sheet fits its content. When text grows, only the content scrolls.
    @State private var height: CGFloat = 280
    #endif

    private var action: String { model.paused ? "resume" : "pause" }

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                #if os(macOS)
                .padding(22)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = ceil($0) }
                #else
                .padding(.horizontal)
                .padding(.vertical, 20)
                .frame(maxWidth: 504)
                .frame(maxWidth: .infinity)
                #endif
        }
        .scrollBounceBehavior(.basedOnSize)
        #if os(macOS)
        .frame(height: min(408, height))
        #endif
        .onChange(of: model.paused) { failedAction = nil }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if os(macOS)
            Label(model.paused ? "Resume checks and alerts?" : "Pause checks and alerts?",
                  systemImage: model.paused ? "play.circle" : "pause.circle")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            #endif
            VStack(alignment: .leading, spacing: 6) {
                Text(model.paused ? "Pending reminders and checks can run again on your server."
                     : "Reminders and scheduled work will wait until you resume.")
                    #if os(iOS)
                    .font(.headline)
                    #endif
                if !model.paused {
                    Text("An active check can finish. You can still chat.").foregroundStyle(.secondary)
                }
            }
            status
            HStack {
                #if os(macOS)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                #endif
                confirm
            }
            .controlSize(.large)
            .padding(.top, 6)
        }
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var status: some View {
        if let problem = model.server?.readProblem {
            Label(problem.localizedDescription, systemImage: "exclamationmark.triangle")
        } else if model.readOnly {
            Text("Connect to your server to change this setting.")
        } else if model.server?.changingWork == true {
            ProgressView("Updating workspace…").controlSize(.small)
        } else if failedAction == action {
            Label("Couldn’t confirm the change. Try again.", systemImage: "exclamationmark.triangle")
        }
    }

    private var confirm: some View {
        Button(action: change) {
            #if os(macOS)
            Text(model.paused ? "Resume" : "Pause")
            #else
            Text(model.paused ? "Resume Checks and Alerts" : "Pause Checks and Alerts")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            #endif
        }
        .disabled(model.readOnly || model.server?.changingWork == true)
        .buttonStyle(.borderedProminent)
    }

    private func change() {
        guard let server = model.server else { return }
        let action = action
        Task {
            if await server.perform(action) != nil { dismiss() } else { failedAction = action }
        }
    }
}
