import AVFoundation
import SwiftUI

private struct VoiceChooser: View {
    let catalog: VoiceCatalog
    @Binding var selection: String

    var body: some View {
        let choices = catalog.voices ?? []
        let groups = choices.reduce(into: [String]()) { if !$0.contains($1.group) { $0.append($1.group) } }
        Picker("All voices", selection: $selection) {
            ForEach(groups, id: \.self) { group in
                Section(group) {
                    ForEach(choices.filter { $0.group == group }) { choice in
                        Text(choice.name).tag(choice.id)
                    }
                }
            }
        }.pickerStyle(.menu)
    }
}

private struct VoicePreviewButton: View {
    let api: ChatAPI
    let options: [String: String]
    let traits: [String: String]
    let samples: [String]
    private var included: Bool { samples.contains(options["voice"] ?? "") }
    @State private var player: AVAudioPlayer?
    @State private var failed = false
    @State private var job: Task<Void, Never>?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button(job != nil ? "Preparing preview…" : (included ? "Play sample" : "Preview using API credits"), systemImage: "play.circle") {
                guard job == nil else { return }
                player?.stop()
                failed = false
                job = Task {
                    defer { if !Task.isCancelled { job = nil } }
                    do {
                        let data = try await api.previewVoice(options: options, traits: traits, live: !included)
                        try Task.checkCancellation()
                        let audio = try AVAudioPlayer(data: data)
                        player = audio
                        failed = !audio.play()
                    } catch { if !Task.isCancelled { failed = true } }
                }
            }.disabled(job != nil)
            Text(failed ? "Preview unavailable. Check the voice and Live connection." : (included ? "Included AI voice sample in English. No API credits used." : "AI voice. Uses OpenAI credits, not your microphone."))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .onChange(of: options) { stopPreview(); failed = false }
        .onDisappear { stopPreview() }
    }

    private func stopPreview() {
        job?.cancel()
        job = nil
        player?.stop()
        player = nil
    }
}

struct VoicePreferences: View {
    let api: ChatAPI
    let traits: [String: String]
    @Environment(\.dismiss) private var dismiss
    @State private var catalog: VoiceCatalog?
    @State private var loadAttempt = 0
    @State private var options = [String: String]()
    @State private var gender = "Female"
    @State private var busy = false
    @State private var message = ""
    @State private var dismissPending = false
    @State private var customizing = false

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { options[key] ?? "" }, set: { options[key] = $0 })
    }
    private func controls(_ fields: [VoiceCatalog.Field]) -> some View {
        ForEach(fields, id: \.key) { field in
            Picker(field.label, selection: binding(field.key)) {
                Text("Default").tag("")
                ForEach(field.choices, id: \.self) { Text($0).tag($0) }
            }
        }
    }
    var body: some View {
        Form {
            if let catalog, catalog.enabled {
                let fields = catalog.fields ?? []
                Section {
                    let voices = catalog.voices ?? []
                    let selected = options["voice"] ?? catalog.selected
                    let shortlist = [catalog.selected, "marin", "cedar", "coral"]
                    let ids = shortlist.reduce(into: [String]()) { ids, id in
                        if !ids.contains(id), ids.count < 3 { ids.append(id) }
                    }
                    ForEach(ids, id: \.self) { id in
                        if let choice = voices.first(where: { $0.id == id }) {
                            Button {
                                options["voice"] = choice.id
                            } label: {
                                HStack {
                                    Image(systemName: selected == id ? "largecircle.fill.circle" : "circle")
                                        .foregroundStyle(selected == id ? Color.accentColor : Color.secondary)
                                    VStack(alignment: .leading) {
                                        Text(choice.name)
                                        Text(choice.group).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }.contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected == id ? .isSelected : [])
                        }
                    }
                    VoiceChooser(catalog: catalog, selection: binding("voice"))
                    VoicePreviewButton(api: api, options: options, traits: traits, samples: catalog.samples ?? [])
                } footer: {
                    Text("Calls start with the microphone on. Your audio and the latest messages of the chat go to OpenAI and use API credits. Your server keeps the text.")
                }
                if catalog.pending == true {
                    Section("Voice creation pending") {
                        Button("Check for saved voice") { update("recover") }
                        Button("Dismiss pending request", role: .destructive) { dismissPending = true }
                    }
                }
                Section {
                    DisclosureGroup("Customize voice", isExpanded: $customizing) {
                        controls(fields.filter { $0.key == "pace" || $0.key == "language" })
                        if catalog.pending != true {
                            DisclosureGroup("Create a voice") {
                                Picker("Voice type", selection: $gender) {
                                    Text("Female").tag("Female")
                                    Text("Male").tag("Male")
                                }
                                Text("OpenAI creates and saves a voice from these settings.")
                                    .font(.footnote).foregroundStyle(.secondary)
                                Button(busy ? "Working…" : "Generate voice") { update("create") }
                            }
                        }
                        DisclosureGroup("Advanced voice settings") {
                            controls(fields.filter { $0.key != "pace" && $0.key != "language" })
                            Text("Voice-only instructions").font(.subheadline)
                            TextField("How should I speak?", text: binding("instructions"), axis: .vertical)
                                .lineLimit(2...5).labelsHidden()
                            Text("Goes to OpenAI. Leave out private details. Up to 500 characters.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            } else if catalog != nil {
                Text("Live voice is disabled on this server.")
            } else if message.isEmpty { ProgressView("Loading voices…") }
            if !message.isEmpty {
                Text(message).fixedSize(horizontal: false, vertical: true)
                if catalog == nil { Button("Try Again") { loadAttempt += 1 } }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Voice mode").inlineTitle()
        .disabled(busy)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save voice") { update("save") }
                    .disabled(busy || catalog?.enabled != true || options == catalog?.options || (options["instructions"] ?? "").unicodeScalars.count > 500)
            }
        }
        .confirmationDialog("Stop looking for this voice? It may still exist in OpenAI.", isPresented: $dismissPending) {
            Button("Dismiss request", role: .destructive) { update("dismiss") }
        }
        .task(id: loadAttempt) { await load() }
    }
    private func load() async {
        do {
            let data = try await api.voiceCatalog()
            try Task.checkCancellation()
            catalog = data
            options = data.options ?? [:]
            message = ""
        } catch {
            if !Task.isCancelled { message = "Couldn’t load voice settings." }
        }
    }
    private func update(_ action: String) {
        guard let revision = catalog?.revision, !busy else { return }
        busy = true
        message = ""
        Task {
            defer { busy = false }
            do {
                let data = try await api.updateVoice(action, revision: revision, options: options, gender: gender, traits: traits)
                catalog = data
                if let created = data.created, !created.isEmpty {
                    options["voice"] = created
                    message = "Voice ready. Preview it, then save to use it for new calls."
                }
                if action == "save" { dismiss() }
            } catch {
                let fresh = try? await api.voiceCatalog()
                if fresh?.options == catalog?.options, let fresh { catalog = fresh }
                message = "That didn’t work. Check your saved voices."
            }
        }
    }
}
