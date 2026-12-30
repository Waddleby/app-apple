import Foundation
@preconcurrency import WebRTC

// WebRTC owns echo cancellation, packet pacing and the media route. Only JSON
// control messages cross into the application. Keep callbacks in arrival order.
nonisolated private final class CallEvents: NSObject, RTCDataChannelDelegate, RTCPeerConnectionDelegate {
    let pipe = AsyncStream<LivePeer.Event>.makeStream(bufferingPolicy: .bufferingOldest(256))
    func emit(_ event: LivePeer.Event) {
        if case .dropped = pipe.continuation.yield(event) { pipe.continuation.finish() }
    }
    func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard !buffer.isBinary, buffer.data.count <= 256 * 1024 else { return }
        emit(.message(buffer.data))
    }
    func dataChannelDidChangeState(_ channel: RTCDataChannel) {
        if channel.readyState == .closed { pipe.continuation.finish() }
    }
    func peerConnection(_ peer: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        switch newState {
        case .disconnected: emit(.dropped)
        case .connected, .completed: emit(.connected)
        // Another network can still bring it back. The call decides how long to wait.
        case .failed: emit(.dropped)
        case .closed: pipe.continuation.finish()
        default: break
        }
    }
    func peerConnection(_ peer: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peer: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peer: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peer: RTCPeerConnection) {}
    func peerConnection(_ peer: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peer: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    func peerConnection(_ peer: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peer: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}

final class LivePeer {
    nonisolated enum Event: Sendable { case message(Data), dropped, connected }
    enum Failure: Error { case unavailable }
    private let events = CallEvents()
    var stream: AsyncStream<Event> { events.pipe.stream }
    private static let initializeSSL: Void = { RTCInitializeSSL() }()
    // Bind each call to the current device format, even after a headset change.
    private let factory: RTCPeerConnectionFactory
    private let peer: RTCPeerConnection
    private let mic: RTCAudioTrack
    private let data: RTCDataChannel
    private let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)

    init() throws {
        _ = Self.initializeSSL
        factory = RTCPeerConnectionFactory()
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        // Keeps looking for a way out, so the call survives a change from Wi-Fi to mobile data.
        config.continualGatheringPolicy = .gatherContinually
        guard let rtc = factory.peerConnection(with: config, constraints: constraints, delegate: events)
        else { throw Failure.unavailable }
        peer = rtc
        mic = factory.audioTrack(withTrackId: "voice")
        mic.isEnabled = false
        guard peer.add(mic, streamIds: ["pip"]) != nil,
              let channel = peer.dataChannel(forLabel: "oai-events", configuration: RTCDataChannelConfiguration())
        else { rtc.close(); throw Failure.unavailable }
        data = channel
        channel.delegate = events
    }

    func offer() async throws -> String {
        let description = try await peer.offer(for: constraints)
        try Task.checkCancellation()
        try await peer.setLocalDescription(description)
        return description.sdp
    }
    func connect(answer: String) async throws {
        try await peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer))
    }
    var playbackReady: Bool {
        guard data.readyState == .open, [.connected, .completed].contains(peer.iceConnectionState) else { return false }
        return peer.receivers.contains { $0.track is RTCAudioTrack && $0.track?.readyState == .live }
    }
    func capture(_ enabled: Bool) { mic.isEnabled = enabled }
    func playback(_ enabled: Bool) {
        for receiver in peer.receivers { receiver.track?.isEnabled = enabled }
    }
    func send(_ message: Data) -> Bool {
        data.readyState == .open && data.sendData(RTCDataBuffer(data: message, isBinary: false))
    }
    func close() {
        capture(false)
        playback(false)
        events.pipe.continuation.finish()
        data.close()
        peer.close()
    }
}
