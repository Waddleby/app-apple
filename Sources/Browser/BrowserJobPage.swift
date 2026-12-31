import SwiftUI

/// One job in the shared browser: what it needs, its live page, and everything that happened and was said.
/// It has its own thread, so the conversation only gets the start and the result.
struct BrowserJobPage: View {
    let chat: ServerChat
    let shown: BrowserWork
    var place: DetailPlace?
    @Environment(Model.self) private var model
    @State private var run: BrowserRun?
    @State private var failed = false
    @State private var retry = 0
    @State private var picked: Int?
    @State private var live: LiveBrowser?

    private var work: BrowserWork { shown.current(in: chat.workspace) }
    private var title: String { work.title ?? run?.title ?? "Browser" }
    private var name: String { chat.workspace?.identity?.name ?? "Pip" }

    var body: some View {
        Group {
            if let place {
                ProjectSheet(title: "Browser", place: place, composes: false) { _ in content } actions: {}
                    .safeAreaBar(edge: .bottom) { field }
            } else {
                ScrollView { content.frame(maxWidth: 620, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity) }
                    .background(Color.panel.ignoresSafeArea())
                    .safeAreaBar(edge: .bottom) { field }
                    .navigationTitle("Browser").inlineTitle()
            }
        }
        .task(id: [work.id, work.updated.description, work.state, String(retry)]) { await load() }
        .browserScreen(chat, job: work.id)
        // The page is live while someone looks at the job, and only then.
        .task(id: [String(work.going), String(model.browser == nil)]) {
            guard work.going, model.browser == nil else { return live = nil }
            let live = LiveBrowser(api: chat.api, job: work.id)
            self.live = live
            await live.run()
        }
    }

    private func load() async {
        do {
            let loaded = try await chat.api.browserRun(work.id)
            try Task.checkCancellation()
            run = loaded
            failed = false
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    /// The step on screen: the chosen one, or the newest with a picture.
    private var step: BrowserRun.Step? {
        let steps = run?.steps ?? []
        guard let picked, let at = steps.firstIndex(where: { $0.n == picked }) else { return steps.last { $0.picture } }
        return steps[at].picture ? steps[at] : steps[...at].last { $0.picture }
    }

    /// The result of a finished session. Of an earlier one the conversation only has a summary.
    private var report: BrowserRun.Message? { work.going ? nil : run?.messages?.last { $0.author == "pip" } }

    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                JobState(work: work)
                Text(verbatim: title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if work.state != "waiting" || work.said == nil, let line = work.detail { Text(verbatim: [work.doing, line].compactMap(\.self).joined(separator: " · ")).quietWords() }
                if work.state == "waiting", let said = work.said { JobText(said).padding(.top, 4) }
            }
            JobAnswers(chat: chat, work: work, place: "page") {
                if work.going {
                    let theirs = work.state == "waiting" && work.form == nil && work.question == nil
                    Button(theirs ? "Open the Page" : "Take Over") { model.openBrowser(chat.api, job: work.id, takes: true) }.buttonStyle(CardButtonStyle(prominent: theirs))
                }
                if !work.going, let link = work.page { Link("View the Page", destination: link) }
            }
            if let report {
                let text = DocumentBody(source: report.body, inChat: true, links: .overApp).fixedSize(horizontal: false, vertical: true)
                    .modifier(LinkMenu(text: report.body)).opensPages()
                    .frame(maxWidth: .infinity, alignment: .leading)
                // The conversation next to this shows the same.
                if chat.showsResult(of: work.id) { DisclosureGroup("Result") { text.padding(.top, 6) } } else { text }
            }
            if picked == nil, let live, live.window != nil {
                Button { model.openBrowser(chat.api, job: work.id) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(.red).accessibilityHidden(true)
                            Text("Live").fontWeight(.semibold)
                            if let site = URL(string: live.window?.url ?? "")?.site { Text(verbatim: site).foregroundStyle(.readable).lineLimit(1) }
                            Spacer()
                            Image(systemName: "arrow.up.left.and.arrow.down.right").foregroundStyle(.readable).accessibilityHidden(true)
                        }
                        .font(.subheadline)
                        LivePage(live: live).clipShape(.rect(cornerRadius: 10))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.12)) }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityHint("Shows the page in full")
            } else if let step {
                VStack(alignment: .leading, spacing: 8) {
                    EnlargingPicture(chat: chat, job: work.id, step: step.n, box: step.box)
                    if let picked, let chosen = run?.steps.first(where: { $0.n == picked }) { Text(verbatim: chosen.words).font(.footnote).foregroundStyle(.readable) }
                }
            }
            if let run { thread(run) } else if failed {
                Button("Couldn’t load the steps. Try again.") { retry += 1 }.buttonStyle(CardButtonStyle())
            } else { ProgressView().frame(maxWidth: .infinity) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct Entry: Identifiable {
        let id: String
        let at: Date
        var step: BrowserRun.Step?
        var message: BrowserRun.Message?
    }
    private func thread(_ run: BrowserRun) -> some View {
        let entries = (run.steps.map { Entry(id: "s\($0.n)", at: $0.at, step: $0) } + (run.messages ?? []).filter { $0 != report }.enumerated().map { Entry(id: "m\($0)", at: $1.at, message: $1) }).sorted { $0.at > $1.at }
        // With several tabs, "Read" or "Scrolled" alone doesn't say where.
        let several = Set(run.steps.map(\.tab)).count > 1
        return VStack(alignment: .leading, spacing: 0) {
            if !entries.isEmpty { Text("What Happened").font(.headline).padding(.bottom, 6).accessibilityAddTraits(.isHeader) }
            ForEach(entries) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(entry.at, format: .dateTime.hour().minute()).font(.subheadline).monospacedDigit().foregroundStyle(.readable)
                    if let message = entry.message {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: message.author == "you" ? "You" : name).font(.subheadline.weight(.semibold))
                            if message.author == "pip" {
                                DocumentBody(source: message.body, links: .overApp, selects: message.body.linkedPages.isEmpty).modifier(LinkMenu(text: message.body)).opensPages()
                            } else { JobText(message.body) }
                            ForEach(message.decision?.lines ?? [], id: \.self) { Text(verbatim: $0).font(.footnote).foregroundStyle(.readable) }
                        }
                    } else if let step = entry.step {
                        Button { picked = picked == step.n ? nil : step.n } label: {
                            Text(verbatim: step.words + (several && !step.site.isEmpty && !["open", "switch", "close"].contains(step.kind) ? " · " + step.site : "")).foregroundStyle(step.state == "failed" ? AnyShapeStyle(WordColor(.orange)) : AnyShapeStyle(.primary))
                                .fontWeight(picked == step.n ? .semibold : .regular)
                                #if os(iOS)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                                #else
                                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).contentShape(.rect)
                                #endif
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(picked == step.n ? .isSelected : []).accessibilityHint(picked == step.n ? "Goes back to the newest page" : "Shows the page at this step")
                    }
                }
                .padding(.vertical, entry.step == nil ? 9 : 0)
                Divider()
            }
        }
    }

    @ViewBuilder private var field: some View {
        if work.state != "stopped" {
            JobField(chat: chat, work: work, prompt: work.question != nil ? "Your answer" : work.going ? "Tell \(name) what to change" : "Ask for something else on this page")
                .id(work.id).chatColumn().padding(.vertical, 10)
        }
    }
}

extension BrowserRun.Step {
    /// What happened, in the words of the server's record.
    var words: String {
        let verbs = ["open": "Opened", "read": "Read", "look": "Looked at", "click": "Clicked", "type": "Typed in", "choose": "Chose", "scroll": "Scrolled", "back": "Went back", "share": "Shared", "form": "Prepared", "send": "Sent with", "switch": "Switched to", "close": "Closed"]
        return [verbs[kind], kind == "scroll" ? label.lowercased() : label].compactMap { $0?.nonEmpty }.joined(separator: " ") + (state == "failed" ? " · didn’t work" : "")
    }
}

/// Text of a job with its links. It is a report about a page, so nothing else in it is formatted. The page can influence it,
/// so its links follow the rules of a message, and the menu has their real addresses.
struct JobText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var words: AttributedString { text.inlineMarkdown?.underlinedLinks ?? AttributedString(text) }

    var body: some View {
        Text(words).fixedSize(horizontal: false, vertical: true)
            .modifier(DocumentSelection(on: text.linkedPages.isEmpty)).modifier(LinkMenu(text: text)).opensPages()
    }
}

/// Sends the owner's words to the job and not to the conversation.
struct JobField: View {
    let chat: ServerChat
    let work: BrowserWork
    let prompt: String
    /// Among other content instead of floating above it.
    var inline = false
    @Environment(Model.self) private var model
    @State private var sending = false
    @State private var problem: String?

    /// Folding an iPhone Duo rebuilds this view, so the words are kept outside of it.
    private var note: String {
        get { model.jobDrafts[work.id] ?? "" }
        nonmutating set { model.jobDrafts[work.id] = newValue.isEmpty ? nil : newValue }
    }

    var body: some View {
        let ready = !sending && !note.trimmed.isEmpty
        VStack(alignment: .leading, spacing: 6) {
            if let problem { Text(verbatim: problem).font(.callout).foregroundStyle(WordColor(.red)).padding(.horizontal, 12).padding(.vertical, 7).background(Color.panel, in: .rect(cornerRadius: 14)) }
            HStack(spacing: 6) {
                TextField(prompt, text: Binding { note } set: { note = $0 }, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).padding(.vertical, 8).disabled(sending)
                    #if os(macOS)
                    .onSubmit(send)
                    #endif
                Button(action: send) {
                    Image(systemName: "arrow.up").fontWeight(.semibold)
                        .foregroundStyle(ready ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .frame(width: 34, height: 34).background(ready ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary), in: .circle)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).disabled(!ready).accessibilityLabel("Send to This Job").help("Send to This Job").keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.leading, 16).padding(.trailing, 2)
            .modifier(FieldSurface(inline: inline))
        }
        .onChange(of: note) { if !note.isEmpty { problem = nil } }
    }

    private func send() {
        let text = note.trimmed
        guard !text.isEmpty, !sending else { return }
        sending = true
        Task {
            defer { sending = false }
            do {
                try await chat.api.tellBrowser(work.id, text, question: work.question?.id)
                note = ""
            } catch {
                problem = "Not sent. " + (error as? ChatError ?? .unavailable).localizedDescription
            }
            await chat.refresh()
        }
    }
}

/// Glass belongs to what floats above the content.
private struct FieldSurface: ViewModifier {
    let inline: Bool
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        if inline { content.background(.fill.tertiary, in: shape) } else { content.glassEffect(.regular.interactive(), in: shape) }
    }
}

/// Opens the shared browser itself, for the owner's own pages.
struct BrowserRow: View {
    let chat: ServerChat
    @Environment(Model.self) private var model
    var body: some View {
        Button { model.openBrowser(chat.api) } label: {
            ProjectRow(title: "Browser", note: "Browse on your server and stay signed in", icon: "macwindow", showsDisclosure: ProjectRow.linksNeedChevron)
        }
        .buttonStyle(.plain)
        .browserScreen(chat)
    }
}
