#if os(macOS)
import AVFoundation
import ScreenCaptureKit
import Speech

@Observable final class MeetingNotes {
    enum Phase { case idle, starting, listening, finishing, paused, review }
    enum Delivery { case hybrid, local }
    private struct Turn {
        var time, duration: Double
        var source, body: String
    }

    var windowOpen = false
    var phase = Phase.idle
    var status = ""
    var title = "Meeting"
    var language = Locale.current.identifier
    var languages: [Locale] = []
    /// Everyone in the meeting agreed. A change of what is heard asks again.
    var approved = false

    // Sharing
    var delivery = Delivery.hybrid
    var topic = ""
    /// What still has to be shared.
    var text = ""
    /// What is already on its way.
    var shared = ""
    var part = 1
    /// The transcript as it was last saved on this Mac.
    private var saved = ""

    // Google Meet
    var googleMeet = false
    var meetCode = ""
    var meetTime = Date.now

    // This Mac
    var applications: [SCRunningApplication] = []
    var appID: pid_t = 0 {
        didSet {
            if oldValue != appID {
                approved = false
                includeMicrophone = !isSlack
                identifySpeakers = false
            }
        }
    }
    var includeMicrophone = true {
        didSet { if oldValue != includeMicrophone { approved = false } }
    }
    var identifySpeakers = false {
        didSet { if oldValue != identifySpeakers { approved = false } }
    }
    private(set) var huddlePID: pid_t?
    /// Slack still reports the Huddle.
    private(set) var confirmed = false

    private(set) var began = Date.now
    private var timeline = ContinuousClock.now
    /// Where the running part starts, in seconds since the first one.
    private var offset: Double = 0
    /// Changes with every start and close, so that late answers are ignored.
    private var generation = UUID()
    private var display: SCDisplay?
    private var capture: SCStream?
    private var output: MeetingStream?
    private var lines: [Turn] = []
    private var speakers = MeetingSpeakers()
    private var speakerTask: Task<Void, Never>?

    isolated deinit { speakerTask?.cancel() }

    /// Quitting or disconnecting now would lose words.
    var unsaved: Bool { phase == .listening || phase == .finishing || !text.isBlank && shared + text != saved }
    var preview: String { lines.last?.body ?? "Listening for speech…" }
    var isSlack: Bool {
        huddlePID != nil || applications.contains { $0.processID == appID && $0.bundleIdentifier == SlackSignals.bundle }
    }
    var canOfferHuddle: Bool {
        !windowOpen && phase == .idle && huddlePID == nil && text.isEmpty && appID == 0 && title == "Meeting"
    }

    func prepareHuddle(_ pid: pid_t) {
        guard canOfferHuddle else { return }
        googleMeet = false
        huddlePID = pid
        confirmed = true
        title = "Slack Huddle"
        includeMicrophone = false
        approved = false
    }

    func huddleSignal(confirmed: Bool, ended: Bool) {
        guard huddlePID != nil else { return }
        self.confirmed = confirmed && !ended
        guard !self.confirmed else { return }
        approved = false
        if ended { huddlePID = nil }
        switch phase {
        case .idle, .starting:
            if phase == .starting { cancelStart() }
            if ended && phase == .paused { phase = .review }
            if ended && phase == .idle {
                appID = 0
                if title == "Slack Huddle" { title = "Meeting" }
                status = "The Slack Huddle ended."
            }
        case .listening:
            Task { await stop(pause: !ended) }
        case .paused:
            if ended { phase = .review }
        case .finishing, .review: break
        }
    }

    func cancelStart() {
        guard phase == .starting else { return }
        generation = UUID()
        approved = false
        phase = text.isEmpty ? .idle : .paused
    }

    func review() {
        guard phase == .paused else { return }
        huddlePID = nil
        phase = .review
    }

    func choose() async {
        let id = generation
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            guard id == generation, phase == .idle, !Task.isCancelled else { return }
            display = content.displays.first
            applications = content.applications.filter { app in
                app.processID != ProcessInfo.processInfo.processIdentifier && !app.applicationName.isEmpty &&
                content.windows.contains { $0.owningApplication?.processID == app.processID && $0.windowLayer == 0 }
            }.sorted { $0.applicationName < $1.applicationName }
            status = applications.isEmpty ? "Open your meeting app and refresh." : ""
            if let pid = huddlePID {
                appID = applications.contains { $0.processID == pid && $0.bundleIdentifier == SlackSignals.bundle } ? pid : 0
                if appID == 0 { status = "Open Slack’s Huddle window and refresh apps." }
            } else if !applications.contains(where: { $0.processID == appID }) {
                appID = 0
            }
        } catch {
            guard id == generation, phase == .idle, !Task.isCancelled else { return }
            appID = 0
            status = "Allow screen and system audio recording in System Settings, then retry."
        }
    }

    func start() async {
        guard !googleMeet, approved, huddlePID == nil || (confirmed && huddlePID == appID), let display, let app = applications.first(where: { $0.processID == appID }),
              phase == .idle || phase == .paused else { return }
        let fresh = phase == .idle
        phase = .starting
        let id = UUID()
        generation = id
        let monitored = huddlePID
        let mic = includeMicrophone
        var tracks: [MeetingTrack] = []
        do {
            if mic {
                guard await AVCaptureDevice.requestAccess(for: .audio) else { throw ChatError.unavailable }
            }
            guard id == generation else { throw CancellationError() }
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else { throw ChatError.unavailable }
            for speaker in mic ? ["Microphone", "Meeting"] : ["Meeting"] {
                let track = try await MeetingTrack(locale: locale) { [weak self] seconds, duration, text in
                    guard let self, self.generation == id, seconds.isFinite else { return }
                    self.lines.append(Turn(time: max(0, seconds), duration: duration, source: speaker, body: text))
                }
                tracks.append(track)
                guard id == generation else { throw CancellationError() }
            }
            if let monitored {
                guard await SlackSignals.read() == .joined(monitored), generation == id, approved else {
                    throw ChatError.unavailable
                }
            }
            let receiver = MeetingStream(mic: mic ? tracks[0] : nil, meeting: tracks[mic ? 1 : 0]) { [weak self] in
                guard let self, self.generation == id else { return }
                Task { await self.stop(pause: false, interrupted: true) }
            }
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.captureMicrophone = mic
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 48000
            config.channelCount = 1
            let filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
            let stream = SCStream(filter: filter, configuration: config, delegate: receiver)
            // Register audio outputs only. Never subscribe to screen frames.
            try stream.addStreamOutput(receiver, type: .audio, sampleHandlerQueue: receiver.queue)
            if mic { try stream.addStreamOutput(receiver, type: .microphone, sampleHandlerQueue: receiver.queue) }
            if fresh { began = .now; timeline = .now }
            let elapsed = timeline.duration(to: .now).components
            offset = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            try await stream.startCapture()
            guard generation == id else { try? await stream.stopCapture(); throw CancellationError() }
            output = receiver
            capture = stream
            phase = .listening
            status = ""
            if identifySpeakers && isSlack { observeSpeakers(appID, id) }
        } catch {
            for track in tracks { await track.cancel() }
            if id == generation {
                phase = fresh ? .idle : .paused
                status = "Couldn’t start. Check the audio permissions and speech language."
            }
        }
    }

    private func observeSpeakers(_ pid: pid_t, _ id: UUID) {
        speakerTask?.cancel()
        speakerTask = Task { [weak self] in
            while !Task.isCancelled {
                let time = CMClockGetTime(CMClockGetHostTimeClock()).seconds
                let evidence = await SlackSignals.speaker(pid)
                guard !Task.isCancelled, let self, generation == id, phase == .listening else { return }
                let end = CMClockGetTime(CMClockGetHostTimeClock()).seconds
                let delay = end - time
                speakers.append(delay <= 0.45 ? evidence : .unknown, at: time + delay / 2)
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    func stop(pause: Bool, interrupted: Bool = false) async {
        guard phase == .listening, let capture, let output else { return }
        phase = .finishing
        speakerTask?.cancel()
        speakerTask = nil
        let id = generation
        let wasHuddle = huddlePID != nil
        try? await capture.stopCapture()
        let drained = await output.drain()
        var incomplete = interrupted || !drained
        for track in output.tracks {
            do { try await track.finish() } catch { incomplete = true; await track.cancel() }
        }
        guard id == generation else { return }
        self.capture = nil
        self.output = nil
        keepLines(origin: output.origin?.seconds ?? .nan)
        if incomplete { status = "There was a gap. Check for missing parts before you share." }
        phase = pause && (!wasHuddle || huddlePID != nil) ? .paused : .review
        if phase == .review { huddlePID = nil }
    }

    /// Ends a stop that hangs, with the words that are there.
    private func giveUpStopping() {
        guard phase == .listening || phase == .finishing else { return }
        generation = UUID()
        let tracks = output?.tracks ?? []
        Task { for track in tracks { await track.cancel() } }
        capture = nil
        output = nil
        keepLines(origin: .nan)
        status = "The recording didn’t stop properly and is now paused. The last words may be missing."
        phase = .paused
    }

    private func keepLines(origin: Double) {
        if !lines.isEmpty {
            let section = lines.sorted { $0.time < $1.time }.map { turn in
                let time = Int(offset + turn.time)
                var label = turn.source
                if label == "Meeting", let name = speakers.suggestion(start: origin + turn.time, duration: turn.duration) {
                    label = name + "?"
                }
                return String(format: "[%02d:%02d] ", time / 60, time % 60) + label + " · " + turn.body
            }.joined(separator: "\n")
            text += (text.isEmpty ? "" : "\n\nResumed\n") + section
            lines.removeAll()
        }
        speakers = MeetingSpeakers()
    }

    func save(to url: URL) throws {
        let transcript = shared + text
        try transcript.write(to: url, atomically: true, encoding: .utf8)
        saved = transcript
        status = "Transcript saved on this Mac."
    }

    /// Whether nothing is lost anymore. A recording pauses first, so its last words are in the file, and goes on if
    /// nothing was saved. Nil from `choose` is Cancel.
    func saveToGoOn(within limit: Duration = .seconds(10), _ choose: () -> URL?) async throws -> Bool {
        cancelStart()
        let running = phase == .listening, id = generation
        if running { Task { await stop(pause: true) } }
        let timeout = Task {
            try await Task.sleep(for: limit)
            giveUpStopping()
        }
        for await now in Observations({ self.phase }) where now != .listening && now != .finishing { break }
        timeout.cancel()
        guard unsaved else { return true }
        var safe = false
        defer { if !safe && running && id == generation { Task { await start() } } }
        guard let url = choose() else { return false }
        try save(to: url)
        safe = true
        return true
    }

    func close() {
        generation = UUID()
        speakerTask?.cancel()
        speakerTask = nil
        speakers = MeetingSpeakers()
        identifySpeakers = false
        let stream = capture, receiver = output
        capture = nil
        output = nil
        if let stream {
            Task {
                try? await stream.stopCapture()
                await receiver?.mic?.cancel()
                await receiver?.meeting.cancel()
            }
        }
        phase = .idle
        approved = false
        huddlePID = nil
        confirmed = false
        googleMeet = false
        meetCode = ""
        meetTime = .now
        includeMicrophone = true
        delivery = .hybrid
        lines = []
        text = ""
        shared = ""
        saved = ""
        part = 1
        topic = ""
        title = "Meeting"
        appID = 0
        applications = []
        display = nil
        status = ""
    }

    func importMeet(_ transcript: String) -> Bool {
        guard phase == .idle, googleMeet, huddlePID == nil, text.isEmpty,
              !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !transcript.utf8.contains(0), transcript.utf8.count <= 1_048_576 else { return false }
        text = transcript
        if title == "Meeting" { title = "Google Meet" }
        status = ""
        phase = .review
        return true
    }

    /// Keep speaker turns intact at the attachment boundary. The outbox
    /// owns accepted parts and the remaining text stays editable on Mac.
    static func segment(_ source: String) -> String {
        let cap = Upload.meetingLimit
        var bytes = 0
        var turns = 0
        var end = source.startIndex
        var boundary = end
        for c in source {
            bytes += c.utf8.count
            if bytes > cap { break }
            end = source.index(after: end)
            if c.isNewline {
                boundary = end
                turns += 1
                if turns == 12_000 { break }
            }
        }
        if end == source.endIndex { return source }
        return String(source[..<(boundary > source.startIndex ? boundary : end)])
    }
}
#endif
