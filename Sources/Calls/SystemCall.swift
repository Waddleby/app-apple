#if os(iOS)
import AVFAudio
import CallKit
import UIKit
import UserNotifications
@preconcurrency import WebRTC

/// The call as iPhone and iPad know it. While the app is open it shows its own screen. Everywhere else the system shows
/// the call like any other: on the Lock Screen, in the Dynamic Island and next to phone calls. It only learns Pip's name.
///
/// `LiveCall` stays the one place that knows about the microphone. What the system asks for goes there, and what the
/// owner does in the app is told to the system from there.
final class SystemCall: NSObject {
    private enum Shown { case asking, bySystem, onlyHere }
    private static let options: AVAudioSession.CategoryOptions = [.allowBluetoothHFP, .defaultToSpeaker]
    /// Apple wants a single one for the whole app.
    private static let provider: CXProvider = {
        let setup = CXProviderConfiguration()
        setup.maximumCallGroups = 1
        setup.maximumCallsPerCallGroup = 1
        setup.supportedHandleTypes = [.generic]
        setup.includesCallsInRecents = false
        // The button that leads back to the app. Apple takes the shape from a square of 40 points.
        let square = CGRect(x: 0, y: 0, width: 40, height: 40)
        setup.iconTemplateImageData = UIGraphicsImageRenderer(bounds: square).pngData { _ in
            guard let bird = UIImage(systemName: "bird.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28)) else { return }
            bird.draw(at: CGPoint(x: square.midX - bird.size.width / 2, y: square.midY - bird.size.height / 2))
        }
        return CXProvider(configuration: setup)
    }()

    /// Apps in China may not use CallKit. The simulator has no screen for calls and hangs up at once.
    private static var available: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        Locale.current.region != .chinaMainland
        #endif
    }

    private let call: LiveCall
    private let id: UUID
    private let name: String
    private let end: () -> Void
    private let controller = CXCallController()
    private let session = AVAudioSession.sharedInstance()
    private var shown = Shown.asking
    /// The system ended the call, so it needn't be told.
    private var endedOutside = false
    private var connected = false
    /// The microphone as the system shows it.
    private var toldMic = true
    private var rules = SystemCallRules()
    /// Whether the sound is ours. Nil until the system gave it to us for the first time.
    private var sounding: Bool?
    private var tokens: [NotificationCenter.ObservationToken] = []
    private var observers: [any NSObjectProtocol] = []

    init(_ call: LiveCall, id: UUID, name: String, end: @escaping () -> Void) {
        (self.call, self.id, self.name, self.end) = (call, id, name, end)
        super.init()
        controller.callObserver.setDelegate(self, queue: nil)
        let center = NotificationCenter.default
        tokens = [
            center.addObserver(of: session, for: .didBecomeInactive) { [weak self] message in
                if case .systemInterruption = message.deactivationResult { self?.sound(false) }
            },
            center.addObserver(of: session, for: .didBecomeActive) { [weak self] _ in self?.sound(true) },
            center.addObserver(of: session, for: .resumptionRecommendation) { [weak self] message in
                if message.recommendation == .shouldResume { self?.takeSound() }
            },
        ]
        observers = [
            on(UIApplication.didBecomeActiveNotification) { [weak self] _ in self?.comeBack() },
            on(UIApplication.didEnterBackgroundNotification) { [weak self] _ in self?.left() },
            on(AVAudioSession.routeChangeNotification) { [weak self] note in
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
                // Without headphones or the car, Pip goes on quietly at the ear and not aloud for everyone nearby, as Phone does.
                if reason == .oldDeviceUnavailable { try? self?.route([.allowBluetoothHFP]) }
            },
        ]
    }

    private func on(_ name: Notification.Name, _ act: @escaping @MainActor (Notification) -> Void) -> any NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated { act(note) }
        }
    }

    private func route(_ options: AVAudioSession.CategoryOptions) throws {
        let setup = RTCAudioSessionConfiguration.webRTC()
        setup.categoryOptions = options
        RTCAudioSessionConfiguration.setWebRTC(setup)
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: options)
    }

    // MARK: Start and end

    /// Registers the call. WebRTC waits until the system says that the sound is ours.
    func begin() async throws {
        let audio = RTCAudioSession.sharedInstance()
        try route(Self.options)
        if Self.available {
            audio.isAudioEnabled = false
            audio.useManualAudio = true
            Self.provider.setDelegate(self, queue: nil)
            let start = CXStartCallAction(call: id, handle: CXHandle(type: .generic, value: name))
            if (try? await controller.request(CXTransaction(action: start))) != nil {
                shown = .bySystem
                guard !call.closed else { return report(.remoteEnded) }
                update()
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(10))
                    if let self, sounding == nil { call.finish("The sound for this call didn’t start. Call again.") }
                }
                return
            }
        }
        guard !call.closed else { return }
        // The call works here, and only here.
        shown = .onlyHere
        audio.useManualAudio = false
        try session.setActive(true)
        sounding = true
        left()
    }

    /// Tells the system what changed in the app.
    func update() {
        guard shown == .bySystem, !call.closed else { return }
        if !connected, let since = call.connectedAt {
            connected = true
            Self.provider.reportOutgoingCall(with: id, connectedAt: since)
            describe()
        }
        guard call.micOn != toldMic else { return }
        toldMic = call.micOn
        let change = CXSetMutedCallAction(call: id, muted: !toldMic)
        rules.told(toldMic, as: change.uuid)
        Task { [toldMic] in
            guard (try? await controller.request(CXTransaction(action: change))) == nil else { return }
            rules.refused(toldMic, as: change.uuid)
            // The system must never show a microphone as off that is on.
            if toldMic { call.setMic(false) }
        }
    }

    /// Everything the system learns: a name, and that a phone call can put this one on hold.
    private func describe() {
        let update = CXCallUpdate()
        update.localizedCallerName = name
        update.supportsHolding = true
        update.supportsDTMF = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        Self.provider.reportCall(with: id, updated: update)
    }

    /// Off screen only the system can show the call. If it doesn't, the call can't go on.
    private func left() {
        guard shown == .onlyHere, !call.closed, UIApplication.shared.applicationState == .background else { return }
        call.finish("The call ended because the iPhone can’t show it outside of Waddleby.")
    }

    private func report(_ reason: CXCallEndedReason) {
        Self.provider.reportCall(with: id, endedAt: nil, reason: reason)
    }

    func close() {
        tokens.forEach(NotificationCenter.default.removeObserver)
        observers.forEach(NotificationCenter.default.removeObserver)
        (tokens, observers) = ([], [])
        give(false)
        switch shown {
        case .bySystem:
            if !endedOutside { report(.remoteEnded) }
        case .onlyHere: try? session.setActive(false, options: .notifyOthersOnDeactivation)
        case .asking: break // `begin` sees that the call is over.
        }
        guard !call.hungUp, UIApplication.shared.applicationState != .active else { return }
        let note = UNMutableNotificationContent()
        note.title = "Call with \(name) ended"
        note.body = call.status
        note.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id.uuidString, content: note, trigger: nil))
    }

    // MARK: Hold and sound

    /// No other call is in the way.
    var canResume: Bool { !controller.callObserver.calls.contains { $0.uuid != id && !$0.hasEnded } }

    /// Takes the call off hold and gets the sound back, unless a phone call still has it.
    func resume() {
        guard call.held, canResume else { return }
        if rules.onHold {
            controller.request(CXTransaction(action: CXSetHeldCallAction(call: id, onHold: false))) { _ in }
        } else { takeSound() }
    }

    /// The same without a tap. A hold that the owner chose stays until they end it.
    private func comeBack() {
        if rules.comesBack { resume() }
    }

    private func takeSound() {
        if sounding == false, (try? session.setActive(true)) != nil { sound(true) }
    }

    private func sound(_ ours: Bool) {
        // The first time is up to the system.
        guard sounding != nil else { return }
        sounding = ours
        give(ours)
        settle()
    }

    /// WebRTC may only use the sound while the system lets this call have it.
    private func give(_ on: Bool) {
        let audio = RTCAudioSession.sharedInstance()
        // The system can hand it over before it confirms the start.
        guard shown != .onlyHere, audio.isAudioEnabled != on else { return }
        if on { audio.audioSessionDidActivate(session) } else { audio.audioSessionDidDeactivate(session) }
        audio.isAudioEnabled = on
    }

    private func settle() { call.hold(rules.onHold || sounding == false) }
}

extension SystemCall: CXProviderDelegate, CXCallObserverDelegate {
    func providerDidReset(_ provider: CXProvider) {
        endedOutside = true
        call.finish("Call ended")
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        guard action.callUUID == id else { return action.fail() }
        action.fulfill()
        describe()
        provider.reportOutgoingCall(with: id, startedConnectingAt: nil)
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        guard action.callUUID == id else { return action.fail() }
        endedOutside = true
        end()
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        guard action.callUUID == id else { return action.fail() }
        let on = !action.isMuted, news = rules.microphone(on: on, as: action.uuid)
        if !news.isEcho { toldMic = on }
        if news.follow { call.setMic(on) }
        action.fulfill()
        // Where the call didn't follow, the system learns the truth again.
        update()
    }

    func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
        guard action.callUUID == id else { return action.fail() }
        rules.hold(action.isOnHold, otherCall: !canResume)
        settle()
        action.fulfill()
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        sounding = true
        sound(true)
    }

    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        sound(false)
    }

    /// Once the phone call is over, Pip comes back without a tap.
    func callObserver(_ observer: CXCallObserver, callChanged other: CXCall) {
        if other.uuid != id, other.hasEnded { comeBack() }
    }
}
#endif
