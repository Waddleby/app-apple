import SwiftUI
import UniformTypeIdentifiers

/// What happens to login codes in mail. The web settings use the same names and words.
enum LoginCodes: String, CaseIterable {
    case hide, notify, show

    var title: String {
        switch self {
        case .hide: "Hide"
        case .notify: "Hide and notify me"
        case .show: "Don’t hide"
        }
    }

    func detail(_ name: String) -> String {
        switch self {
        case .hide: "Open the email to use the code."
        case .notify: "You see the code for 10 minutes, even in quiet hours. \(name) can’t read it. Needs automatic Gmail checks."
        case .show: "\(name) and its AI provider can read codes. Reset and sign-in links stay hidden."
        }
    }
}

struct LoginCodesEditor: View {
    let chat: ServerChat
    /// As they were when the form opened, so a change made elsewhere is a conflict.
    @State private var settings: AttentionProfile
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choice: LoginCodes
    @State private var failed = false

    init(chat: ServerChat, settings: AttentionProfile, choice: LoginCodes) {
        self.chat = chat
        _settings = State(initialValue: settings)
        _choice = State(initialValue: choice)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Login codes", selection: $choice) {
                        ForEach(LoginCodes.allCases, id: \.self) { option in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title)
                                Text(option.detail(model.name)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .tag(option)
                        }
                    }
                    .labelsHidden()
                    #if os(macOS)
                    .pickerStyle(.radioGroup)
                    #else
                    .pickerStyle(.inline)
                    #endif
                    if failed && !chat.changingWork {
                        Label("Couldn’t save this. Reopen this form and try again.", systemImage: "exclamationmark.triangle")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Login Codes in Gmail")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(chat.changingWork)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, idealWidth: 440, minHeight: 300, idealHeight: 340)
        #endif
    }

    private func save() {
        Task {
            if await chat.perform("login_codes", rev: settings.rev, status: choice.rawValue) != nil { dismiss() } else { failed = true }
        }
    }
}

/// A code sent straight to the owner. It leaves the screen and the clipboard when its time is up.
struct LoginCodeCard: View {
    let item: LoginCode
    @State private var gone = false
    @State private var copied = false

    var body: some View {
        if !gone && item.expiresAt > .now {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Text(verbatim: item.code)
                        .font(.title.monospacedDigit().weight(.semibold))
                        .textSelection(.enabled)
                        .minimumScaleFactor(0.5).lineLimit(1)
                        .speechSpellsOutCharacters()
                    Spacer(minLength: 0)
                    Button(copied ? "Copied" : "Copy") { copy() }.buttonStyle(.bordered)
                }
                Text("Disappears at \(item.expiresAt, format: .dateTime.hour().minute())")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
            .frame(maxWidth: 372).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 7)
            .privacySensitive()
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Login code")
            .task(id: item) {
                try? await Task.sleep(for: .seconds(max(0, item.expiresAt.timeIntervalSinceNow)))
                if !Task.isCancelled { gone = true }
            }
        }
    }

    private func copy() {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.code, forType: .string)
        #else
        UIPasteboard.general.setItems([[UTType.plainText.identifier: item.code]], options: [.expirationDate: item.expiresAt])
        #endif
        copied = true
    }
}
