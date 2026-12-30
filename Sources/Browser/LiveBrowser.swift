import SwiftUI

/// The windows of the shared browser as the server shows them. It connects only while someone looks.
@Observable final class LiveBrowser {
    struct Window: Decodable, Equatable, Identifiable {
        let id, title, url, owner, driver: String
        let loading: Bool
        var run: String?
        /// A job can have several tabs, and Pip works in this one.
        var current: Bool?
        var mine: Bool { driver == "you" }
        var name: String { title.nonEmpty ?? URL(string: url)?.site.nonEmpty ?? "New window" }
    }
    struct Step: Decodable, Equatable {
        let window: String
        let n: Int
        let kind, state, label: String
        var box: BrowserRun.Box?
    }
    struct Question: Equatable {
        let kind, message, value: String
    }
    struct Choice: Decodable, Equatable { let label: String; let disabled, selected: Bool }

    private(set) var windows: [Window] = []
    private(set) var current = ""
    private(set) var image: CGImage?
    /// The page in its own points, which differ from the pixels of a picture.
    private(set) var page = CGSize.zero
    private(set) var step: Step?
    var question: Question?
    var choices: [Choice] = []
    private(set) var problem: String?
    private(set) var connected = false

    private let api: ChatAPI
    /// The window of this job comes first.
    private let job: String?
    private var socket: URLSessionWebSocketTask?

    init(api: ChatAPI, job: String? = nil) {
        self.api = api
        self.job = job
    }

    var window: Window? { windows.first { $0.id == current } }
    /// All tabs of the job that opened this one.
    func together(_ window: Window) -> [Window] { window.run == nil ? [window] : windows.filter { $0.run == window.run } }
    private func working(_ run: String?) -> Window? { windows.first { $0.run == run && $0.current == true } ?? windows.last { $0.run == run } }

    /// Stays connected until the task ends. A lost connection comes back by itself, and input is never repeated.
    func run() async {
        var wait = 1.0
        while !Task.isCancelled {
            do {
                let socket = try api.liveBrowser()
                self.socket = socket
                socket.resume()
                if !current.isEmpty { send(["type": "watch", "window": current]) }
                try await withTaskCancellationHandler {
                    while true {
                        switch try await socket.receive() {
                        case .string(let text): receive(Data(text.utf8))
                        case .data(let data): show(data)
                        @unknown default: break
                        }
                        wait = 1
                    }
                } onCancel: { socket.cancel(with: .goingAway, reason: nil) }
            } catch {}
            connected = false
            image = nil
            question = nil
            choices = []
            guard !Task.isCancelled else { break }
            if problem == nil { problem = "Reconnecting…" }
            try? await Task.sleep(for: .seconds(wait))
            wait = min(wait * 2, 15)
        }
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }

    func watch(_ id: String) {
        current = id
        image = nil
        page = .zero
        step = nil
        question = nil
        choices = []
        if !id.isEmpty { send(["type": "watch", "window": id]) }
    }
    func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message), let socket else { return }
        socket.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
    }
    /// Input counts only in a window the owner controls.
    func act(_ message: [String: Any]) {
        if window?.mine == true { send(message) }
    }
    func answer(_ accept: Bool, _ value: String? = nil) {
        question = nil
        var message: [String: Any] = ["type": "answer", "accept": accept]
        message["value"] = value
        send(message)
    }

    private func show(_ data: Data) {
        guard data.count > 4 else { return }
        let bytes = [UInt8](data.prefix(4))
        if let picture = AttachmentImport.bitmap(data.dropFirst(4)) {
            image = picture
            page = CGSize(width: Int(bytes[0]) << 8 | Int(bytes[1]), height: Int(bytes[2]) << 8 | Int(bytes[3]))
        }
        // The next picture comes after this. A slow connection skips some.
        send(["type": "seen"])
    }
    private func receive(_ data: Data) {
        struct Event: Decodable {
            let type: String
            var windows: [Window]?
            var window, kind, message, value: String?
            var step: Step?
            var steps: [Step]?
            var options: [Choice]?
        }
        guard let event = try? JSONDecoder().decode(Event.self, from: data) else { return }
        let here = event.window == nil || event.window == current
        switch event.type {
        case "state":
            connected = true
            problem = nil
            let before = window
            windows = event.windows ?? []
            // Pip went on in another tab. Whoever chose a tab themselves stays there.
            if let run = before?.run, before?.current == true || window == nil, let next = windows.first(where: { $0.run == run && $0.current == true }) {
                if next.id != current { watch(next.id) }
            } else if window == nil {
                let next = job.flatMap(working) ?? (job == nil ? windows.last { $0.mine } ?? windows.last : nil)
                if next != nil || !current.isEmpty { watch(next?.id ?? "") }
            }
        case "opened": if job == nil || window != nil, let id = event.window { watch(id) }
        case "steps" where here: step = event.steps?.last { $0.box != nil }
        case "step" where event.step?.window == current: step = event.step
        case "dialog" where here: question = Question(kind: event.kind ?? "alert", message: event.message ?? "", value: event.value ?? "")
        case "choices" where here: choices = event.options ?? []
        case "problem": problem = event.message
        default: break
        }
    }
}

/// The page as it looks now, with the place the assistant works on.
struct LivePage: View {
    let live: LiveBrowser
    var body: some View {
        if let image = live.image, live.page.width > 0 {
            Image(decorative: image, scale: 1).resizable().aspectRatio(live.page, contentMode: .fit)
                .overlay {
                    if let step = live.step, let box = step.box, live.window?.mine == false {
                        StepOutline(box: box, pageWidth: live.page.width).opacity(step.state == "doing" ? 1 : 0)
                    }
                }
                .accessibilityElement().accessibilityLabel("Picture of " + (live.window?.name ?? "the page")).accessibilityAddTraits(.isImage)
        } else {
            VStack(spacing: 10) {
                if live.problem == nil, !live.connected || live.window != nil { ProgressView() }
                Text(verbatim: live.problem ?? (live.connected && live.window == nil ? "This page is closed." : "Loading…")).quietWords().multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 160)
        }
    }
}

/// How far the owner zoomed into the page. The page itself keeps its shape on every device.
@Observable final class PageZoom {
    private(set) var scale: CGFloat = 1
    private(set) var origin = CGPoint.zero
    /// The page at its smallest, and the room there is to show it.
    private(set) var base = CGSize.zero
    private(set) var room = CGSize.zero

    var content: CGSize { CGSize(width: base.width * scale, height: base.height * scale) }
    var shown: CGSize { CGSize(width: min(room.width, content.width), height: min(room.height, content.height)) }

    /// Where the owner tapped last, as a part of the page.
    @ObservationIgnored var touched = CGPoint(x: 0.5, y: 0.5)
    @ObservationIgnored private var widened = false

    /// While the owner types, the keyboard leaves little height, so the page takes the full width around the last tap.
    func fit(_ page: CGSize, in room: CGSize, typing: Bool) {
        let ratio = page.width > 0 ? page.width / page.height : 1.6, width = min(room.width, room.height * ratio)
        self.room = room
        base = CGSize(width: width, height: width / ratio)
        let wide = min(4, room.width / max(1, width))
        if typing, widened || scale < wide {
            (scale, widened) = (wide, true)
            origin = CGPoint(x: 0, y: room.height / 2 - touched.y * content.height)
        } else if !typing, widened { reset() }
        move(.zero)
    }
    func zoom(_ factor: CGFloat, at point: CGPoint) {
        let next = min(4, max(1, scale * factor)), change = next / scale
        (scale, widened) = (next, false)
        origin = CGPoint(x: point.x - (point.x - origin.x) * change, y: point.y - (point.y - origin.y) * change)
        move(.zero)
    }
    func reset() { (scale, origin, widened) = (1, .zero, false) }
    /// Moves the view and returns what is left at its edge, which then scrolls the page.
    @discardableResult func move(_ by: CGSize) -> CGSize {
        let wanted = CGPoint(x: origin.x + by.width, y: origin.y + by.height)
        origin = CGPoint(x: min(0, max(shown.width - content.width, wanted.x)), y: min(0, max(shown.height - content.height, wanted.y)))
        return CGSize(width: wanted.x - origin.x, height: wanted.y - origin.y)
    }
}

/// The browser as the owner opened it. It belongs to the app and not to a view, because folding an iPhone Duo or
/// turning it rebuilds the views, and the page, its zoom and the connection have to survive that.
@Observable final class BrowserSeat: Identifiable {
    let job: String?
    let live: LiveBrowser
    let zoom = PageZoom()
    /// The owner asked for control on the way here.
    fileprivate(set) var takes: Bool
    private let running: Task<Void, Never>

    init(api: ChatAPI, job: String? = nil, takes: Bool = false) {
        let live = LiveBrowser(api: api, job: job)
        self.job = job
        self.takes = takes
        self.live = live
        running = Task { await live.run() }
    }
    func leave() { running.cancel() }
}

extension Model {
    func openBrowser(_ api: ChatAPI, job: String? = nil, takes: Bool = false) {
        closeBrowser()
        browser = BrowserSeat(api: api, job: job, takes: takes)
    }
    func closeBrowser() {
        browser?.leave()
        browser = nil
    }
}

extension View {
    /// Shows the browser in full when it was opened for this job, or without one.
    func browserScreen(_ chat: ServerChat, job: String? = nil) -> some View { modifier(BrowserCover(chat: chat, job: job)) }
}

private struct BrowserCover: ViewModifier {
    let chat: ServerChat
    let job: String?
    @Environment(Model.self) private var model

    private var seat: BrowserSeat? { model.browser?.job == job ? model.browser : nil }
    func body(content: Content) -> some View {
        #if os(iOS)
        // A view that goes away while the display folds must not close the browser. The next one shows it again.
        content.fullScreenCover(item: Binding { seat } set: { _ in }) { BrowserScreen(chat: chat, seat: $0) }
        #else
        content.sheet(item: Binding { seat } set: { if $0 == nil { model.closeBrowser() } }) { BrowserScreen(chat: chat, seat: $0) }
        #endif
    }
}

/// The whole browser: the owner sees every window, takes one over and uses it with their own hands.
/// What they look at is on one side and what they touch is on the other, so an iPhone Duo can stand on a table.
struct BrowserScreen: View {
    let chat: ServerChat
    let seat: BrowserSeat
    @Environment(Model.self) private var model
    @State private var address = ""
    @State private var typing = false
    @State private var reply = ""
    @State private var stopping = false
    @FocusState private var addressing: Bool

    private var live: LiveBrowser { seat.live }
    private var zoom: PageZoom { seat.zoom }
    private var name: String { chat.workspace?.identity?.name ?? "Pip" }
    private var site: String { URL(string: live.window?.url ?? "")?.site ?? "" }
    private var speaker: String { site.isEmpty ? "The page says" : site + " says" }
    /// What is offered here always belongs to the window on screen. The job this was opened for only counts until it has one.
    private var work: BrowserWork? { live.window.map { chat.browserJob($0.run) } ?? chat.browserJob(seat.job) }

    // In parts, because one expression with all of them takes the compiler ten seconds or more on each platform.
    private var screen: some View {
        NavigationStack {
            arranged
                .background(Color.panel.ignoresSafeArea())
                .navigationTitle(work?.title ?? live.window?.name ?? "Browser")
                .navigationSubtitle(site).inlineTitle()
                .toolbar { tools }
        }
        #if os(macOS)
        .frame(minWidth: 760, idealWidth: 1080, minHeight: 600, idealHeight: 820)
        #endif
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { model.closeBrowser() } }
        ToolbarItem(placement: .primaryAction) { if let work { windowMenu.stopsJob(work, chat, $stopping) } else { windowMenu } }
    }

    private var following: some View {
        screen
        // Like in Safari: the site, and the whole address while the owner changes it.
        .onChange(of: live.window?.url, initial: true) { if !addressing { address = site } }
        .onChange(of: addressing) { address = addressing ? live.window?.url ?? "" : site }
        .onChange(of: live.current) {
            zoom.reset()
            (typing, addressing) = (false, false)
        }
        .onChange(of: live.window?.mine) { if live.window?.mine != true { typing = false } }
        .onChange(of: live.window) {
            guard seat.takes, let window = live.window, window.run == seat.job else { return }
            seat.takes = false
            if !window.mine { live.send(["type": "take"]) }
        }
    }

    var body: some View {
        following
        .alert(speaker, isPresented: .init { live.question != nil } set: { if !$0 { live.question = nil } }, presenting: live.question) { question in
            if question.kind == "prompt" { TextField("Answer", text: $reply) }
            Button("OK") { live.answer(true, question.kind == "prompt" ? reply : nil) }
            if question.kind != "alert" { Button("Cancel", role: .cancel) { live.answer(false) } }
        } message: { Text(verbatim: $0.message) }
        .onChange(of: live.question) { reply = live.question?.value ?? "" }
        .confirmationDialog("Choose", isPresented: .init { !live.choices.isEmpty } set: { if !$0 { live.choices = [] } }) {
            ForEach(live.choices.enumerated(), id: \.offset) { index, choice in
                Button(choice.label.nonEmpty ?? "–") { live.send(["type": "choose", "index": index]) }.disabled(choice.disabled)
            }
        }
    }

    /// Pip needs an answer, so there has to be room for it next to the page.
    private var asks: Bool { live.window?.mine != true && (work?.form != nil || work?.question != nil || (work?.state == "waiting" && work?.said != nil)) }

    private var arranged: some View {
        GeometryReader { space in
            let wide = space.size.width > 500 && space.size.width > space.size.height
            if folds(space) {
                #if os(iOS)
                ArrangementView { page(apart: true).padding(12) } secondary: { deck.safeAreaBar(edge: .bottom) { bar } }
                    .arrangementViewStyle(.split)
                #endif
            } else if wide, asks {
                HStack(spacing: 0) {
                    page().padding(.leading, 12)
                    deck.frame(width: 300)
                }
                .safeAreaBar(edge: .bottom) { bar }
            } else if wide {
                page().padding(.horizontal, 12)
                    .safeAreaBar(edge: .bottom) {
                        HStack(spacing: 0) {
                            if let window = live.window, window.owner == "pip" {
                                let narrow = space.size.width < 760
                                control(window, short: narrow, floats: true).frame(maxWidth: narrow ? 240 : 330).padding(.leading, 16)
                            }
                            bar
                        }
                    }
            } else {
                VStack(spacing: 0) {
                    page().frame(height: typing ? nil : pageHeight(space.size))
                    deck.frame(maxHeight: typing ? 0 : .infinity).opacity(typing ? 0 : 1).accessibilityHidden(typing)
                }
                .safeAreaBar(edge: .bottom) {
                    VStack(spacing: 0) {
                        // Who has the page stays in view above the keyboard.
                        if typing, let window = live.window, window.owner == "pip" { control(window, short: true, floats: true).padding(.horizontal, 16).padding(.top, 8) }
                        bar
                    }
                }
            }
        }
    }
    /// Whether the display is folded into two halves right now, like an iPhone Duo standing on a table.
    private func folds(_ space: GeometryProxy) -> Bool {
        #if os(iOS)
        !space.reservedRegions(kind: .division).isEmpty
        #else
        false
        #endif
    }
    /// A zoomed page may take most of an upright display. What Pip says stays reachable below it.
    private func pageHeight(_ space: CGSize) -> CGFloat { min(space.height * 0.78, space.width / 1.6 * zoom.scale) }

    /// `apart` is a page on its own half of a folded display, where the keyboard takes nothing away from it.
    private func page(apart: Bool = false) -> some View {
        GeometryReader { space in
            let typing = typing && !apart
            LivePage(live: live).accessibilityHidden(live.image != nil).frame(width: zoom.content.width, height: zoom.content.height)
                .offset(x: zoom.origin.x, y: zoom.origin.y)
                .frame(width: zoom.shown.width, height: zoom.shown.height, alignment: .topLeading).clipped()
                .overlay { if live.image != nil { PageInput(live: live, zoom: zoom, typing: $typing, mine: live.window?.mine == true) } }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .onChange(of: [space.size, live.page, CGSize(width: typing ? 1 : 0, height: 0)], initial: true) { zoom.fit(live.page, in: space.size, typing: typing) }
        }
    }

    private var deck: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let window = live.window, window.owner == "pip" { control(window) }
                if let work {
                    let said = work.state == "waiting" && work.yours != true ? work.said : nil
                    if let said { JobText(said) }
                    if let question = work.question?.text, said?.contains(question) != true { Text(verbatim: question).fontWeight(.semibold) }
                    JobAnswers(chat: chat, work: work, place: "screen") {}
                    if work.question != nil { JobField(chat: chat, work: work, prompt: "Your answer", inline: true) }
                }
            }
            .frame(maxWidth: 620, alignment: .leading).padding(16).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The site where the job goes on, if the owner looks at another tab of it.
    private var elsewhere: String? {
        guard let window = live.window, let other = live.together(window).first(where: { $0.current == true }), other != window else { return nil }
        return URL(string: other.url)?.site.nonEmpty ?? "another tab"
    }
    private func control(_ window: LiveBrowser.Window, short: Bool = false, floats: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: window.mine ? short ? "You’re in control" : "You’re in control. \(name) can’t see or use this window." : work?.state == "waiting" ? "\(name) waits for you" : work?.going == false ? "Done" : elsewhere.map { "\(name) works in \($0)" } ?? "\(name) works here").font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            let turn = Button(window.mine ? "Hand Back" : "Take Over") {
                live.send(["type": window.mine ? "give" : "take"])
                typing = false
            }
            // Next to the glass of the address bar it is glass as well. Among content it is not.
            Group { if floats { turn.buttonStyle(.glassProminent) } else { turn.buttonStyle(.borderedProminent) } }
                .buttonBorderShape(.capsule).controlSize(.large).fixedSize()
        }
    }

    private var bar: some View {
        let mine = live.window?.mine == true
        return GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                // The address gets the whole row while the owner changes it, like in Safari.
                if !addressing { Button("Back", systemImage: "chevron.backward") { live.act(["type": "back"]) }.disabled(!mine).help("Back").keyboardShortcut("[") }
                TextField("Search or enter an address", text: $address)
                    .textFieldStyle(.plain).focused($addressing).autocorrectionDisabled().submitLabel(.go)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).keyboardType(.webSearch)
                    #endif
                    .padding(.horizontal, 16).frame(minHeight: 44).glassEffect(.regular.interactive(), in: .capsule)
                    .onSubmit(open)
                if !addressing { Button("Reload", systemImage: "arrow.clockwise") { live.act(["type": "reload"]) }.disabled(!mine).help("Reload").keyboardShortcut("r") }
                #if os(iOS)
                if !addressing { Button(typing ? "Hide Keyboard" : "Show Keyboard", systemImage: typing ? "keyboard.chevron.compact.down" : "keyboard") { typing.toggle() }.disabled(!mine) }
                #endif
            }
            .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
        }
        .background { Button("Edit Address") { addressing = true }.keyboardShortcut("l").opacity(0).accessibilityHidden(true) }
        .animation(.snappy, value: addressing)
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func open() {
        let typed = address.trimmed
        guard !typed.isEmpty else { return }
        // A page the assistant works on stays as it is.
        live.send(["type": live.window?.mine == true ? "go" : "open", "address": typed])
    }

    private func item(_ window: LiveBrowser.Window, _ title: String, _ about: String? = nil) -> some View {
        Button { live.watch(window.id) } label: {
            Text(verbatim: title)
            if let about { Text(verbatim: about) }
            Image(systemName: window.id == live.current ? "checkmark" : "macwindow")
        }
    }
    private var windowMenu: some View {
        Menu("Windows", systemImage: "square.on.square") {
            ForEach(live.windows) { window in
                let tabs = live.together(window), title = chat.browserJob(window.run)?.title ?? window.name
                if tabs.count == 1 { item(window, (window.owner == "pip" ? name + ": " : "") + title) } else if window == tabs.first {
                    // The tabs of one job stand together, each with its site.
                    Section(name + ": " + title) { ForEach(tabs) { tab in
                            // Two of them can show the same site.
                            let site = URL(string: tab.url)?.site.nonEmpty
                            item(tab, site ?? (tab.loading ? "Loading…" : "New Tab"), site == nil ? nil : tab.title.nonEmpty)
                        } }
                }
            }
            Divider()
            if let work, chat.workItem(work.id)?.actions?.stop != nil {
                Button("Stop This Job…", systemImage: "stop.circle", role: .destructive) { stopping = true }
            }
            Button("New Window", systemImage: "plus") { live.send(["type": "open"]) }
            if let window = live.window, window.mine, !(window.owner == "pip" && chat.browserJob(window.run)?.going == true) {
                Button("Close Window", systemImage: "xmark") { live.send(["type": "close"]) }
            }
        }
    }
}

// MARK: - Input

#if os(iOS)
/// Touches and keys of the owner, for the page in the picture. A tap clicks and two fingers zoom.
/// A drag moves a zoomed page to its edge and then scrolls it.
private struct PageInput: UIViewRepresentable {
    let live: LiveBrowser
    let zoom: PageZoom
    @Binding var typing: Bool
    let mine: Bool

    func makeUIView(context: Context) -> Pad { Pad(live: live, zoom: zoom) }
    func updateUIView(_ pad: Pad, context: Context) {
        pad.ended = { typing = false }
        pad.accessibilityTraits = mine ? .allowsDirectInteraction : .image
        if typing && !pad.isFirstResponder { pad.becomeFirstResponder() }
        if !typing && pad.isFirstResponder { _ = pad.resignFirstResponder() }
    }

    final class Pad: UIView, UIKeyInput {
        let live: LiveBrowser
        let zoom: PageZoom
        var ended: () -> Void = {}
        private var last = CGPoint.zero
        var autocorrectionType = UITextAutocorrectionType.no
        var autocapitalizationType = UITextAutocapitalizationType.none
        var spellCheckingType = UITextSpellCheckingType.no

        init(live: LiveBrowser, zoom: PageZoom) {
            self.live = live
            self.zoom = zoom
            super.init(frame: .zero)
            addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch)))
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
            addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan)))
            isAccessibilityElement = true
            accessibilityLabel = "The page"
            accessibilityHint = "This is a picture of the website, so VoiceOver can’t read what is on it."
            accessibilityTraits = .allowsDirectInteraction
        }
        required init?(coder: NSCoder) { nil }

        private func spot(_ point: CGPoint) -> [String: Any] {
            let scale = live.page.width / max(1, zoom.content.width)
            return ["x": ((point.x - zoom.origin.x) * scale).rounded(), "y": ((point.y - zoom.origin.y) * scale).rounded()]
        }
        @objc private func tap(_ gesture: UITapGestureRecognizer) {
            let point = gesture.location(in: self), at = spot(point)
            zoom.touched = CGPoint(x: (point.x - zoom.origin.x) / max(1, zoom.content.width), y: (point.y - zoom.origin.y) / max(1, zoom.content.height))
            for event in ["down", "up"] { live.act(at.merging(["type": "pointer", "event": event, "clicks": 1]) { $1 }) }
        }
        @objc private func pan(_ gesture: UIPanGestureRecognizer) {
            let now = gesture.location(in: self), scale = live.page.width / max(1, zoom.content.width)
            if gesture.state == .changed {
                let rest = zoom.move(CGSize(width: now.x - last.x, height: now.y - last.y))
                if rest != .zero { live.act(spot(now).merging(["type": "wheel", "dx": -rest.width * scale, "dy": -rest.height * scale]) { $1 }) }
            }
            last = now
        }
        @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
            zoom.zoom(gesture.scale, at: gesture.location(in: self))
            gesture.scale = 1
        }

        override var canBecomeFirstResponder: Bool { true }
        override func resignFirstResponder() -> Bool {
            ended()
            return super.resignFirstResponder()
        }
        var hasText: Bool { true }
        func insertText(_ text: String) { if text == "\n" { press("Enter") } else { live.act(["type": "text", "text": text]) } }
        func deleteBackward() { press("Backspace") }
        private func press(_ key: String) { for event in ["down", "up"] { live.act(["type": "key", "event": event, "key": key, "code": key]) } }
    }
}
#else
/// Mouse and keys of the owner, for the page in the picture.
private struct PageInput: NSViewRepresentable {
    let live: LiveBrowser
    let zoom: PageZoom
    @Binding var typing: Bool
    let mine: Bool

    func makeNSView(context: Context) -> Pad { Pad(live: live) }
    func updateNSView(_ pad: Pad, context: Context) {
        // Keys go to the page only while the owner has it.
        if !mine, pad.window?.firstResponder === pad { pad.window?.makeFirstResponder(nil) }
    }

    final class Pad: NSView {
        let live: LiveBrowser
        init(live: LiveBrowser) {
            self.live = live
            super.init(frame: .zero)
            setAccessibilityElement(true)
            setAccessibilityLabel("The page")
            setAccessibilityHelp("This is a picture of the website, so VoiceOver can’t read what is on it.")
        }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { live.window?.mine == true }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
        }

        private func pointer(_ event: NSEvent, _ kind: String) {
            let point = convert(event.locationInWindow, from: nil), scale = live.page.width / max(1, bounds.width)
            var message: [String: Any] = ["type": "pointer", "event": kind, "x": (point.x * scale).rounded(), "y": (point.y * scale).rounded()]
            if kind != "move" { message["clicks"] = min(3, max(1, event.clickCount)) }
            live.act(message)
        }
        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            pointer(event, "down")
        }
        override func mouseUp(with event: NSEvent) { pointer(event, "up") }
        override func mouseMoved(with event: NSEvent) { pointer(event, "move") }
        override func mouseDragged(with event: NSEvent) { pointer(event, "move") }
        override func scrollWheel(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil), scale = live.page.width / max(1, bounds.width), unit = event.hasPreciseScrollingDeltas ? scale : 24
            live.act(["type": "wheel", "x": (point.x * scale).rounded(), "y": (point.y * scale).rounded(), "dx": -event.scrollingDeltaX * unit, "dy": -event.scrollingDeltaY * unit])
        }

        private static let names: [UInt16: String] = [36: "Enter", 76: "Enter", 48: "Tab", 51: "Backspace", 117: "Delete", 53: "Escape", 123: "ArrowLeft", 124: "ArrowRight", 125: "ArrowDown", 126: "ArrowUp", 115: "Home", 119: "End", 116: "PageUp", 121: "PageDown"]
        override func keyDown(with event: NSEvent) { key(event, "down") }
        override func keyUp(with event: NSEvent) { key(event, "up") }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard live.window?.mine == true, window?.firstResponder === self, event.modifierFlags.contains(.command), let key = event.charactersIgnoringModifiers else { return false }
            if key == "v", let text = NSPasteboard.general.string(forType: .string) {
                live.act(["type": "text", "text": String(text.prefix(20000))])
                return true
            }
            guard ["a", "z"].contains(key) else { return false }
            self.key(event, "down")
            self.key(event, "up")
            return true
        }
        private func key(_ event: NSEvent, _ kind: String) {
            let named = Self.names[event.keyCode]
            guard let key = named ?? event.characters, !key.isEmpty else { return }
            let flags = event.modifierFlags
            live.act(["type": "key", "event": kind, "key": key, "code": named ?? "", "shift": flags.contains(.shift), "alt": named != nil && flags.contains(.option), "command": flags.contains(.command)])
        }
    }
}
#endif
