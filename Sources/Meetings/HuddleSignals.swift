#if os(macOS)
import AppKit
@preconcurrency import ApplicationServices
import CoreAudio
import Security

// The notification, an open review window and any capture belong to one local
// session. Nothing about the Huddle or its participants goes to the server.
nonisolated struct HuddleSession {
    enum Signal: Equatable {
        case joined(pid_t), left, unknown
    }

    private(set) var id: UUID?
    private(set) var process: pid_t?
    private var candidate: TimeInterval?
    private var missing: TimeInterval?
    private var offeredAt: TimeInterval?
    private(set) var confirmed = false

    mutating func update(_ signal: Signal, at now: TimeInterval) {
        confirmed = false
        guard case let .joined(pid) = signal else {
            candidate = nil
            if missing == nil { missing = now }
            if signal == .left || now - (missing ?? now) >= 12 { self = Self() }
            return
        }
        if process != pid || missing.map({ now - $0 >= 12 }) == true {
            self = Self()
            process = pid
        }
        missing = nil
        if candidate == nil { candidate = now }
        guard now - (candidate ?? now) >= 2 else { return }
        confirmed = true
        if id == nil { id = UUID() }
    }

    mutating func offer(at now: TimeInterval) -> UUID? {
        guard confirmed, let id, offeredAt == nil else { return nil }
        offeredAt = now
        return id
    }

    func accepts(_ token: UUID, at now: TimeInterval) -> Bool {
        confirmed && id == token && offeredAt.map { now - $0 < 60 } == true
    }
}

nonisolated enum SlackSignals {
    static let bundle = "com.tinyspeck.slackmacgap"

    static func allowed(prompt: Bool = false) -> Bool {
        guard #available(macOS 27.3, *) else { return false }
        let options: [String: Any] = [
            kAXTrustedCheckOptionTargetBundleIdentifier as String: bundle,
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt
        ]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func signedSlack(_ pid: pid_t, identifier: String) -> Bool {
        var code: SecCode?
        var requirement: SecRequirement?
        let filter = [kSecGuestAttributePid as String: pid] as CFDictionary
        let rule = "anchor apple generic and certificate leaf[subject.OU] = \"BQR82RBBHL\" and identifier \"\(identifier)\""
        return SecCodeCopyGuestWithAttributes(nil, filter, [], &code) == errSecSuccess &&
            SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess &&
            code.map { SecCodeCheckValidity($0, [], requirement) == errSecSuccess } == true
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func number(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var property = address(selector)
        var count: UInt32 = 4
        var result: UInt32 = 0
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &count, &result) == noErr else { return nil }
        return result
    }

    // Process activity only. No microphone access, process tap or samples.
    private static func audioActive() -> Bool {
        var list = address(kAudioHardwarePropertyProcessObjectList)
        let hal = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(hal, &list, 0, nil, &size) == noErr, size >= 4 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: Int(size)/4)
        let result = ids.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(hal, &list, 0, nil, &size, $0.baseAddress!)
        }
        guard result == noErr else { return false }
        for id in ids.prefix(Int(size)/4) {
            var key = address(kAudioProcessPropertyBundleID)
            var length = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var ref: Unmanaged<CFString>?
            guard AudioObjectGetPropertyData(id, &key, 0, nil, &length, &ref) == noErr,
                  let value = ref?.takeRetainedValue() as String?,
                  value == bundle || value == bundle + ".helper",
                  number(id, kAudioProcessPropertyIsRunningInput) == 1 || number(id, kAudioProcessPropertyIsRunningOutput) == 1,
                  let pid = number(id, kAudioProcessPropertyPID),
                  signedSlack(pid_t(bitPattern: pid), identifier: value) else { continue }
            return true
        }
        return false
    }

    enum Control { case leave, join }
    static func match(_ identifiers: [String]) -> Control? {
        let key = identifiers.joined(separator: " ").lowercased()
        guard key.contains("huddle") else { return nil }
        if key.contains("leave") || key.contains("hangup") || key.contains("disconnect") { return .leave }
        if key.contains("join") || key.contains("start") { return .join }
        return nil
    }

    // Only read structural attributes of controls. Slack exposes text, labels
    // and participant names elsewhere in this tree. Never request those.
    private static func controls(_ pid: pid_t) -> HuddleSession.Signal {
        func attr(_ node: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(node, name as CFString, &value) == .success ? value : nil
        }
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.15)
        guard var nodes = attr(root, kAXWindowsAttribute) as? [AXUIElement] else { return .unknown }
        var foundJoin = false
        var remaining = 2400
        let deadline = ContinuousClock.now + .milliseconds(1250)
        while let node = nodes.popLast() {
            guard remaining > 0, ContinuousClock.now < deadline else { return .unknown }
            remaining -= 1
            let role = attr(node, kAXRoleAttribute) as? String ?? ""
            if ["AXStaticText","AXTextField","AXTextArea","AXLink","AXImage","AXMenuItem"].contains(role) { continue }
            if ["AXButton","AXCheckBox","AXRadioButton","AXPopUpButton","AXToggle","AXSwitch"].contains(role) {
                let ids = ["AXIdentifier","AXDOMIdentifier"].compactMap { attr(node,$0) as? String }
                let classes = attr(node,"AXDOMClassList") as? [String] ?? []
                switch match(ids + classes) {
                case .leave: return .joined(pid)
                case .join: foundJoin = true
                default: break
                }
            }
            if let children = attr(node,kAXChildrenAttribute) as? [AXUIElement] { nodes.append(contentsOf:children) }
        }
        return foundJoin ? .left : .unknown
    }

    @concurrent static func read() async -> HuddleSession.Signal {
        guard !Task.isCancelled, allowed() else { return .unknown }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
        guard apps.count == 1, let pid = apps.first?.processIdentifier else { return apps.isEmpty ? .left : .unknown }
        guard audioActive(), signedSlack(pid, identifier: bundle), !Task.isCancelled else { return .unknown }
        return controls(pid)
    }
}
#endif
