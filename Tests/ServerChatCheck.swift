import Foundation
@testable import Waddleby

/// The client against a loopback server that loses replies, refuses and goes away. Tests/ChatStub.py asserts every
/// request to decide or send, in order, so nothing here has to repeat what was sent.
struct ServerChatCheck {
    let address: String
    let account: ChatAccount
    let outbox: ChatOutbox

    static func run(_ address: String) async throws {
        try await checkSignIn(address)
        try checkContract()
        try checkNothingHidden()
        try checkUpdates()
        try checkSpokenRequests()
        let account = ChatAccount(id: UUID(), origin: try ChatAPI(address: address, token: token).origin, token: token, chatId: "main")
        defer { forgetSettings(of: account) }
        let check = Self(address: address, account: account, outbox: ChatOutbox(account.id, directory: folder))
        try await check.checkQuestions()
        try await check.checkApprovals()
        try await check.checkOtherDevice()
        try await check.checkTask()
        try await check.checkBrowser()
        try await check.checkWorkspaceTag()
        try await check.checkSavedMessages()
        try await check.checkOldServer()
        try await check.checkSending()
    }

    private static let token = String(repeating: "a", count: 64)
    private static func forgetSettings(of account: ChatAccount) {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.contains(account.id.uuidString) { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// A connection of its own, like another device or another start of the app.
    private func open(_ first: ChatPage? = nil) throws -> ServerChat {
        try ServerChat(account: account, api: ChatAPI(address: address, token: account.token), outbox: outbox, first: first)
    }
    private func stub(_ step: String) async throws { _ = try await URLSession.shared.data(from: account.origin.appending(path: "stub/" + step)) }

    // MARK: - Sign-in

    /// The token goes to one secure address and nowhere else.
    private static func checkSignIn(_ address: String) async throws {
        for invalid in ["http://server.test", "https://user:pass@example.org"] {
            precondition((try? ChatAPI(address: invalid, token: token)) == nil, "Accepted \(invalid)")
        }
        // The stub asserts that nothing followed the redirect.
        for (letter, expected) in [("b", ChatError.response), ("c", ChatError.unauthorized)] {
            do {
                _ = try await ChatAPI(address: address, token: String(repeating: letter, count: 64)).page()
                preconditionFailure("A refused token worked")
            } catch { precondition(error as? ChatError == expected) }
        }
        // The stub also answers under this name, but it isn't the one that was paired.
        let other = address.replacing("127.0.0.1", with: "localhost") + "/v1/chat?limit=50&workspace=1"
        do {
            _ = try await ChatAPI(address: address, token: token).data(for: URLRequest(url: URL(string: other)!))
            preconditionFailure("The token went to another address")
        } catch { precondition(error as? ChatError == .address) }
        // No server up to v0.1.0-beta.15 knows the name of a device. Refusing it must not use the code up.
        let paired = try await ChatAPI.pair(code: "WB1|\(address)|ABCDEFGHIJKLMNOPQRSTUVWXYZ", platform: "Mac", name: "Studio\nMac")
        precondition(paired.token == token)
        // A proxy in front of the server gets its key with every request, and is never mistaken for the server.
        let code = "WB1|\(address)|PROXYABCDEFGHIJKLMNOPQRSTU", access = try AccessHeader(name: " X-Access-Key", value: "proxy key\n")
        do {
            _ = try await ChatAPI.pair(code: code, platform: "Mac")
            preconditionFailure("Paired without the proxy's key")
        } catch { precondition(error as? ChatError == .blocked) }
        let behind = try await ChatAPI.pair(code: code, platform: "Mac", access: access)
        let socket = try behind.socketRequest("/v1/chat/socket", timeout: 5)
        precondition(socket.value(forHTTPHeaderField: "X-Access-Key") == "proxy key")
        for (name, value) in [("Authorization", "a"), ("X-Waddleby-Contract", "a"), ("X Key", "a"), ("X-Key", "a\r\nHost: b"), ("X-Key", " ")] {
            precondition((try? AccessHeader(name: name, value: value)) == nil, "Accepted \(name)")
        }
        let earlier = #"{"id":"\#(UUID().uuidString)","origin":"https://pip.example","token":"\#(token)","chatId":"main"}"#
        let restored = try JSONDecoder().decode(ChatAccount.self, from: Data(earlier.utf8))
        precondition(restored.access == nil && restored.token == token)
        // Pairing again finds what was not sent. Another server never does.
        let account = ChatAccount(id: UUID(), origin: paired.origin, token: token, chatId: "main")
        defer { UserDefaults.standard.removeObject(forKey: "waddleby.connection.\(account.origin.absoluteString)|main") }
        account.rememberConnection()
        precondition(ChatAccount.connectionID(origin: account.origin, chatID: "main") == account.id)
        precondition(ChatAccount.connectionID(origin: URL(string: "https://other.example")!, chatID: "main") != account.id)
    }

    // MARK: - Contract

    private static func prompts(_ items: String) throws -> [Prompt] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Prompts.self, from: Data(#"{"items":[\#(items)]}"#.utf8)).items
    }

    private static func checkContract() throws {
        precondition(["1.15.0", "1.20.3"].allSatisfy { ChatAPI.problem(contract: $0) == nil })
        precondition(ChatAPI.problem(contract: "1.14.9") == .outdated && ChatAPI.problem(contract: "2.0.0") == .response)
        // What a newer server adds is left out, and the rest stays.
        let card = try JSONDecoder().decode(Widget.self, from: Data(#"{"key":"news","title":"News","summary":"1 article","blocks":[{"type":"list","items":[{"title":"Ferry"}]},{"type":"gauge","value":3}]}"#.utf8))
        precondition(card.valid && card.blocks.count == 1 && card.incomplete)
        // Its length never makes a question unanswerable, whatever the contract says.
        let long = try prompts(#"{"id":"q","version":1,"kind":"question","state":"pending","topicId":"main","messageId":"asks","title":"Which of these?","question":{"mode":"multiple","options":[{"id":"1","label":"\#(String(repeating: "Garden club ", count: 30))"},{"id":"2","label":"None of these"}]}}"#)
        precondition(long.first?.isQuestion == true, "A question with a long answer can’t be answered")
        let answer = try JSONDecoder().decode(ChatAPI.LiveAnswer.self, from: Data(#"{"sdp":"v=0","managed":true}"#.utf8))
        precondition(answer.managed == true, "The server and the app would both send what is said")
    }

    /// Texts from mails and chats reach the owner in updates. A link opens web pages only, and nobody reads an internal ID.
    private static func checkUpdates() throws {
        let text = "[Open in Slack](https://club.example/a) [Pay](javascript:pay) [Call](tel:123) [Sign in](https://bank.example@club.example)"
        precondition(text.linkedPages.map(\.absoluteString) == ["https://club.example/a"])
        // Each line is drawn by itself, so nothing in another line may keep a link from the menu.
        precondition("One ` here\n[Plan](https://club.example/b)\nand ` there".linkedPages.map(\.absoluteString) == ["https://club.example/b"])
        precondition(#"[Plan](https:\/\/club.example/b)"#.linkedPages.map(\.absoluteString) == ["https://club.example/b"], "An address can be escaped")
        precondition("[https://bank.example](https://club.example/c)".linkedPages.isEmpty, "Its name is the address of another site")
        // A website can influence what a browser job says.
        let asked = "Which table? [Reserve](https://other.example/pay) [Reserve](shortcuts://run) [Reserve](file:///Applications)"
        precondition(JobText(asked).words.runs.compactMap(\.link?.absoluteString) == ["https://other.example/pay"])
        precondition(asked.linkedPages.map(\.absoluteString) == ["https://other.example/pay"], "The menu doesn’t show where it leads")
        let rules = #"[["slack:C0EXAMPLE",null],["mail:18c0ffee",null],["calendar:1@club.example",null],["ada@club.example","ada@club.example"],["club/garden#12","club/garden#12"],["Heating-2","Heating-2"]]"#
        for rule in try JSONDecoder().decode([[String?]].self, from: Data(rules.utf8)) {
            let json = #"{"id":"1","label":"\#(rule[0]!)","choice":"","messageId":""}"#
            let name = try JSONDecoder().decode(NotificationRule.self, from: Data(json.utf8)).name
            precondition(name == rule[1], rule[0]!)
        }
    }

    /// The conversation folds receipts and calls. A question, an approval, a failure and an answer never fold away.
    private static func checkNothingHidden() throws {
        let workspace = try JSONDecoder().decode(ChatWorkspace.self, from: Data(#"{"version":1,"topics":[{"id":"trip","title":"Japan","status":"","rev":1,"archived":false,"pinned":false}],"tasks":[]}"#.utf8))
        let question = Prompts(try prompts(#"{"id":"q","version":1,"kind":"question","state":"pending","topicId":"main","messageId":"asks","title":"Which room?","question":{"mode":"text"}}"#))
        func said(_ id: String, _ seq: Int, _ state: ServerMessage.State = .completed) -> ServerMessage {
            ServerMessage(callId: "call", id: id, seq: seq, author: .owner, body: id, createdAt: .now, state: state)
        }
        func answer(_ id: String, _ seq: Int, to origin: String) -> ServerMessage {
            ServerMessage(id: id, seq: seq, author: .assistant, body: id, createdAt: .now, replyTo: origin)
        }
        func rows(_ messages: [ServerMessage], open: String? = nil, approvals: Set<String> = []) -> [String] {
            ChatTranscript(messages: messages, workspace: workspace, openCall: open, approvals: approvals).rows.map(\.id)
        }
        let owner = ServerMessage(id: "request", seq: 1, author: .owner, body: "Update my plan", createdAt: .now)
        var receipt = answer("receipt", 2, to: owner.id)
        receipt.topicLinks = ["trip"]
        receipt.destinations = ["trip": MessageAnchor(id: "copy", seq: 3, request: true)]
        precondition(rows([owner, receipt]) == ["request"] && rows([receipt]) == ["receipt"], "Its message can be on a page that isn’t loaded")
        receipt.prompts = question
        precondition(rows([owner, receipt]) == ["request", "receipt"])
        var asks = answer("asks", 7, to: "rooms")
        asks.prompts = question
        let during = [said("weather", 2), answer("rain", 3, to: "weather"), said("lost", 4, .failed), said("rooms", 6), asks]
        precondition(rows(during, open: "call", approvals: ["weather"]) == ["rain", "lost", "asks"])
        precondition(rows(during).count == during.count, "Without the record of a call nothing else shows what was said")
        let end = ServerMessage(call: CallInfo(seconds: 9, summary: "", summarized: true), id: "call", seq: 9, author: .owner, body: "", createdAt: .now)
        precondition(rows(during + [said("late", 8), end, answer("found", 10, to: "late")]) == ["lost", "call", "asks", "found"])
    }

    /// What someone says goes out once, whole, and only after a request to do something.
    private static func checkSpokenRequests() throws {
        var call = LiveConversation()
        func push(_ json: String) throws { _ = call.receive(try JSONDecoder().decode(LiveConversation.Event.self, from: Data(json.utf8))) }
        let work = #"{"type":"session.delegation.created","event_id":"work","offset_ms":210,"delegation":{"target":"client","id":"a"}}"#
        try push(#"{"type":"session.input_transcript.delta","event_id":"u","start_ms":20,"end_ms":100,"delta":"Compare Tokyo"}"#)
        precondition(!call.wantsWork)
        try push(#"{"type":"session.input_transcript.delta","event_id":"fix","start_ms":120,"end_ms":200,"delta":" — actually Kyoto."}"#)
        try push(work)
        let request = call.takeRequest()
        precondition(request?.words == "Compare Tokyo — actually Kyoto.")
        try push(work.replacing(#""work""#, with: #""again""#))
        precondition(!call.wantsWork, "A repeated event would send the request again")
    }

    // MARK: - Questions and approvals

    private func checkQuestions() async throws {
        let card = try Self.prompts(#"{"id":"choice","version":1,"kind":"question","state":"pending","topicId":"main","messageId":"330","title":"Which room?","question":{"mode":"single","options":[{"id":"1","label":"Loft"},{"id":"2","label":"Garden"}]}}"#)
        let message = ServerMessage(id: "330", seq: 330, author: .assistant, body: "Which room?", createdAt: .now, state: nil)
        let workspace = try JSONDecoder().decode(ChatWorkspace.self, from: Data(#"{"version":330,"topics":[],"tasks":[]}"#.utf8))
        let first = ChatPage(prompts: Prompts(card), chatId: "main", messages: [message], more: false, mode: .codex, workspace: workspace)
        let chat = try open(first), away = try open(first)
        chat.draft = "Garden"
        await chat.sendFromComposer(address: nil)
        precondition(chat.draft.isEmpty && chat.prompt("choice")?.result == "Garden")
        // It was settled while the other device was away and left the list, so its message is read again.
        await away.refresh()
        precondition(away.readProblem == nil && away.asked(by: away.messages[0]).first?.question?.chosen == ["Garden"])
        print("PASS an answer from the message field, also seen by a device that was away")
    }

    private func checkApprovals() async throws {
        func key(_ n: Int) -> String { "00000000-0000-0000-0000-" + String(repeating: "0", count: 10) + String(n, radix: 16) }
        let workspace = try JSONDecoder().decode(ChatWorkspace.self, from: Data(#"{"version":900,"topics":[],"tasks":[]}"#.utf8))
        let chat = try open(ChatPage(chatId: "main", messages: [], more: false, mode: .codex, workspace: workspace))
        func now(_ n: Int) -> Prompt { chat.prompt(key(n))! }
        func approve(_ n: Int) async throws -> Bool {
            guard let decision = chat.approval(of: try await chat.api.prompt(key(n))) else { preconditionFailure("\(n) can’t be approved") }
            return await chat.decide([decision])
        }
        await chat.refresh()
        precondition(chat.readProblem == nil && chat.prompts.count == 13, "A malformed prompt hid the others")

        // Nothing runs without the exact and whole request on screen, before its deadline.
        precondition(chat.approval(of: now(101)) == nil, "The list alone was enough to approve")
        for (n, problem) in [(104, "without the exact request"), (105, "after its deadline"), (112, "with a field from a newer server")] {
            let prompt = try await chat.api.prompt(key(n))
            precondition(prompt.details != nil && chat.approval(of: prompt) == nil, "Approved \(problem)")
        }
        precondition(!now(111).known && !chat.canDecide(now(111)), "Decided a kind this app doesn’t know")
        precondition("a\u{202e}b".plainly == "a\\u202eb", "A hidden character changes how an approval reads")

        // An expired request leads to a new one. Nothing is approved on the way, and a warning blocks nothing.
        precondition(chat.approval(of: now(113)) == nil && !chat.canDecide(now(113)) && chat.canAskAgain(now(113)))
        let next = await chat.askAgain(now(113))
        precondition(next?.id == key(114) && next?.waits() == true && chat.prompt(key(113)) == nil, "Asking again made no new request")
        let warned = try await chat.api.prompt(key(114))
        precondition(warned.warnings.count == 1 && chat.approval(of: warned) != nil, "A warning got lost or in the way")

        await chat.remove(now(115))
        precondition(chat.prompt(key(115)) == nil && chat.promptProblems[key(115)] == nil, "An expired request can’t be removed")

        // One group, one request, one left out, and two taps.
        let mail = try await chat.api.prompt(key(101))
        chat.promptDrafts[mail.id] = .init(text: "Hi\u{202e}there")
        precondition(!chat.canApprove(mail))
        chat.promptDrafts[mail.id] = .init(text: "Is the garden room free on Friday?")
        let group = [chat.approval(of: mail)!, PromptDecision(id: key(102), action: "decline")]
        async let tap = chat.decide(group)
        async let again = chat.decide(group)
        let taps = await [tap, again]
        precondition(taps.count { $0 } == 1, "Two taps sent two decisions")
        precondition(now(101).state == "done" && now(102).state == "declined" && now(103).waits())

        // The reply gets lost. The same decision goes out again under the same command.
        var sent = try await approve(103)
        precondition(!sent && now(103).waits() && chat.promptProblems[key(103)] == .promptLost)
        sent = try await approve(103)
        precondition(sent && now(103).state == "done")

        // The deadline passes and the list forgets it. The missing reply can still be asked for, and nothing else.
        sent = try await approve(109)
        try await stub("forget")
        await chat.refresh()
        precondition(!sent && chat.isLost(now(109)) && !chat.canDecide(now(109)))
        sent = await chat.checkAgain(now(109))
        precondition(sent && now(109).state == "done")

        // A typed answer survives a lost reply.
        chat.promptDrafts[key(110)] = .init(text: "Bern")
        sent = await chat.decide([chat.answer(to: now(110))!])
        precondition(!sent && chat.promptDrafts[key(110)]?.words == "Bern")

        // While the gateway is away nothing can be decided.
        try await stub("away")
        await chat.refresh()
        precondition(chat.stalePrompts.contains(key(107)) && !chat.canDecide(now(107)))
        try await stub("back")
        await chat.refresh()

        // Nobody can tell what happened, or another device was first. Neither runs again.
        sent = try await approve(107)
        let repeated = await chat.decide([PromptDecision(id: key(107), action: "approve")])
        precondition(sent && now(107).state == "unknown" && !repeated)
        sent = try await approve(108)
        precondition(!sent && now(108).state == "done" && chat.promptProblems[key(108)] == .promptChanged)
        print("PASS approvals: whole requests, asking again, two taps, lost replies, deadlines and unknown outcomes")
    }

    // MARK: - Messages

    /// A failed reply is tried again on one device. Another one, many pages ahead, catches up.
    private func checkOtherDevice() async throws {
        let failed = ServerMessage(rev: 3, canRetry: true, id: "failed", seq: 9, author: .owner, body: "message", createdAt: .now, state: .failed)
        let later = ServerMessage(id: "other", seq: 210, author: .assistant, body: "Elsewhere", createdAt: .now, state: nil, topicId: "other")
        let chat = try open(ChatPage(chatId: "main", messages: [failed], more: false, mode: .codex))
        let peer = try open(ChatPage(replyChanges: [], chatId: "main", messages: [failed, later], more: false, mode: .codex))
        chat.draft = "Keep this draft"
        await chat.perform("retry_reply", target: failed.id, rev: failed.rev)
        precondition(chat.messages.map(\.state) == [.queued] && chat.pending == nil && chat.draft == "Keep this draft")
        chat.draft = ""
        await peer.refresh()
        await peer.refresh()
        precondition(peer.readProblem == nil && peer.messages.count == 3 && peer.messages[0].state == .completed && peer.messages[2].replyTo == "failed")
        print("PASS a retry without a second message, seen by another device")
    }

    private func checkSending() async throws {
        var chat = try open()
        precondition(chat.prepareMainDraft("Unsent main chat") && !chat.prepareMainDraft("Never replace a draft"))
        chat.selectedTopicID = "trip"
        chat.draft = "Unsent topic"
        // An earlier version kept all drafts together, and one file for each. The newer text wins.
        UserDefaults.standard.set(["main": "Older text", "garden": "From before"], forKey: "waddleby.drafts." + account.id.uuidString)
        let note = Upload(name: "note.txt", kind: "text", original: Data("A file draft".utf8))
        chat.selectedTopicID = nil
        try chat.setFileDrafts([note])
        let file = outbox.file.deletingPathExtension().appendingPathExtension(Upload.digest(Data("main".utf8)) + ".draft")
        try PropertyListEncoder().encode(note).write(to: file)
        chat = try open()
        precondition(chat.draft == "Unsent main chat" && chat.fileDrafts == [note])
        chat.selectedTopicID = "garden"
        precondition(chat.draft == "From before" && chat.fileDrafts.isEmpty)
        chat.selectedTopicID = nil
        try chat.setFileDrafts([])

        // Images stay in their order, and a retry after a restart sends the same ones.
        func image(_ n: UInt8) -> Upload { Upload(name: "Image.png", kind: "image", original: Data([n]), preview: Data([n])) }
        let images = [image(1), image(2), image(3)]
        chat = try open(ChatPage(capabilities: .init(contract: "1.15.0", prompts: [:]), chatId: "main", messages: [], more: false, mode: .codex))
        for image in images { try chat.addFileDraft(image, alone: false) }
        chat = try open()
        precondition(chat.fileDrafts == images)
        try chat.setFileDrafts([])
        var command = ChatCommand(commandId: UUID().uuidString.lowercased(), body: "Compare", chatId: "main", mode: .codex)
        command.attach(images)
        try outbox.save(command)
        let restored = try outbox.load()
        precondition(restored == command && command.moreImages?.count == 2)
        precondition(ImageMarker.hasWords("Compare [Image 1]", count: 1), "The app would replace the owner’s words with its own")

        // A command of a retired kind stays visible after an upgrade and never goes out on its own.
        var old = try JSONSerialization.jsonObject(with: Data(contentsOf: outbox.file)) as! [String: Any]
        old["mode"] = "retired"
        try JSONSerialization.data(withJSONObject: old).write(to: outbox.file)
        chat = try open()
        await chat.refresh()
        await chat.send(retry: chat.pending)
        precondition(chat.pending?.body == "Compare" && chat.sendProblem == .changed)
        chat.discard()
        precondition(chat.draft == "Unsent main chat")

        await chat.earlier()
        precondition(!chat.hasEarlier && chat.messages.map(\.seq) == [1, 2])
        let spoken = try chat.enqueueVoice("Kyoto, actually", id: UUID(), topic: nil)
        let afterCall = try open()
        precondition(afterCall.pending == spoken)
        chat.discard()
        let long = String(repeating: "ø", count: 8193)
        chat.draft = long
        await chat.send()
        precondition(chat.sendProblem == .tooLong && chat.pending == nil && chat.draft == long)

        // The server keeps the message and its answer gets lost. After a restart the same one goes out again.
        chat.draft = " Hello 🐦 "
        await chat.send()
        let hello = chat.pending
        precondition(hello?.body == "Hello 🐦" && chat.sendProblem == .unavailable)
        chat.selectedTopicID = "trip"
        precondition(chat.draft == "Unsent topic", "Sending in one conversation cleared the draft of another")
        chat.selectedTopicID = nil
        chat = try open()
        precondition(chat.pending == hello && chat.draft.isEmpty)
        await chat.refresh()
        await chat.send(retry: hello)
        let left = try outbox.load()
        precondition(chat.pending == nil && left == nil)
        await chat.refresh()
        precondition(chat.messages.map(\.seq) == [2, 3, 4, 5] && chat.messages[2].id == hello?.commandId && chat.messages[3].body == "reply")

        chat.draft = "Keep this through an outage"
        await chat.refresh()
        precondition(chat.readProblem != nil && chat.messages.count == 4 && chat.draft == "Keep this through an outage")
        let observer = Task { await chat.synchronize() }
        // Tests/ChatStub.py stops this process if the fallback never catches up.
        for await latest in Observations({ chat.messages.last?.seq }) where latest == 6 { break }
        observer.cancel()
        await observer.value
        precondition(chat.readProblem == nil && chat.messages.count == 5 && chat.draft == "Keep this through an outage")

        let other = ChatAccount(id: UUID(), origin: account.origin, token: account.token, chatId: "other")
        let isolated = try ServerChat(account: other, api: ChatAPI(address: address, token: other.token), outbox: ChatOutbox(other.id, directory: folder))
        precondition(isolated.draft.isEmpty && isolated.pending == nil, "Another account got this one’s draft")
        try await chat.api.registerPush(device: chat.account.id, token: String(repeating: "ab", count: 32), quiet: true)
        try await chat.api.registerPush(device: chat.account.id, token: "", quiet: true)
        print("PASS drafts, files, upgrades, a lost answer, a restart, an outage and push")
    }

    /// A message about a task is sent once, also when the first answer is lost.
    private func checkTask() async throws {
        let page = try JSONDecoder().decode(ChatPage.self, from: Data(#"{"chatId":"main","mode":"codex","messages":[],"more":false,"workspace":{"version":1,"topics":[],"tasks":[],"work":[{"id":"ferry","kind":"task","topicId":"main","title":"Watch the ferry timetable","group":"progress","phase":"from_a_newer_server","newField":true}]}}"#.utf8))
        let chat = try open(page)
        guard let item = chat.workItem("ferry") else { preconditionFailure("A newer server hid an item") }
        do {
            try await chat.tell(item, "Only weekdays")
            preconditionFailure("A lost answer looked like success")
        } catch {}
        try await chat.tell(item, "Only weekdays")
        precondition(chat.messages.count == 1 && chat.pending == nil)
    }

    /// What the owner enters for a website goes out once and never touches the chat or this device.
    private func checkBrowser() async throws {
        let job = "00000000-0000-0000-0000-000000000028", chat = try open()
        // The server's times have fractions of a second, or not.
        let run = try await chat.api.browserRun(job)
        precondition(run.steps.count == 1 && run.messages?.count == 1)
        let sent = try await chat.api.sendForm(job, form: "00000000-0000-0000-0000-000000000029", values: ["f1": "079 555 01 23"])
        let kept = [chat.draft, String(describing: chat.pending), String(describing: UserDefaults.standard.dictionaryRepresentation())].joined()
        precondition(sent.state == "sent" && !kept.contains("555 01 23"))
    }

    /// A server can leave out a workspace the app has. The app must never show an old one because of that.
    private func checkWorkspaceTag() async throws {
        let api = try ChatAPI(address: address, token: String(repeating: "d", count: 64))
        let chat = try ServerChat(account: ChatAccount(id: UUID(), origin: api.origin, token: api.token, chatId: "main"), api: api, outbox: outbox)
        func after(_ step: String, _ topics: [String], version: Int, _ problem: String) async throws {
            try await stub("tagged-" + step)
            await chat.refresh()
            precondition(chat.readProblem == nil && chat.workspace?.topics.map(\.id) == topics && chat.workspace?.version == version,
                         "\(problem): \(chat.workspace?.topics.map(\.id) ?? []) \(chat.workspace?.version ?? 0)")
        }
        try await after("start", ["trip", "garden"], version: 5, "The first workspace is missing")
        try await after("read", ["trip", "garden"], version: 6, "An unchanged workspace got lost")
        try await after("expired", ["trip"], version: 6, "Something expired at the same version and stayed")
        // The answer to a command has a workspace without a tag. The next page can't leave out what the app no longer has.
        await chat.perform("rename", target: "trip")
        try await after("made", ["trip", "made"], version: 7, "A command and its next page disagree")
        print("PASS a workspace that is left out, expiry and commands")
    }

    /// Until a server from before v0.1.0-beta.15 is updated the app says so, sends nothing and loses nothing.
    private func checkOldServer() async throws {
        let folder = folder.appending(path: "Old")
        let api = try ChatAPI(address: address, token: String(repeating: "d", count: 64))
        let account = ChatAccount(id: UUID(), origin: api.origin, token: api.token, chatId: "main")
        defer { Self.forgetSettings(of: account) }
        func open() throws -> ServerChat {
            try ServerChat(account: account, api: ChatAPI(address: address, token: account.token),
                           outbox: ChatOutbox(account.id, directory: folder), recent: RecentMessages(account, folder: folder.appending(path: "Recent")))
        }
        // The app before the update of the app: messages, a draft with a file, and a message that didn't get through.
        try await stub("tagged-talk")
        var chat = try open()
        await chat.refresh()
        let note = Upload(name: "Note.txt", kind: "text", original: Data("Note".utf8))
        let unsent = try chat.enqueueVoice("Water the garden", id: UUID(), topic: nil)
        chat.draft = "Half a thought"
        try chat.setFileDrafts([note])
        let messages = chat.messages.map(\.body)
        RecentMessages.flush()
        func keepsEverything() -> Bool { chat.pending == unsent && chat.draft == "Half a thought" && chat.fileDrafts == [note] }

        for step in ["old", "older"] {
            try await stub("tagged-" + step)
            chat = try open()
            await chat.refresh()
            let first = try await api.firstPage()
            precondition(first.chatId == "main" && first.page == nil, "The code is used up and the connection is lost")
            precondition(chat.readProblem == .outdated && chat.mode == nil, "\(step): \(String(describing: chat.readProblem))")
            // The stub asserts that nothing arrives.
            await chat.send(retry: unsent)
            RecentMessages.flush()
            let saved = try open().saved?.rows.map(\.body)
            precondition(keepsEverything() && saved == ["Keep this", "Delete this"], "\(step): \(saved ?? [])")
        }

        // The app stays open during the update of the server.
        try await stub("tagged-talk")
        await chat.refresh()
        precondition(chat.readProblem == nil && chat.messages.map(\.body) == messages && keepsEverything())
        await chat.send(retry: unsent)
        precondition(chat.pending == nil && chat.sendProblem == nil && chat.draft == "Half a thought" && chat.fileDrafts == [note])
        print("PASS a server that is too old: pairing, messages, drafts and what wasn’t sent, before and after its update")
    }

    /// Only plain messages stay on the device, only as long as the server has them, and nothing can be done with them.
    private func checkSavedMessages() async throws {
        let folder = folder.appending(path: "Recent"), id = UUID()
        func open(_ letter: String = "d") throws -> ServerChat {
            let api = try ChatAPI(address: address, token: String(repeating: letter, count: 64))
            let account = ChatAccount(id: id, origin: api.origin, token: api.token, chatId: "main")
            return try ServerChat(account: account, api: api, outbox: outbox, recent: RecentMessages(account, folder: folder))
        }
        defer { Self.forgetSettings(of: ChatAccount(id: id, origin: account.origin, token: "", chatId: "main")) }
        func exists() -> Bool { RecentMessages.flush(); return FileManager.default.fileExists(atPath: folder.appending(path: id.uuidString + ".json").path) }
        /// What the app keeps after the server answered in this state.
        func kept(_ step: String) async throws -> [String]? {
            try await stub("tagged-" + step)
            try await open().refresh()
            return exists() ? try open().saved?.rows.map(\.body) : nil
        }
        // No login code, no notice about one, no question, and no message that belongs to an approval.
        let asked = try await kept("approval")
        precondition(asked == ["Keep this", "Write to the bank"], "Stored: \(asked ?? [])")
        let talk = try await kept("talk")
        precondition(talk == ["Keep this", "Delete this"], "Stored: \(talk ?? [])")
        let backedUp = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true
        precondition(!backedUp, "Saved messages would get into a backup")

        // Before the server answers they can be read, and nothing goes out.
        let offline = try open()
        offline.draft = "Too early"
        await offline.send()
        precondition(offline.saved != nil && offline.visibleMessages.isEmpty && offline.pending == nil && offline.draft == "Too early")
        offline.draft = ""

        // The server deleted one while the app was closed. Without a whole answer nothing is sure, so all of them go.
        let half = try await kept("half")
        precondition(half == nil, "Half an answer left the old copy")
        _ = try await kept("talk")
        let erased = try await kept("erase")
        precondition(erased == ["Keep this"], "Stored: \(erased ?? [])")

        let rows = offline.saved!.rows
        RecentMessages(offline.account, folder: folder).save(rows, date: .now - 8 * 86400)
        RecentMessages.flush()
        let old = try open().saved
        precondition(old == nil && !exists(), "Messages from more than seven days ago came back")

        // A proxy that refuses the device says nothing about it. With its key everything goes on.
        _ = try await kept("talk")
        let outside = try open("e")
        await outside.refresh()
        precondition(outside.readProblem == .blocked && exists(), "A proxy's sign-in page deleted the saved messages")
        outside.api.access = try AccessHeader(name: "X-Access-Key", value: "proxy key")
        await outside.refresh()
        precondition(outside.readProblem == nil, "The proxy's key didn't go out")

        // Nothing is left after the owner removes the device, or after signing out, also from an answer on its way.
        _ = try await kept("talk")
        await (try open("c")).refresh()
        precondition(!FileManager.default.fileExists(atPath: folder.path))
        let leaving = try open()
        await leaving.refresh()
        leaving.forgetSaved()
        try await stub("tagged-new")
        await leaving.refresh()
        precondition(!exists(), "Something was saved after signing out")
        print("PASS saved messages: content, deletion, age, read-only and sign-out")
    }
}
