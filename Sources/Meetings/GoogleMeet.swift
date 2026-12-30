#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

struct MeetReference: Equatable {
    let code: String
    let time: Date

    static func code(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.wholeMatch(of: /[a-z]{3}-[a-z]{4}-[a-z]{3}/) != nil { return value }
        guard let url = URL(string: value), url.scheme == "https", url.host == "meet.google.com",
              url.user == nil, url.password == nil, url.port == nil,
              url.path.wholeMatch(of: /\/[a-z]{3}-[a-z]{4}-[a-z]{3}/) != nil else { return nil }
        return String(url.path.dropFirst())
    }

    // A web link can prefill a form. It cannot select a grant or start a read.
    init?(_ url: URL) {
        guard url.scheme == "waddleby", url.host == "meet", url.user == nil, url.password == nil,
              url.port == nil, url.fragment == nil, url.path.hasPrefix("/"),
              let code = Self.code(String(url.path.dropFirst())), url.path == "/" + code,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.count == 1, items[0].name == "at", let value = items[0].value,
              let time = ISO8601DateFormatter().date(from: value) else { return nil }
        self.code = code
        self.time = time
    }
}

struct GoogleMeetImport: View {
    let chat: ServerChat
    @Bindable var notes: MeetingNotes
    @State private var accounts: [AppCatalog.Entry] = []
    @State private var account = ""
    @State private var lookup: UUID?
    @State private var reload = UUID()
    @State private var message = ""
    @State private var loading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Use Google’s transcript").font(.headline)
            Text("No microphone or recording needed.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if loading {
                ProgressView().controlSize(.small)
            } else if accounts.isEmpty {
                Text("Connect Google Meet in web Settings → Connectors.").font(.callout)
                Button("Refresh accounts") { reload = UUID() }
            } else {
                Group {
                    Picker("Account", selection: $account) {
                        Text("Choose an account").tag("")
                        ForEach(accounts) { item in Text(item.label).tag(item.id) }
                    }
                    TextField("Meet link or code", text: $notes.meetCode)
                    DatePicker("Time during this call", selection: $notes.meetTime, in: ...Date.now)
                }.disabled(lookup != nil)
                if lookup == nil {
                    Button("Check and import when ready") { lookup = UUID() }
                        .buttonStyle(.borderedProminent)
                        .disabled(account.isEmpty || MeetReference.code(notes.meetCode) == nil)
                } else {
                    HStack {
                        ProgressView().controlSize(.small)
                        Button("Stop checking") { lookup = nil; message = "Checking stopped." }
                    }
                }
            }
            if !message.isEmpty { Text(message).font(.callout).fixedSize(horizontal: false, vertical: true) }
            Divider()
            Text("Have a caption file instead?").font(.headline)
            Button("Review a text transcript…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.plainText]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                do {
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    guard let bytes = try handle.read(upToCount: 1_048_577), bytes.count <= 1_048_576,
                          let text = String(data: bytes, encoding: .utf8), notes.importMeet(text) else { throw ChatError.response }
                } catch { message = "Choose a text file of up to 1 MB." }
            }.disabled(lookup != nil)
        }
        .task(id: reload) {
            loading = true
            defer { if !Task.isCancelled { loading = false } }
            do {
                let apps = try await chat.api.apps()
                try Task.checkCancellation()
                accounts = apps.items.filter { $0.service == "meet" }
                if accounts.count == 1 { account = accounts[0].id }
                message = ""
            } catch {
                if !Task.isCancelled { message = "Couldn’t load Google Meet accounts. Refresh to try again." }
            }
        }
        .task(id: lookup) {
            guard let id = lookup, let code = MeetReference.code(notes.meetCode) else { return }
            let instant = notes.meetTime
            defer { if id == lookup { lookup = nil } }
            message = "Checking Google Meet…"
            do {
                let deadline = ContinuousClock.now + .seconds(14400)
                while ContinuousClock.now < deadline {
                    let check = try await chat.api.meet(account: account, code: code, at: instant, read: false)
                    guard !Task.isCancelled, id == lookup else { return }
                    switch check.state {
                    case "active": message = "Google is transcribing. Keep this window open."
                    case "processing": message = "Waiting for the transcript from Google."
                    case "off": message = "No transcript yet. Check again later, or choose On this Mac."; return
                    case "ready":
                        message = "Importing the Google transcript…"
                        let result = try await chat.api.meet(account: account, code: code, at: instant, read: true)
                        guard !Task.isCancelled, id == lookup else { return }
                        if let text = result.text, result.state == "ready", notes.importMeet(text) { return }
                        message = "Google’s transcript isn’t available. Ask the organizer for the text file."
                        return
                    default: message = "Couldn’t verify that call. Check the account, code and time."; return
                    }
                    try await Task.sleep(for: .seconds(30))
                }
                message = "No transcript after four hours. Try again later."
            } catch {
                guard !Task.isCancelled && id == lookup else { return }
                message = (error as? MeetImportError)?.errorDescription ?? "Google Meet couldn’t be reached. Try again."
            }
        }
        .onDisappear { lookup = nil }
    }
}
#endif
