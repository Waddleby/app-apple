import AVFoundation
import SwiftUI

@Observable final class VoiceSession {
    let dictation = Dictation()
    private var playback: AVSpeechSynthesizer?

    func dictate(completion: @escaping (_ text: String?, _ problem: String?) -> Void) {
        guard started == nil, !dictation.active else { return }
        stopReading()
        dictation.start(completion)
    }

    func readAloud(_ text: String) {
        guard started == nil, !dictation.active else { return }
        stopReading()
        let voice = AVSpeechSynthesizer()
        playback = voice
        voice.speak(AVSpeechUtterance(string: text))
    }

    func stopReading() {
        playback?.stopSpeaking(at: .immediate)
        playback = nil
    }

    var expanded = false {
        didSet {
            #if os(iOS)
            // Only the call screen shows the picture. Never leave the camera on out of sight.
            if !expanded { live?.setVideo(false) }
            #endif
        }
    }
    private(set) var live: LiveCall?
    /// One word for what happens now. A muted microphone always shows, because it is easy to miss.
    var doing: String {
        guard let live, live.connected else { return live?.status ?? "Microphone off" }
        return !live.micOn ? live.status : live.speaking ? "Speaking" : live.state == .thinking ? "Working" : "Listening"
    }
    var timerStart: Date? { live?.closed == false ? live?.connectedAt : nil }
    var captions: [String] { live?.lines ?? [] }
    var micOn: Bool { live?.micOn ?? false }
    var indicator: GestureStateName { live?.state ?? .idle }

    /// Everything that keeps the call going without a window: locked, behind another app or with the window closed.
    private var running: [Task<Void, Never>] = []
    private var closing: (any NSObjectProtocol)?
    #if os(iOS)
    private(set) var system: SystemCall?
    #endif
    private var sessionID = UUID()
    private(set) var started: Date?
    private(set) var topicID: UUID?
    private(set) var title = ""

    /// Calls start with voice only, unless someone asks for video.
    func open(_ model: Model, video: Bool = false) {
        // Calls are with the assistant. Topics are subjects, not people, so they can't be called.
        guard started == nil, !dictation.active, model.selectedTopic == nil, let chat = model.server else { return }
        stopReading()
        sessionID = UUID()
        topicID = model.selectedTopic
        title = model.name
        started = .now
        let call = LiveCall(chat: chat, topic: topicID, id: sessionID)
        chat.beginCall(sessionID.uuidString.lowercased())
        live = call
        #if os(iOS)
        expanded = true
        #else
        expanded = false
        #endif
        call.setVideo(video)
        call.whenClosed = { [weak self, weak model] call in if let model { self?.keep(call, model) } }
        attend(call, chat, model)
        call.start()
    }

    private func attend(_ call: LiveCall, _ chat: ServerChat, _ model: Model) {
        running = [
            // Answers come from the chat. The window reads it too, and stops when it is gone.
            Task { await chat.synchronize() },
            Task { [weak call] in
                let changes = Observations { (chat.messages.map(\.rev), chat.messages.count, chat.sendProblem, chat.callQuestions.map(\.id), chat.readProblem) }
                for await (_, _, _, _, problem) in changes {
                    guard let call, !Task.isCancelled else { return }
                    if problem == .unauthorized { call.finish("The call ended because this device was removed from the server.") }
                    call.sync()
                }
            },
            Task { [weak call] in
                while !Task.isCancelled {
                    call?.check()
                    try? await Task.sleep(for: .seconds(5))
                }
            },
            // If the app dies during the call, it finds this on its next start.
            Task { [weak self, weak call, weak model] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    guard !Task.isCancelled, let self, let call, let model, let (session, details) = summary(of: call, model) else { continue }
                    model.callHistory.backUp(session, details: details)
                }
            },
        ]
        #if os(iOS)
        let quits = UIApplication.willTerminateNotification
        let system = SystemCall(call, id: sessionID, name: model.name) { [weak self, weak model] in if let model { self?.end(model) } }
        self.system = system
        call.openSound = { [weak system] in try await system?.begin() }
        running.append(Task { [weak self, weak call] in
            for await _ in Observations({ (call?.micOn, call?.connectedAt) }) { self?.system?.update() }
        })
        #else
        let quits = NSApplication.willTerminateNotification
        #endif
        closing = NotificationCenter.default.addObserver(forName: quits, object: nil, queue: nil) { [weak self, weak model] _ in
            MainActor.assumeIsolated {
                if let model { self?.end(model) }
            }
        }
    }

    /// The owner hangs up, or leaves a call that already ended.
    func end(_ model: Model) {
        guard started != nil, let live else { return }
        live.finish("Ended", hungUp: true, leaving: model.server?.account.id != live.details.account)
        self.live = nil
        started = nil
        expanded = false
    }

    /// Saves the call the moment it is over. Nobody may come back to a call that ended on a locked phone.
    private func keep(_ live: LiveCall, _ model: Model) {
        running.forEach { $0.cancel() }
        running = []
        if let closing { NotificationCenter.default.removeObserver(closing) }
        closing = nil
        #if os(iOS)
        system?.close()
        system = nil
        #endif
        let server = model.server.flatMap { $0.account.id == live.details.account ? $0 : nil }
        let opened = sessionID.uuidString.lowercased()
        server?.hangUp()
        func close() { if server?.openCall == opened { server?.openCall = nil } }
        guard let (session, details) = summary(of: live, model) else { close(); return }
        model.callHistory.recordCall(session, details: details)
        guard let server else { close(); return }
        finishing {
            await model.callHistory.syncCalls(to: server)
            close()
        }
    }

    /// The call as it is saved. Nil before anyone could speak.
    private func summary(of live: LiveCall, _ model: Model) -> (CallSession, Data?)? {
        guard started != nil, let connected = live.connectedAt else { return nil }
        var details = live.details
        let elapsed = details.liveSeconds ?? max(0, Int(Date.now.timeIntervalSince(connected)))
        details.liveSeconds = elapsed
        if let server = model.server, server.account.id == details.account {
            let turns = live.segments.compactMap { segment -> CallRecord.Turn? in
                let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                return CallRecord.Turn(owner: segment.owner, startMs: segment.start, text: text)
            }.sorted { $0.startMs < $1.startMs }
            let record = CallRecord(id: sessionID.uuidString.lowercased(), chatId: server.account.chatId,
                                    topicId: live.topic, seconds: elapsed, turns: turns)
            details.pendingSync = try? JSONEncoder().encode(record)
        }
        return (CallSession(id: sessionID, started: connected, seconds: elapsed, turns: live.lines, summary: live.recap ?? "Call ended"),
                try? JSONEncoder().encode(details))
    }
}
