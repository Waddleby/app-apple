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

    try await check("budget", BudgetDetail(chat: chat, topicID: "trip"), model, ["4 people", "Edit Limit"], normal: ["Forecast", "EUR 5,480", "Per person", "EUR 1,370"])
    try await check("question", ScrollView { PromptCard(chat: chat, prompt: prompt).padding() }.defaultScrollAnchor(.bottom), model, ["Ueno", "Send", "answer", "Decline"], normal: ["Where to stay?", "Yanaka", "Send answer"])
    // At the largest size the field for messages has room only for “Message…”.
    try await check("conversation", Chat(server: chat), model, ["Not before", "Message"], normal: ["Is it raining?", "Not before six.", "Message Pip"])
}

private func check(_ name: String, _ view: some View, _ model: Model, _ always: [String], normal: [String]) async throws {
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
    window.makeKeyAndVisible()
    // Waits until the texts are there, never for a fixed time. The limit only ends a failure.
    while true {
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let seen = try read(picture), missing = lines.filter { line in !seen.contains { $0.contains(line) } }
        if missing.isEmpty || ContinuousClock.now > limit {
            try picture.pngData()!.write(to: .documentsDirectory.appending(path: "\(name)-\(size).png"))
            precondition(missing.isEmpty, "\(name) at the \(size) text size: not on one line: \(missing). Read: \(seen)")
            break
        }
        try await Task.sleep(for: .milliseconds(100))
    }
    window.isHidden = true
    print("PASS \(name) at the \(size) text size")
}

/// The lines of text in a picture, as a person would read them.
private func read(_ picture: UIImage) throws -> [String] {
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: picture.cgImage!).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
}
