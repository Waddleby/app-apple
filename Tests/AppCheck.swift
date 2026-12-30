// The checks run inside the Mac app: ci.py links this folder with the app's own objects. No microphone, account or Keychain.
import AppKit
import SwiftUI
@_private(sourceFile: "LiveCall.swift") import Waddleby
@_private(sourceFile: "LivePeer.swift") import Waddleby
@_private(sourceFile: "ManagedGoal.swift") import Waddleby
@_private(sourceFile: "ProjectLimits.swift") import Waddleby
@_private(sourceFile: "ServerChat.swift") import Waddleby
@_private(sourceFile: "VoiceSession.swift") import Waddleby
@_private(sourceFile: "WaddlebyApp.swift") import Waddleby

let folder = URL(filePath: FileManager.default.currentDirectoryPath)

/// The entry point of the checks. Each group runs in a process of its own, so one that crashes hides no other.
@_cdecl("waddleby_check") func start() -> Int32 {
    let environment = ProcessInfo.processInfo.environment, address = environment["WADDLEBY_STUB"] ?? ""
    MainActor.assumeIsolated {
        func begin(_ check: @escaping @MainActor @Sendable () async throws -> Void) {
            Task {
                // A crash or a hang ends the check from outside, see Tests/ChatStub.py.
                do { try await check() } catch { fatalError("\(error)") }
                exit(0)
            }
        }
        switch environment["WADDLEBY_CHECK"] {
        case "server": begin { try await ServerChatCheck.run(address) }
        case "device": begin(DeviceCheck.run)
        case "app":
            NSApplication.shared.setActivationPolicy(.prohibited)
            begin { try await checkApp(address) }
        default:
            begin { try await checkWindows(address) }
            WaddlebyApp.main()
        }
        RunLoop.main.run()
    }
    return 1
}

/// Waits for a state, never for a fixed time. The limit only ends a hang.
private func until(_ problem: String, _ done: () -> Bool) async {
    let limit = ContinuousClock.now + .seconds(40)
    while !done() {
        precondition(ContinuousClock.now < limit, problem)
        try? await Task.sleep(for: .milliseconds(10))
    }
}

/// Makes chats of one account, each like another start of the app.
private func chats(_ address: String) throws -> (ChatPage?) throws -> ServerChat {
    let api = try ChatAPI(address: address, token: String(repeating: "a", count: 64))
    let account = ChatAccount(id: UUID(), origin: api.origin, token: api.token, chatId: "main")
    let outbox = ChatOutbox(account.id, directory: folder)
    return { try ServerChat(account: account, api: api, outbox: outbox, first: $0) }
}

/// What needs no window. It runs after every change, so nothing appears and nothing takes the focus.
private func checkApp(_ address: String) async throws {
    let chat = try chats(address)
    try checkManagedCall(chat)
    try checkCall(chat(nil))
    checkSystemCall()
    try await checkTopicForms(chat)
}

/// The app opens as usual, and the checks start next to it.
private func checkWindows(_ address: String) async throws {
    await until("The app opened no window") { NSApp?.windows.contains(where: \.isVisible) == true }
    let chat = try chats(address)
    try await checkConversation(chat)
    try await checkCallGoesOn(chat)
    try await checkAnswerKeys(chat)
    try await checkApprovals(chat)
    try await checkNotification(chat)
}

/// A conversation opens with its newest message on screen.
private func checkConversation(_ chat: (ChatPage?) throws -> ServerChat) async throws {
    let rows = (1...50).map { ServerMessage(id: "\($0)", seq: $0, author: $0 % 2 == 0 ? .assistant : .owner, body: "Message \($0)", createdAt: .now, state: $0 % 2 == 0 ? nil : .completed) }
    let model = Model()
    model.server = try chat(ChatPage(chatId: "main", messages: rows, more: false, mode: .codex))
    let (window, view) = show(Chat(server: model.server!).environment(model), height: 700)
    defer { window.close() }
    func onScreen(_ element: NSObject) -> Bool {
        if let label = read("accessibilityLabel", of: element) as? String ?? read("accessibilityValue", of: element) as? String, label.contains("Message 50"),
           let frame = (element as? NSAccessibilityElementProtocol)?.accessibilityFrame(), window.frame.intersects(frame), frame.height > 0 { return true }
        return children(of: element).contains(where: onScreen)
    }
    await until("The newest message is not on screen") { onScreen(view) }
    print("PASS a conversation opens with its newest message")
}

/// An open form saves although Pip changed something else in the topic. It refuses only if its own part changed elsewhere.
/// Tests/ChatStub.py asserts what was saved.
private func checkTopicForms(_ chat: (ChatPage?) throws -> ServerChat) async throws {
    func trip(_ version: Int, goal: String = "See Kyoto", budget: String = "900") throws -> ChatPage {
        let topic = #"{"id":"trip","title":"Japan","status":"","pinned":false,"archived":false,"rev":\#(version),"managedGoal":"\#(goal)","limits":{"budget":"\#(budget)"}}"#
        let workspace = #"{"version":\#(version),"topics":[\#(topic)],"tasks":[]}"#
        return ChatPage(chatId: "main", messages: [], more: false, mode: .codex,
                        workspace: try JSONDecoder().decode(ChatWorkspace.self, from: Data(workspace.utf8)))
    }
    let chat = try chat(trip(1)), topic = chat.workspace!.topics[0]
    let goal = GoalEditor(chat: chat, topic: topic), requirements = ProjectLimitsEditor(chat: chat, topic: topic)
    chat.workspace = try trip(2).workspace
    goal.save()
    await until("The goal was not saved") { chat.workspace?.version == 3 }
    chat.workspace = try trip(4).workspace
    requirements.save(ProjectLimits(budget: "1000"))
    await until("The requirements were not saved") { chat.workspace?.version == 5 }
    await until("Saving did not end") { !chat.changingWork }
    chat.workspace = try trip(6, goal: "See Osaka", budget: "1200").workspace
    goal.save()
    requirements.save(ProjectLimits(budget: "1000"))
    // A save would start in a task of its own.
    await Task.yield()
    precondition(!chat.changingWork && chat.workspace?.version == 6, "A form replaced a change made elsewhere")
    print("PASS open forms of a topic save next to other changes and never over their own")
}

// MARK: - Calls

private extension LiveCall {
    func inject(_ type: String, _ text: String? = nil, at start: Int = 0) {
        accept(LiveConversation.Event(type: type, event_id: UUID().uuidString, start_ms: start, end_ms: start + 100,
                                      offset_ms: nil, delta: text, delegation: nil))
    }
}

/// The server sends the requests of a managed call. If the app did too, each would run twice.
private func checkManagedCall(_ chat: (ChatPage?) throws -> ServerChat) throws {
    let call = LiveCall(chat: try chat(ChatPage(chatId: "main", messages: [], more: false, mode: .codex)), topic: nil)
    call.ready = true
    call.managed = true
    call.inject("session.input_transcript.delta", "Check the trains")
    call.accept(LiveConversation.Event(type: "session.delegation.created", event_id: "handoff", start_ms: nil, end_ms: nil,
                                       offset_ms: 110, delta: nil, delegation: .init(id: "d1", target: "client")))
    precondition(call.delegation == nil && call.requested == nil, "The app sent a request the server already has")
}

/// The microphone is on only when the owner wants it, and what was said is kept.
private func checkCall(_ chat: ServerChat) {
    let model = Model(), call = model.call
    model.callHistory = CallHistory(directory: folder)
    model.server = chat
    call.open(model)
    let live = call.live!
    live.toggleMic()
    live.inject("session.started")
    live.inject("session.started")
    precondition(call.timerStart != nil && !call.micOn, "Muted while connecting has to stay muted")
    live.inject("session.input_transcript.delta", "Water the garden", at: 70_000)
    live.toggleMic()
    precondition(call.micOn)
    model.server = nil
    call.end(model)
    precondition(call.live == nil && live.closed && !live.micOn, "The microphone stayed on after the call")
    let saved = model.callHistory.entries.last?.callID.flatMap(model.callHistory.session)
    precondition(saved?.turns == ["You: Water the garden"])
    print("PASS a call: mute, one sender, end and transcript")
}

/// What the system reports late or on its own never opens the microphone.
private func checkSystemCall() {
    var rules = SystemCallRules()
    let on = UUID(), off = UUID()
    // Unmute and mute in the app. iOS repeats both, and the "on" comes last.
    rules.told(true, as: on)
    rules.told(false, as: off)
    precondition(!rules.microphone(on: true, as: on).follow && !rules.microphone(on: false, as: off).follow)
    precondition(rules.microphone(on: false, as: UUID()).follow, "Mute on the Lock Screen has to count")
    precondition(!rules.microphone(on: true, as: UUID()).follow, "A late repeat opened the microphone")
    precondition(rules.microphone(on: true, as: UUID()).follow, "Unmute on the Lock Screen has to count")
    // Refused, although the repeat came. The next real one still counts, and so does the next late one.
    let refused = UUID(), again = UUID()
    rules.told(true, as: refused)
    _ = rules.microphone(on: true, as: UUID())
    rules.refused(true, as: refused)
    rules.told(true, as: again)
    precondition(!rules.microphone(on: true, as: UUID()).follow, "A late repeat after a refusal opened the microphone")
    // A phone call lets Pip come back. A hold that the owner chose stays, also when someone else rings.
    rules.hold(true, otherCall: true)
    precondition(rules.comesBack)
    rules.hold(false, otherCall: false)
    rules.hold(true, otherCall: false)
    rules.hold(true, otherCall: true)
    precondition(!rules.comesBack, "Pip left a hold that the owner chose")
    print("PASS a call shown by the system: late repeats and holds")
}

/// The microphone stays as the owner left it, only a real end hangs up, and a forgotten call doesn't run on.
/// Signing out and removing this device end it too.
private func checkCallGoesOn(_ chat: (ChatPage?) throws -> ServerChat) async throws {
    let model = Model(), call = model.call
    model.callHistory = CallHistory(directory: folder)
    func begin(_ server: ServerChat? = nil) throws -> LiveCall {
        model.server = try server ?? chat(nil)
        call.open(model)
        let live = call.live!
        live.run?.cancel()
        live.inject("session.started")
        return live
    }
    // The window can go. The call stays and reads the answers instead.
    let server = try chat(nil)
    model.server = server
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: Workspace().environment(model).environment(\.scenePhase, .active))
    window.makeKeyAndOrderFront(nil)
    await until("The window reads no messages") { server.reading }
    var live = try begin(server)
    server.readProblem = .unavailable
    window.close()
    window.contentView = nil
    await until("Without a window the call reads no answers") { server.reading && server.readProblem == nil }
    precondition(!live.closed, "Closing the window ended the call")
    let peer = try LivePeer()
    live.peer = peer
    live.inject("error")
    precondition(!live.closed, "A harmless error ended the call")
    for muted in [true, false] {
        live.setMic(!muted)
        live.receive(.dropped)
        live.inject("session.input_transcript.delta", "Said \(muted). ", at: muted ? 1_000 : 9_000)
        live.receive(.connected)
        live.hold(true)
        precondition(!peer.mic.isEnabled, "Pip listened during another call")
        live.hold(false)
        precondition(live.connected && peer.mic.isEnabled == !muted, "The microphone came back different")
    }
    let last = live.heard
    live.check(at: last + LiveCall.quiet - .seconds(1))
    precondition(!live.closed)
    live.check(at: last + LiveCall.quiet)
    precondition(live.closed && !peer.mic.isEnabled, "A forgotten call went on")
    // Nobody has to come back for this.
    precondition(model.callHistory.entries.last?.callID.flatMap(model.callHistory.session)?.turns == ["You: Said true.", "You: Said false."])
    call.end(model)
    live = try begin()
    live.heard = .now + LiveCall.longest
    live.check(at: .now + LiveCall.longest)
    precondition(live.closed, "Talk in the room kept a forgotten call going")
    call.end(model)
    // Work that runs keeps a silent call open for a while, and not for good.
    let job = ServerMessage(id: "job", seq: 1, author: .owner, body: "Compare the trains", createdAt: .now, state: .running)
    live = try begin(chat(ChatPage(chatId: "main", messages: [job], more: false, mode: .codex)))
    live.details.requests = [job.id]
    let asked = live.heard
    for minutes in stride(from: 1, through: 14, by: 1) { live.check(at: asked + .seconds(minutes * 60)) }
    precondition(!live.closed, "The call ended while Pip was working")
    live.check(at: asked + LiveCall.work + LiveCall.quiet)
    precondition(live.closed, "Work kept a forgotten call going")
    call.end(model)
    // Hours on hold while the app slept: it ends before it listens.
    live = try begin()
    let slept = try LivePeer()
    live.peer = slept
    live.hold(true)
    live.heard = .now - LiveCall.quiet
    live.hold(false)
    precondition(live.closed && !slept.mic.isEnabled, "A call that was over listened again")
    call.end(model)
    // The app died. The next start finds the call.
    live = try begin()
    live.inject("session.input_transcript.delta", "Call the plumber")
    let (session, details) = call.summary(of: live, model)!
    model.callHistory.backUp(session, details: details)
    let id = session.id, folder = folder.appending(path: "PendingCalls"), copy = folder.appending(path: id.uuidString + ".json")
    let kept = try Data(contentsOf: copy)
    call.end(model)
    precondition(!FileManager.default.fileExists(atPath: copy.path), "The copy of a saved call stayed")
    let next = URL(filePath: FileManager.default.currentDirectoryPath).appending(path: "NextStart")
    try FileManager.default.createDirectory(at: next.appending(path: "PendingCalls"), withIntermediateDirectories: true)
    try kept.write(to: next.appending(path: "PendingCalls/\(id.uuidString).json"))
    precondition(CallHistory(directory: next).session(id)?.turns == ["You: Call the plumber"], "A crash lost the call")
    live = try begin()
    model.server = nil
    precondition(live.closed && call.live == nil, "The call outlived the connection to the server")
    live = try begin()
    await Task.yield()
    precondition(!live.closed)
    model.server!.readProblem = .unauthorized
    await until("The call outlived this device") { live.closed }
    precondition(live.status.contains("removed from the server"))
    call.end(model)
    print("PASS a call goes on when it should and ends when it should")
}

// MARK: - Prompts

private func prompt(_ json: String) throws -> Prompt {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(Prompt.self, from: Data(json.utf8))
}

private func page(_ prompts: [Prompt], version: Int) throws -> ChatPage {
    ChatPage(prompts: Prompts(prompts), chatId: "main", messages: [], more: false, mode: .codex,
             workspace: try JSONDecoder().decode(ChatWorkspace.self, from: Data(#"{"version":\#(version),"topics":[],"tasks":[]}"#.utf8)))
}

private func show(_ view: some View, height: CGFloat = 900) -> (window: NSWindow, view: NSView) {
    let host = NSHostingView(rootView: view.environment(Model()))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: height), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    // SwiftUI builds its elements once something asks for them. They only answer to selectors.
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
    return (window, host)
}

private func read(_ name: String, of element: NSObject) -> Any? {
    let selector = NSSelectorFromString(name)
    return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() : nil
}

private func children(of element: NSObject) -> [NSObject] { read("accessibilityChildren", of: element) as? [NSObject] ?? [] }

/// Return sends the answer, once and for good. Shift-Return must not.
private func checkAnswerKeys(_ chat: (ChatPage?) throws -> ServerChat) async throws {
    let question = try prompt(#"{"id":"keyboard","version":1,"kind":"question","state":"pending","topicId":"main","messageId":"330","title":"When?","question":{"mode":"text"}}"#)
    let chat = try chat(page([question], version: 330))
    chat.promptDrafts[question.id] = .init(text: "In spring")
    let (window, view) = show(PromptCard(chat: chat, prompt: question))
    defer { window.close() }
    func field(in view: NSView) -> NSView? { view is NSTextField || view is NSTextView ? view : view.subviews.lazy.compactMap(field).first }
    await until("The answer field did not take the focus") {
        // The window need not be in front. macOS can refuse that while someone uses another app.
        if !(window.firstResponder is NSTextView), let field = field(in: view), field.acceptsFirstResponder { window.makeFirstResponder(field) }
        return (window.firstResponder as? NSTextView)?.string == "In spring"
    }
    func press(_ flags: NSEvent.ModifierFlags) {
        NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                         isARepeat: false, keyCode: 36)!)
    }
    press(.shift)
    await until("Shift-Return did not add a line") { chat.promptDrafts[question.id]?.text?.contains("\n") == true }
    precondition(chat.deciding.isEmpty)
    // The line replaced the text, because it was selected.
    chat.promptDrafts[question.id] = .init(text: "In spring")
    await until("The field did not follow its draft") { (window.firstResponder as? NSTextView)?.string == "In spring" }
    press([])
    await until("Return did not send the answer") { chat.promptDrafts[question.id] == nil && chat.openPrompts.isEmpty }
    print("PASS Return sends an answer and Shift-Return adds a line")
}

/// A group starts without a choice, a choice counts for one action, and closing decides nothing.
/// Tests/ChatStub.py asserts that none of this sent a decision.
private func checkApprovals(_ chat: (ChatPage?) throws -> ServerChat) async throws {
    let group = try ["65", "66"].map {
        try prompt(#"{"id":"00000000-0000-0000-0000-0000000000\#($0)","version":1,"kind":"approval","state":"pending","topicId":"main","groupId":"turn","title":"Send email","account":"Gmail","expiresAt":"2035-01-01T00:00:00Z"}"#)
    }
    let chat = try chat(page(group, version: 900))
    let (window, view) = show(PromptPage(chat: chat, id: group[0].id))
    func find(_ name: String, _ element: NSObject) -> NSObject? {
        let parts = children(of: element)
        if parts.isEmpty { return read("accessibilityLabel", of: element) as? String == name ? element : nil }
        for part in parts { if let found = find(name, part) { return found } }
        return nil
    }
    func enabled(_ name: String) -> Bool? { find(name, view)?.value(forKey: "accessibilityEnabled") as? Bool }
    await until("The group did not load without a choice") { enabled("Nothing chosen") != nil }
    precondition(enabled("Nothing chosen") == false, "Nothing chosen can’t be sent")
    _ = find("Send", view)?.perform(NSSelectorFromString("accessibilityPerformPress"))
    await until("One choice did not count for one action") { enabled("Approve 1") == true }
    window.close()
    window.contentView = nil
    // A decision sent by closing would reach the server before this answer comes back.
    await chat.refresh()
    precondition(chat.readProblem == nil && chat.deciding.isEmpty && group.allSatisfy { chat.canDecide($0) })
    print("PASS an approval needs a choice of its own, and closing decides nothing")
}

/// A tap on a notification opens its approval, as the server has it now, and decides nothing. One of another chat opens nothing.
private func checkNotification(_ chat: (ChatPage?) throws -> ServerChat) async throws {
    let chat = try chat(page([], version: 900)), model = Model(), inbox = ApprovalInbox.shared, id = "00000000-0000-0000-0000-000000000065"
    model.server = chat
    inbox.route = .init(chatID: "other", promptID: id)
    let (window, _) = show(Color.clear.modifier(ApprovalNotifications(chat: chat)).environment(model).environment(\.scenePhase, .active))
    defer { window.close() }
    await until("A notification of another chat stayed") { inbox.route == nil }
    precondition(model.beside == nil && chat.prompts.isEmpty, "A notification of another chat opened something")
    inbox.route = .init(chatID: "main", topicID: "main", promptID: id)
    await until("The approval did not open") { model.beside?.id == BesideItem.prompt(id).id }
    precondition(inbox.route == nil && chat.prompt(id)?.waits() == true && chat.deciding.isEmpty)
    print("PASS a notification opens its approval and decides nothing")
}
