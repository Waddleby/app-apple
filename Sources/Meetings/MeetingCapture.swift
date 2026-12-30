#if os(macOS)
import AVFoundation
import ScreenCaptureKit
import Speech

/// Writes down one voice source. Both sources use one capture timeline. Raw audio stays in memory.
nonisolated final class MeetingTrack: @unchecked Sendable {
    let analyzer: SpeechAnalyzer
    let input = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(256))
    /// Only used on the stream's serial output queue.
    private let converter: AnalyzerInputConverter
    private let reader: Task<Void, Error>

    init(locale: Locale, result: @escaping @MainActor @Sendable (Double, Double, String) -> Void) async throws {
        let module = SpeechTranscriber(locale: locale, preset: .transcription)
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await install.downloadAndInstall()
        }
        analyzer = SpeechAnalyzer(modules: [module])
        converter = try await AnalyzerInputConverter.converter(compatibleWith: [module])
        try await analyzer.start(inputSequence: input.stream)
        reader = Task {
            for try await value in module.results where value.isFinal {
                let text = String(value.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { await result(value.range.start.seconds, value.range.duration.seconds, text) }
            }
        }
    }

    func feed(_ sample: CMSampleBuffer, origin: CMTime) throws {
        guard let desc = sample.formatDescription, let stream = CMAudioFormatDescriptionGetStreamBasicDescription(desc),
              let format = AVAudioFormat(streamDescription: stream),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sample.numSamples))
        else { throw ChatError.response }
        buffer.frameLength = buffer.frameCapacity
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(sample.numSamples),
                                                           into: buffer.mutableAudioBufferList) == noErr else { throw ChatError.response }
        let time = try Self.audioTime(sample.presentationTimeStamp, origin: origin, rate: format.sampleRate)
        for frame in try converter.convert(buffer, at: time) {
            guard case .enqueued = input.continuation.yield(frame) else { throw ChatError.response }
        }
    }

    private static func audioTime(_ timestamp: CMTime, origin: CMTime, rate: Double) throws -> AVAudioTime {
        let delta = CMTimeSubtract(timestamp, origin)
        guard delta.isNumeric, rate >= 1, rate <= 384_000 else { throw ChatError.response }
        let ticks = delta.convertScale(CMTimeScale(rate), method: .default)
        guard ticks.isNumeric else { throw ChatError.response }
        return AVAudioTime(sampleTime: max(0, ticks.value), atRate: rate)
    }

    func flush() throws {
        for frame in try converter.flush() {
            guard case .enqueued = input.continuation.yield(frame) else { throw ChatError.response }
        }
    }

    func finish() async throws {
        input.continuation.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try await reader.value
    }

    func cancel() async {
        input.continuation.finish()
        reader.cancel()
        await analyzer.cancelAndFinishNow()
    }
}

nonisolated final class MeetingStream: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "app.waddleby.meeting")
    let mic: MeetingTrack?
    let meeting: MeetingTrack
    var tracks: [MeetingTrack] { [mic, meeting].compactMap { $0 } }
    private let interrupted: @MainActor @Sendable () -> Void
    // Only changed on the queue, also when the stream ends.
    private(set) var origin: CMTime?
    private var closed = false

    init(mic: MeetingTrack?, meeting: MeetingTrack, interrupted: @escaping @MainActor @Sendable () -> Void) {
        self.mic = mic
        self.meeting = meeting
        self.interrupted = interrupted
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !closed, buffer.isValid, buffer.numSamples > 0, type == .audio || type == .microphone else { return }
        guard buffer.presentationTimeStamp.isNumeric else { Task { await interrupted() }; return }
        let epoch = origin ?? buffer.presentationTimeStamp
        origin = epoch
        do { try (type == .microphone ? mic : meeting)?.feed(buffer, origin: epoch) }
        catch { Task { await interrupted() } }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { await interrupted() }
    }

    /// Takes no more sound and hands over what is left. Returns false when something was lost.
    func drain() async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in
                closed = true
                var complete = true
                for track in tracks {
                    do { try track.flush() } catch { complete = false }
                }
                done.resume(returning: complete)
            }
        }
    }
}
#endif
