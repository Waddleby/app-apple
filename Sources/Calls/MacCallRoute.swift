#if os(macOS)
import CoreAudio
import Foundation

/// A Bluetooth headset can switch its output rate only *after* its mic starts.
/// Put it in duplex mode before WebRTC creates its playout converter. Never
/// change the system's default devices, nominal rates or volume.
@MainActor
final class MacCallRoute {
    private var input = AudioDeviceID(kAudioObjectUnknown)
    private var callback: AudioDeviceIOProcID?

    private static func device(_ selector: AudioObjectPropertySelector) -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: id))
        _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return id
    }

    private static func bluetooth(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: transport))
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &transport) == noErr else { return false }
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    struct Format: Equatable {
        let id: AudioDeviceID
        let rate: Double
        let channels: UInt32
    }

    static func output() -> Format? {
        let id = device(kAudioHardwarePropertyDefaultOutputDevice)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamFormat,
                                                 mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var stream = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: stream))
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &stream) == noErr,
              stream.mSampleRate > 0, stream.mChannelsPerFrame > 0 else { return nil }
        return Format(id: id, rate: stream.mSampleRate, channels: stream.mChannelsPerFrame)
    }

    func prepare() async throws {
        try Task.checkCancellation()
        input = Self.device(kAudioHardwarePropertyDefaultInputDevice)
        guard Self.bluetooth(input), let initial = Self.output(), Self.bluetooth(initial.id) else { return }

        // An empty real-time callback activates the route without copying,
        // recording or transmitting samples. WebRTC takes over when ready.
        var proc: AudioDeviceIOProcID?
        guard AudioDeviceCreateIOProcIDWithBlock(&proc, input, nil, { @Sendable _, _, _, _, _ in }) == noErr,
              let proc else { return }
        callback = proc
        guard AudioDeviceStart(input, proc) == noErr else { stop(); return }
        var previous = initial
        var stable = 0
        for _ in 0..<24 {
            try await Task.sleep(for: .milliseconds(50))
            guard let format = Self.output() else { stable = 0; continue }
            stable = format == previous ? stable + 1 : 0
            previous = format
            // Give an unchanged route time to start the Bluetooth switch.
            if stable >= (format == initial ? 10 : 4) { return }
        }
    }

    func stop() {
        guard let callback else { return }
        AudioDeviceStop(input, callback)
        AudioDeviceDestroyIOProcID(input, callback)
        self.callback = nil
    }
}
#endif
