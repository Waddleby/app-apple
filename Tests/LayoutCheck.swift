// Runs inside the iPhone app in a simulator: ci.py links this file with the app's own objects. Everything shown is made up.
import SwiftUI
import UIKit
import Vision
@testable import Waddleby

/// The entry point. The app opens as usual, and the screens are drawn over it.
@_cdecl("waddleby_layouts") func start() -> Int32 {
    MainActor.assumeIsolated {
        Task {
            // The field for messages takes the size of the whole app, so ci.py sets it for the simulator, and not this file for a view.
            do { try await checkLayouts() } catch { fatalError("\(error)") }
            exit(0)
        }
        WaddlebyApp.main()
    }
    return 1
}

/// Each text has to be readable on one line. One that wraps, is cut off or lies under something isn't. At the largest size a long one may wrap,
/// so there the lists have only what has to stay whole.
private func checkLayouts() async throws {
    let page = #"""
    {"version":1,"tasks":[],"topics":[{"id":"trip","title":"Japan in April","status":"","pinned":false,"archived":false,"rev":1,"budget":{"rev":1,"people":4,
     "items":[{"id":"1","title":"Maple Court","amount":"148","currency":"EUR","quantity":10,"scope":"shared","stage":"selected","total":"1480"}],
     "totals":[{"currency":"EUR","forecast":"5480","perPerson":"1370","estimated":"4000","selected":"1480","committed":"0","actual":"0","ceiling":"6000","remaining":"520"}]}}]}
    """#
    let question = #"{"id":"area","version":1,"kind":"question","state":"pending","topicId":"main","messageId":"1","title":"Where to stay?","question":{"mode":"single","options":[{"id":"1","label":"Yanaka"},{"id":"2","label":"Ueno"}]}}"#
    let prompt = try JSONDecoder().decode(Prompt.self, from: Data(question.utf8))
    let messages = [ServerMessage(id: "1", seq: 1, author: .owner, body: "Is it raining?", createdAt: .now, state: .completed),
                    ServerMessage(id: "2", seq: 2, author: .assistant, body: "Not before six.", createdAt: .now, state: nil)]
    let api = try ChatAPI(address: "http://127.0.0.1:9", token: String(repeating: "a", count: 64))
    let account = ChatAccount(id: UUID(), origin: api.origin, token: api.token, chatId: "main")
    let chat = try ServerChat(account: account, api: api, outbox: ChatOutbox(account.id, directory: .temporaryDirectory),
                              first: ChatPage(prompts: Prompts([prompt]), chatId: "main", messages: messages, more: false, mode: .codex,
                                              workspace: try JSONDecoder().decode(ChatWorkspace.self, from: Data(page.utf8))))
    let model = Model()
    model.server = chat
    let club = try weekly(account, api), told = Model()
    told.server = club

    // The whole app on an open iPhone Duo, held wide. The other phone has the rest.
    if ProcessInfo.processInfo.environment["WIDE"] != nil {
        try await check("wide", MobileColumns(server: club), told, ["None of these", "Decline", "Send answer"], never: hidden, size: CGSize(width: 951, height: 669))
        return
    }
    try await check("budget", BudgetDetail(chat: chat, topicID: "trip"), model, ["4 people", "Edit Limit"], normal: ["Forecast", "EUR 5,480", "Per person", "EUR 1,370"])
    try await check("question", ScrollView { PromptCard(chat: chat, prompt: prompt).padding() }.defaultScrollAnchor(.bottom), model, ["Ueno", "Send", "answer", "Decline"], normal: ["Where to stay?", "Yanaka", "Send answer"])
    // At the largest size the field for messages has room only for “Message…”.
    let brief = ScrollView { BriefMessage(chat: club, messageID: "1", brief: club.messages[0].brief!).padding() }
    try await check("brief", brief, told, ["Back at"], normal: ["Open in Slack"], never: hidden, links: true)
    let market = ServerMessage(id: "3", seq: 3, author: .assistant, body: "The tulip market is open.\n[Open the page](https://club.example/market)", createdAt: .now, state: nil)
    let monitor = ScheduleLink(id: "tulips", topicId: "main", kind: "monitor", cadence: "", detail: "Tulip market", outcome: "delivered", when: nil, delivery: true)
    try await check("monitor", ScrollView { ResearchReply(chat: club, row: market, report: monitor).padding() }, told, ["Open the"], normal: ["Monitor update", "Open the page"], links: true)
    try await check("feedback", UpdateDetails(chat: club, message: club.messages[0]), told, ["Slack", "Feedback"], normal: ["About These Updates", "Why this update?"], never: ["EXAMPLE"])
    try await check("updates", Chat(server: club), told, ["Decline", "answer"], normal: ["None of these"], never: hidden)
    try await check("conversation", Chat(server: chat), model, ["Not before", "Message"], normal: ["Is it raining?", "Not before six.", "Message Pip"])
}

/// What the owner never reads in a conversation.
private let hidden = ["EXAMPLE", "Feedback", "Why this", "Update Waddleby"]

/// A brief with two updates from a chat, and the weekly question with its long answers.
private func weekly(_ account: ChatAccount, _ api: ChatAPI) throws -> ServerChat {
    let lines = ["Garden club · Ada asks for help with the pump.", "Garden club · Ben asks who has the key."].map { $0 + " [Open in Slack](https://club.example/a)" }
    let brief = MessageBrief(title: "Back at work", day: "2026-12-30", sections: [.init(title: "Since your last brief", items: lines.map { .init(text: $0, kind: "note") })])
    let rules = ["a", "b"].map { #"{"id":"\#($0)","source":"slack","label":"slack:C0EXAMPLE","choice":"","messageId":"","ratingRev":0,"why":"It names you."}"# }.joined(separator: ",")
    let page = #"{"version":1,"tasks":[],"topics":[],"connections":[{"id":"slack","name":"Slack","status":"ok","gaps":0}],"notifications":[\#(rules)]}"#
    let options = ["1 · Garden club · The plan for the spring market now has a second page with the stalls and who looks after them.",
                   "2 · Garden club · The water is off on Friday morning because the pipe next to the greenhouse gets replaced.", "None of these"]
        .enumerated().map { #"{"id":"\#($0 + 1)","label":"\#($1)"}"# }.joined(separator: ",")
    let question = #"{"id":"quiet","version":1,"kind":"question","state":"pending","topicId":"main","messageId":"2","title":"Which of these should I have told you about?","question":{"mode":"multiple","options":[\#(options)]}}"#
    var first = ServerMessage(id: "1", seq: 1, author: .assistant, body: lines.joined(separator: "\n"), createdAt: .now, state: nil)
    first.brief = brief
    first.briefLinks = [.init(id: "a", kind: "event"), .init(id: "b", kind: "event")]
    let second = ServerMessage(id: "2", seq: 2, author: .assistant, body: "I stayed quiet about a few updates this week.", createdAt: .now, state: nil)
    return try ServerChat(account: account, api: api, outbox: ChatOutbox(account.id, directory: .temporaryDirectory),
                          first: ChatPage(prompts: Prompts([JSONDecoder().decode(Prompt.self, from: Data(question.utf8))]), chatId: "main", messages: [first, second], more: false,
                                          mode: .codex, workspace: JSONDecoder().decode(ChatWorkspace.self, from: Data(page.utf8))))
}

private func check(_ name: String, _ view: some View, _ model: Model, _ always: [String], normal: [String] = [], never: [String] = [], links: Bool = false,
                   size wide: CGSize? = nil) async throws {
    let limit = ContinuousClock.now + .seconds(40)
    var scene: UIWindowScene?
    while scene == nil {
        precondition(ContinuousClock.now < limit, "The app opened no window")
        scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        try await Task.sleep(for: .milliseconds(10))
    }
    let largest = UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory, size = largest ? "largest" : "normal"
    let lines = largest ? always : always + normal, window = UIWindow(windowScene: scene!)
    window.rootViewController = UIHostingController(rootView: view.environment(model))
    if let wide {
        window.frame.size = wide
        window.traitOverrides.horizontalSizeClass = .regular
        window.traitOverrides.verticalSizeClass = .regular
    }
    window.makeKeyAndVisible()
    // Waits until the texts are there, never for a fixed time. The limit only ends a failure.
    while true {
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let seen = try read(picture), missing = lines.filter { line in !seen.contains { $0.contains(line) } }
            + never.filter { line in seen.contains { $0.contains(line) } }.map { "no " + $0 } + (links && !hasLink(picture) ? ["a link"] : [])
        if missing.isEmpty || ContinuousClock.now > limit {
            // ci.py names a folder of the Mac, and reports a picture that isn't there.
            try picture.pngData()!.write(to: URL(filePath: ProcessInfo.processInfo.environment["PICTURES"]!).appending(path: "\(name)-\(size).png"))
            precondition(missing.isEmpty, "\(name) at the \(size) text size: not on one line: \(missing). Read: \(seen)")
            break
        }
        try await Task.sleep(for: .milliseconds(100))
    }
    window.isHidden = true
    print("PASS \(name) at the \(size) text size")
}

/// Whether something in the colour of a link is on it. In these views only a link has it.
private func hasLink(_ picture: UIImage) -> Bool {
    let image = picture.cgImage!, width = image.width, height = image.height
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let bytes = UnsafeRawBufferPointer(start: context.data!, count: width * height * 4)
    let blue = stride(from: 0, to: bytes.count, by: 4).count { bytes[$0] < 90 && bytes[$0 + 2] > 200 }
    return blue > 200
}

/// The lines of text in a picture, as a person would read them.
private func read(_ picture: UIImage) throws -> [String] {
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: picture.cgImage!).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
}
