#if os(macOS)
import Speech
import SwiftUI

struct MeetingWindow: View {
    @Environment(\.dismissWindow) private var dismiss
    let chat: ServerChat
    @Bindable var notes: MeetingNotes
    @State private var sharing = false
    @State private var discard = false

    var body: some View {
        Form {
            if notes.phase == .idle {
                Section {
                    TextField("Meeting title", text: $notes.title)
                } header: {
                    if notes.huddlePID == nil {
                        PageTabs("Source", selection: $notes.googleMeet, [(false, "On this Mac"), (true, "Google Meet")])
                            .frame(maxWidth: .infinity).padding(.bottom, 6)
                            .onChange(of: notes.googleMeet) {
                                notes.approved = false
                                notes.status = ""
                                if notes.meetCode.isEmpty { notes.meetTime = .now }
                            }
                    }
                }
                if notes.googleMeet {
                    Section { GoogleMeetImport(chat: chat, notes: notes) }
                } else {
                    localSetup
                }
            } else if notes.phase == .review {
                reviewContent
            } else {
                Section { progressContent }
            }
            if !notes.status.isEmpty { Section { Text(notes.status).foregroundStyle(.secondary) } }
        }
        .formStyle(.grouped)
        .safeAreaBar(edge: .bottom) {
            if notes.phase != .idle || !notes.googleMeet {
                HStack(spacing: 10) {
                    if notes.phase != .idle { discardButton }
                    Spacer(minLength: 0)
                    mainActions
                }
                .controlSize(.large)
                .padding(.horizontal, 20).padding(.vertical, 14)
            }
        }
        .navigationTitle("Meeting notes")
        .frame(minWidth: 470, minHeight: 520)
        .onAppear {
            notes.windowOpen = true
            if notes.meetCode.isEmpty { notes.meetTime = .now }
        }
        .task { if notes.huddlePID != nil && notes.phase == .idle { await notes.choose() } }
        .onDisappear {
            notes.windowOpen = false
            notes.cancelStart()
            if notes.phase == .idle && notes.huddlePID != nil { notes.close() }
            if notes.phase == .listening { Task { await notes.stop(pause: false) } }
            if notes.phase == .idle { notes.approved = false }
        }
    }

    @ViewBuilder private var mainActions: some View {
        switch notes.phase {
        case .idle:
            Button("Start taking notes") { Task { await notes.start() } }
                .buttonStyle(.borderedProminent)
                .disabled(!notes.approved || notes.appID == 0 || (notes.huddlePID != nil && !notes.confirmed))
        case .review:
            saveLocally
            if notes.delivery == .hybrid { shareButton }
        case .paused:
            Button("Review") { notes.review() }
            Button("Resume") { Task { await notes.start() } }
                .buttonStyle(.borderedProminent)
                .disabled(!notes.approved || (notes.huddlePID != nil && !notes.confirmed))
        case .listening:
            Button("Pause") { Task { await notes.stop(pause: true) } }
            Button("Stop and review") { Task { await notes.stop(pause: false) } }
                .buttonStyle(.borderedProminent)
        default: EmptyView()
        }
    }

    @ViewBuilder private var localSetup: some View {
        Section {
            Picker("Meeting app", selection: $notes.appID) {
                Text("Choose an app").tag(pid_t(0))
                ForEach(notes.applications, id: \.processID) { app in Text(app.applicationName).tag(app.processID) }
            }
            .disabled(notes.huddlePID != nil)
            LabeledContent("Open apps") {
                Button(notes.applications.isEmpty ? "Find apps…" : "Refresh") { Task { await notes.choose() } }
            }
            Picker("Language", selection: $notes.language) {
                Text("System language").tag(Locale.current.identifier)
                ForEach(notes.languages.filter { $0.identifier != Locale.current.identifier }, id: \.identifier) { locale in
                    Text(Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier).tag(locale.identifier)
                }
            }.task { notes.languages = await SpeechTranscriber.installedLocales }
            if notes.isSlack {
                if SlackSignals.allowed() {
                    Toggle(isOn: $notes.identifySpeakers) {
                        Text("Suggest names from speaking tiles")
                        Text("Keep the Huddle grid open so Waddleby can read the names. Check names marked with ?.")
                    }
                }
                Toggle(isOn: $notes.includeMicrophone) {
                    Text("Include my microphone")
                    if notes.includeMicrophone {
                        Text("Waddleby hears you even when you’re muted in Slack.").foregroundStyle(.orange)
                    }
                }
            }
        } footer: {
            Text(notes.includeMicrophone
                 ? "Audio stays on this Mac and isn’t saved. Headphones reduce echo."
                 : "Transcribes everything that plays in Slack, also clips. Your microphone stays off.")
        }
        deliveryChoice
        Section {
            if notes.huddlePID != nil && !notes.confirmed { Text("Waiting for Slack to confirm the Huddle…") }
            Toggle("Everyone has agreed to transcription", isOn: $notes.approved)
        }
    }

    @ViewBuilder private var reviewContent: some View {
        let names = MeetingSpeakers.suggestions(notes.text)
        Section {
            if !names.isEmpty {
                DisclosureGroup("Review speaker suggestions (\(names.count))") {
                    Text("Check who said what. Names you don’t confirm are shared as Meeting.")
                        .foregroundStyle(.secondary)
                    ForEach(names, id: \.self) { name in
                        let turns = MeetingSpeakers.turns(notes.text, for: name)
                        DisclosureGroup("\(name) · \(turns.count)") {
                            ForEach(turns, id: \.index) { turn in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: turn.line).fixedSize(horizontal: false, vertical: true)
                                    HStack {
                                        Button("Remove name") { notes.text = MeetingSpeakers.resolving(notes.text, name: name, turn: turn.index) }
                                        Button("Confirm turn") { notes.text = MeetingSpeakers.resolving(notes.text, name: name, confirm: true, turn: turn.index) }
                                    }
                                }.padding(.vertical, 4)
                            }
                            if turns.count > 1 {
                                HStack {
                                    Button("Remove remaining") { notes.text = MeetingSpeakers.resolving(notes.text, name: name) }
                                    Button("Confirm remaining") { notes.text = MeetingSpeakers.resolving(notes.text, name: name, confirm: true) }
                                }
                            }
                        }
                    }
                }.disabled(sharing)
            } else {
                Text("Check the transcript and the names before you share.").foregroundStyle(.secondary)
            }
            TextEditor(text: $notes.text).font(.body).scrollContentBackground(.hidden)
                .frame(minHeight: 190).disabled(sharing)
                .accessibilityLabel("Transcript")
        }
        if notes.part == 1 { deliveryChoice }
        if notes.delivery == .hybrid { Section { destination } }
    }

    @ViewBuilder private var progressContent: some View {
        if notes.phase == .starting || notes.phase == .finishing {
            ProgressView(notes.phase == .starting ? "Preparing on-device speech…" : "Finishing transcript…")
        } else {
            HStack {
                Label(notes.phase == .listening ? "Transcribing on this Mac" : "Paused", systemImage: "record.circle")
                    .foregroundStyle(notes.phase == .listening ? Color.red : .secondary)
                if notes.phase == .listening { Text(notes.began, style: .timer).monospacedDigit() }
            }
            if notes.isSlack {
                Text(notes.includeMicrophone ? "Microphone included, even on Slack mute" : "Slack audio only")
                    .font(.callout)
            }
            if notes.phase == .listening { Text(notes.preview).lineLimit(4) }
            if notes.phase == .paused {
                Toggle("Everyone agrees to resume transcription", isOn: $notes.approved)
                    .disabled(notes.huddlePID != nil && !notes.confirmed)
            }
        }
    }

    private var discardButton: some View {
        Button("Discard…", role: .destructive) { discard = true }.disabled(sharing)
            .confirmationDialog("Discard this local transcript?", isPresented: $discard) {
                Button("Discard", role: .destructive) { notes.close() }
            }
    }

    @ViewBuilder private var deliveryChoice: some View {
        Section {
            Picker("After the meeting", selection: $notes.delivery) {
                Text("Send for recap").tag(MeetingNotes.Delivery.hybrid)
                Text("Keep on Mac").tag(MeetingNotes.Delivery.local)
            }.disabled(sharing)
        } footer: {
            Text(notes.delivery == .hybrid
                ? "Sends the text to your server and OpenAI for a recap."
                : "Save a copy before you quit. Nothing is sent.")
        }
    }

    @ViewBuilder private var destination: some View {
        Picker("Share with", selection: $notes.topic) {
            Text("Main Chat").tag("")
            ForEach(chat.workspace?.topics.filter { !$0.archived } ?? []) { topic in Text(topic.title).tag(topic.id) }
        }.disabled(sharing || notes.part > 1)
        if notes.text.utf8.count > Upload.meetingLimit || notes.text.lazy.filter(\.isNewline).prefix(12001).count > 12000 {
            Text("This transcript is long, so it’s shared in parts. The rest stays here.").foregroundStyle(.secondary)
        }
    }

    private var saveLocally: some View {
        Button("Save locally…") {
            guard let url = MeetingNotes.chooseFile() else { return }
            do { try notes.save(to: url) } catch { notes.status = "Couldn’t save the transcript." }
        }
    }

    private var shareButton: some View {
        Button(notes.part > 1 || notes.text.utf8.count > Upload.meetingLimit ? "Share part \(notes.part)" : "Share for recap") {
            sharing = true
            Task {
                defer { sharing = false }
                do {
                    let part = MeetingNotes.segment(notes.text)
                    let suffix = notes.part > 1 || part != notes.text ? " · Part \(notes.part)" : ""
                    let title = notes.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    let label = title.isEmpty ? "Meeting notes" : "Meeting notes · " + String(title.prefix(160))
                    let delivered = try await chat.shareMeeting(MeetingSpeakers.resolving(part), topic: notes.topic.isEmpty ? nil : notes.topic, title: label + suffix)
                    if delivered && part == notes.text {
                        notes.close()
                        dismiss(id: "meeting-notes")
                    } else {
                        notes.shared += part
                        notes.text.removeFirst(part.count)
                        notes.status = delivered ? "Part \(notes.part) shared. Review the remaining transcript." :
                            "Waiting to be sent. Discarding it here won’t stop that."
                        notes.part += 1
                    }
                } catch { notes.status = "Couldn’t send the transcript. Check for unsent messages." }
            }
        }.buttonStyle(.borderedProminent)
            .disabled(sharing || notes.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || chat.pending != nil || chat.sending)
    }
}

extension MeetingNotes {
    static func chooseFile() -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Meeting transcript.txt"
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Asks about an unsaved transcript before the app quits.
    func askToQuit(_ app: NSApplication) -> NSApplication.TerminateReply {
        app.activate()
        switch ask("it’s lost when Waddleby quits.") {
        case .alertFirstButtonReturn:
            Task { app.reply(toApplicationShouldTerminate: await savedToGoOn()) }
            return .terminateLater
        case .alertThirdButtonReturn: return .terminateNow
        default: return .terminateCancel
        }
    }

    /// Asks about an unsaved transcript before `disconnect` drops it.
    func askToDisconnect(_ disconnect: @escaping () -> Void) {
        guard unsaved else { return disconnect() }
        switch ask("it’s lost when you disconnect.") {
        case .alertFirstButtonReturn: Task { if await savedToGoOn() { disconnect() } }
        case .alertThirdButtonReturn: disconnect()
        default: break
        }
    }

    private func ask(_ loss: String) -> NSApplication.ModalResponse {
        NSAlert.askToSave("Do you want to save the meeting transcript?",
                          (phase == .listening ? "The recording is still running. " : "") + "If you don’t save the transcript, " + loss)
    }

    private func savedToGoOn() async -> Bool {
        do {
            return try await saveToGoOn { Self.chooseFile() }
        } catch {
            status = "Couldn’t save the transcript." + (phase == .paused ? " The recording is paused." : "")
            let alert = NSAlert()
            alert.messageText = "Couldn’t save the transcript."
            alert.informativeText = error.localizedDescription + " The transcript is still in Meeting notes."
            alert.runModal()
            return false
        }
    }
}
#endif
