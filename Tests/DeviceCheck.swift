import AppKit
import PDFKit
@testable import Waddleby

/// What stays on this device and what leaves it as a file, without a server.
enum DeviceCheck {
    static func run() async throws {
        try checkCallHistory()
        try checkUnsavedCall()
        checkRecordingConsent()
        try await checkQuit()
        checkPaste()
        try await checkFiles()
    }

    /// Transcripts are kept once, apart from the history, and survive a store that can't be written.
    private static func checkCallHistory() throws {
        let store = folder.appending(path: "Calls")
        func open() -> CallHistory { CallHistory(directory: store) }
        func call(_ words: String) -> CallSession { CallSession(id: UUID(), started: .now, seconds: 56, turns: ["You: " + words], summary: "Discussed the ferry.") }
        let chat = open(), first = call("My private phrase is acorn.")
        chat.recordCall(first)
        chat.recordCall(first)
        let stale = open()
        precondition(stale.latest == 1 && stale.session(first.id)?.turns == first.turns)
        precondition(!stale.entries.contains { $0.text.contains("acorn") }, "The history has the transcript")
        // An out-of-date window saves after another one.
        chat.recordCall(call("Hello"))
        let second = call("Recover me")
        stale.recordCall(second)
        precondition(stale.problem != nil && !stale.hasUnsavedCall)
        let recovered = open()
        precondition(recovered.latest == 3 && recovered.session(second.id)?.turns == second.turns)
        print("PASS calls are saved once and recovered, and the history keeps only the summary")
    }

    /// Without a place to write, the transcript stays in memory until it is saved or discarded.
    private static func checkUnsavedCall() throws {
        let blocked = folder.appending(path: "Blocked")
        try Data().write(to: blocked)
        let history = CallHistory(directory: blocked)
        precondition(history.problem != nil && !history.hasUnsavedCall, "Calls that didn’t open looked fine")
        func call(_ words: String) -> CallSession { CallSession(id: UUID(), started: .now, seconds: 9, turns: ["You: " + words], summary: "A call") }
        history.recordCall(call("Forget this"))
        history.dismissProblem()
        precondition(history.problem == nil && !history.hasUnsavedCall)
        let kept = call("Keep this")
        history.recordCall(kept)
        history.retry()
        precondition(history.problem != nil && history.hasUnsavedCall, "A lost transcript said nothing")
        try FileManager.default.removeItem(at: blocked)
        history.saveCalls()
        precondition(history.problem != nil && !history.hasUnsavedCall, "Saving before the app quits left no copy")
        history.retry()
        precondition(history.problem == nil && history.entries.count == 1 && history.session(kept.id)?.turns == kept.turns)
        print("PASS a call that can't be saved says so and is kept for another try")
    }

    /// Nothing records without a fresh yes to this Huddle and this input.
    private static func checkRecordingConsent() {
        func offered(_ process: pid_t) -> (HuddleSession, UUID) {
            var session = HuddleSession()
            session.update(.joined(process), at: 2)
            session.update(.joined(process), at: 4)
            let token = session.offer(at: 4)!
            return (session, token)
        }
        var (session, token) = offered(1)
        precondition(session.accepts(token, at: 5) && !session.accepts(token, at: 65))
        session.update(.joined(2), at: 6)
        session.update(.joined(2), at: 8)
        precondition(!session.accepts(token, at: 8), "Another Huddle inherited the answer")
        (session, token) = offered(1)
        session.update(.left, at: 6)
        precondition(!session.accepts(token, at: 6))

        let notes = MeetingNotes()
        notes.prepareHuddle(1)
        precondition(!notes.approved && !notes.includeMicrophone)
        notes.approved = true
        notes.includeMicrophone = true
        precondition(!notes.approved, "The microphone joined an older yes")
        notes.text = "Retain this draft"
        notes.approved = true
        notes.phase = .starting
        notes.huddleSignal(confirmed: false, ended: true)
        precondition(!notes.approved && notes.phase == .review && notes.text == "Retain this draft")
        print("PASS recording needs a fresh yes, and an ended Huddle keeps its notes")
    }

    /// The app quits without a question only when no transcript would be lost.
    private static func checkQuit() async throws {
        let notes = MeetingNotes(), app = ApprovalDelegate()
        app.meetingNotes = notes
        precondition(app.applicationShouldTerminate(.shared) == .terminateNow)
        notes.phase = .listening
        precondition(notes.unsaved, "A running recording was lost")
        notes.text = "[00:01] Microphone · Order the clay"
        for phase in [MeetingNotes.Phase.paused, .review] {
            notes.phase = phase
            precondition(notes.unsaved)
        }
        let cancelled = try await notes.saveToGoOn { nil }
        let missing = folder.appending(path: "Missing/Meeting.txt"), file = folder.appending(path: "Meeting.txt")
        let failed = try? await notes.saveToGoOn { missing }
        precondition(!cancelled && failed == nil && notes.unsaved && notes.text.contains("clay"), "A failed save dropped the transcript")
        let saved = try await notes.saveToGoOn { file }
        let written = try String(contentsOf: file, encoding: .utf8)
        precondition(saved && written == notes.text && app.applicationShouldTerminate(.shared) == .terminateNow)
        notes.text += " today"
        precondition(notes.unsaved, "An edit after saving was lost")
        notes.phase = .finishing
        let late = try await notes.saveToGoOn(within: .milliseconds(10)) { file }
        precondition(late && notes.phase == .paused && !notes.unsaved, "A recording that never stops kept the app open")
        print("PASS quitting keeps a transcript that isn't saved")
    }

    /// Copied text keeps its words, also with a picture of it on the clipboard.
    private static func checkPaste() {
        for (text, html, expected) in [("410", nil, "410"), ("Tom & Jo\nhello", "<p>Tom &amp; Jo</p><img src='a.png'><p>hello</p>", "Tom & Jo [Image 1]\nhello")] as [(String, String?, String)] {
            let pasted = ImageMarker.joined(CopiedItem(text: text, html: html, image: Data([1])).pieces, first: 1, before: nil, after: "x")
            precondition(pasted == expected, pasted)
        }
    }

    private static func checkFiles() async throws {
        let image = NSImage(size: .init(width: 600, height: 400), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            ("Zürich to Bern" as NSString).draw(at: .init(x: 40, y: 200), withAttributes: [.font: NSFont.systemFont(ofSize: 40)])
            return true
        }
        let tiff = image.tiffRepresentation!, png = NSBitmapImageRep(data: tiff)!.representation(using: .png, properties: [:])!
        let page = NSTextView(frame: .init(x: 0, y: 0, width: 600, height: 400))
        page.string = "The train from Zürich to Bern leaves at 9:32."
        let pdf = page.dataWithPDF(inside: page.bounds), url = folder.appending(path: "Travel.pdf")
        try pdf.write(to: url)
        let document = try await AttachmentImport.prepare(url)
        precondition(document.kind == "pdf" && document.original == pdf && String(decoding: document.preview, as: UTF8.self).contains("Zürich"))
        // A pasted PNG keeps its bytes. A screenshot also offers an uncompressed copy, which is too large to send.
        let picture = try await AttachmentImport.prepare(.image(png)), screenshot = try await AttachmentImport.prepare(.image(tiff))
        precondition(picture.original == png && screenshot.original.count < tiff.count)
        precondition(picture.preview.starts(with: [0xff, 0xd8]) && picture.preview.count <= 384 << 10, "The server takes only small JPEG previews")
        print("PASS a PDF, a picture and a screenshot become files the server takes")
    }
}
