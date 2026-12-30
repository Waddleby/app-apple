import AVFoundation
@preconcurrency import Speech

/// Turns speech into text for the message field, on this device only. It uses the microphone without a call.
@Observable final class Dictation {
    private(set) var partial = ""
    private(set) var listening = false
    /// The microphone is not on yet, or Apple Speech still works on the last phrase.
    private(set) var pending = false
    private(set) var status = "Microphone off"
    var active: Bool { completion != nil }

    private var completion: ((_ text: String?, _ problem: String?) -> Void)?
    /// Changes with every stop, so that late answers from Apple Speech are ignored.
    private var generation = UUID()
    private var engine: AVAudioEngine?
    private var task: SFSpeechRecognitionTask?
    private var setup: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?

    /// Calls `completion` once, with the text or with what went wrong. After `cancel` it is not called.
    func start(_ completion: @escaping (_ text: String?, _ problem: String?) -> Void) {
        self.completion = completion
        pending = true
        status = "Checking on-device speech…"
        let id = generation
        setup = Task { [weak self] in
            guard let self, generation == id else { return }
            defer { if generation == id { setup = nil } }
            let language = UserDefaults.standard.string(forKey: "speech.locale") ?? ""
            let locale = language.isEmpty ? Locale.current : Locale(identifier: language)
            guard let speech = SFSpeechRecognizer(locale: locale), speech.supportsOnDeviceRecognition else {
                stop("On-device speech is unavailable for this language or device.")
                return
            }
            let authorized = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { @Sendable result in
                    continuation.resume(returning: result == .authorized)
                }
            }
            guard generation == id else { return }
            guard authorized, await AVCaptureDevice.requestAccess(for: .audio) else {
                if generation == id { stop("Allow Speech Recognition and Microphone in Settings.") }
                return
            }
            guard generation == id else { return }
            do { try listen(with: speech) } catch { stop("Couldn’t start the microphone. Try again.") }
        }
    }

    private func listen(with speech: SFSpeechRecognizer) throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)
        #endif
        let audio = AVAudioEngine()
        let node = audio.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            stop("No microphone available.")
            return
        }
        let buffer = SFSpeechAudioBufferRecognitionRequest()
        buffer.requiresOnDeviceRecognition = true
        buffer.shouldReportPartialResults = true
        buffer.addsPunctuation = true
        recognizer = speech
        request = buffer
        engine = audio
        try Self.install(node, format: format, buffer: buffer)
        let id = generation
        task = speech.recognitionTask(with: buffer) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in
                guard let self, self.generation == id else { return }
                if let text { self.partial = text }
                if final {
                    let text = self.partial.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.stop("No speech detected. Try again.", transcript: text.isEmpty ? nil : text)
                } else if failed {
                    self.stop("Dictation stopped. Try again.")
                }
            }
        }
        audio.prepare()
        try audio.start()
        listening = true
        pending = false
        status = "Listening on device"
    }

    /// The audio thread calls the tap, so it must not belong to the main actor.
    nonisolated private static func install(
        _ input: AVAudioInputNode, format: AVAudioFormat,
        buffer: SFSpeechAudioBufferRecognitionRequest
    ) throws {
        try input.installAudioTap(onBus: 0, bufferSize: 1024, format: format) { audio, _ in
            buffer.append(AVAudioPCMBuffer(copying: audio))
        }
    }

    /// Stops the microphone immediately and gives Apple Speech a chance to finalize the last phrase.
    func finish() {
        guard listening else { return }
        listening = false
        pending = true
        status = "Finishing transcript…"
        let id = generation
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        request?.endAudio()
        task?.finish()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self, generation == id else { return }
            stop("Dictation timed out. Try again.")
        }
    }

    func cancel() {
        guard active else { return }
        completion = nil
        stop("Microphone off")
    }

    private func stop(_ reason: String, transcript: String? = nil) {
        let completion = completion
        self.completion = nil
        generation = UUID()
        setup?.cancel()
        setup = nil
        timeout?.cancel()
        timeout = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        task = nil
        recognizer = nil
        engine = nil
        request = nil
        partial = ""
        listening = false
        pending = false
        status = transcript == nil ? reason : "Microphone off"
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        completion?(transcript, transcript == nil ? reason : nil)
    }
}
