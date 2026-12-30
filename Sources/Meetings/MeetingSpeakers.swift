#if os(macOS)
import AppKit
import ApplicationServices

// Only a stable, single active tile can suggest a name. No inference from
// a roster, the last speaker, a presenter or a missing observation.
nonisolated struct MeetingSpeakers {
    enum Evidence: Equatable {
        case unknown, overlap, single(String)
    }
    struct Sample {
        let time: Double
        let value: Evidence
    }
    private var samples: [Sample] = []

    static func clean(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(name.count), !["you","me","unknown","microphone","meeting"].contains(name.lowercased()),
              name.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
              !name.contains(" · "), !name.contains("["), !name.hasSuffix("?") else { return nil }
        return name
    }

    mutating func append(_ value: Evidence, at time: Double) {
        guard time.isFinite, time > (samples.last?.time ?? -.infinity) else { return }
        samples.append(Sample(time: time, value: value))
    }

    func suggestion(start: Double, duration: Double) -> String? {
        guard start.isFinite, duration.isFinite, duration >= 0.6 else { return nil }
        var low = 0, high = samples.count
        while low < high {
            let mid = (low + high) / 2
            if samples[mid].time < start { low = mid + 1 } else { high = mid }
        }
        var name: String?, last: Double?, first: Double?, previous: Double?
        var coverage = 0.0
        // Three missed 300 ms polls can hide a complete speaker change.
        // Do not join disjoint fragments just because the same name returns.
        let maxGap = min(0.9, duration * 0.45)
        for sample in samples[low...] {
            if sample.time > start + duration { break }
            switch sample.value {
            case .overlap: return nil
            case .unknown: last = nil
            case .single(let current):
                if let name, name != current { return nil }
                guard Self.clean(current) == current else { return nil }
                if let previous, sample.time - previous > maxGap { return nil }
                if first == nil { first = sample.time }
                previous = sample.time
                name = current
                if let last { coverage += sample.time - last }
                last = sample.time
            }
        }
        guard let first, let previous, first - start <= maxGap,
              start + duration - previous <= maxGap else { return nil }
        return coverage >= duration * 0.65 ? name : nil
    }

    // Only rewrite the speaker slot of a generated turn. Quoted names,
    // timestamps in the body and hand-edited labels stay untouched.
    private static func hint(_ line: String) -> (String, Range<String.Index>)? {
        guard line.hasPrefix("["), let end = line.range(of: "] "),
              line[..<end.lowerBound].dropFirst().wholeMatch(of: /[0-9]{2,}:[0-9]{2}/) != nil,
              let stop = line[end.upperBound...].range(of: " · ") else { return nil }
        let slot = end.upperBound..<stop.lowerBound
        guard line[slot].hasSuffix("?"), let name = clean(String(line[slot].dropLast())),
              name == line[slot].dropLast(), !name.hasSuffix("?") else { return nil }
        return (name, slot)
    }

    static func suggestions(_ text: String) -> [String] {
        Array(Set(text.split(separator: "\n").compactMap { hint(String($0))?.0 })).sorted()
    }

    static func turns(_ text: String, for name: String) -> [(index: Int, line: String)] {
        text.components(separatedBy: "\n").enumerated().compactMap { index, line in
            hint(line)?.0 == name ? (index, line) : nil
        }
    }

    static func resolving(_ text: String, name: String? = nil, confirm: Bool = false, turn: Int? = nil) -> String {
        text.components(separatedBy: "\n").enumerated().map { index, line in
            if let turn, index != turn { return line }
            guard let (speaker, range) = hint(line), name == nil || speaker == name else { return line }
            return line.replacingCharacters(in: range, with: confirm && name != nil ? speaker : "Meeting")
        }.joined(separator: "\n")
    }

    static func profile(_ label: String) -> String? {
        guard label.hasPrefix("View ") else { return nil }
        for end in ["'s profile","’s profile"] where label.hasSuffix(end) {
            return clean(String(label.dropFirst(5).dropLast(end.count)))
        }
        return nil
    }
}

extension SlackSignals {
    // This path runs only during approved transcription with speaker hints on.
    // Resolve profile labels solely inside a peer tile, never in the sidebar.
    @concurrent static func speaker(_ pid: pid_t) async -> MeetingSpeakers.Evidence {
        guard allowed(), signedSlack(pid, identifier: bundle), !Task.isCancelled else { return .unknown }
        func attr<T>(_ node: AXUIElement, _ key: String) -> T? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return nil }
            return value as? T
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        guard let windows: [AXUIElement] = attr(app, kAXWindowsAttribute) else { return .unknown }
        var stack: [(AXUIElement,Int?,Bool)] = windows.map { ($0,nil,false) }
        var names: [Set<String>] = [], active: Set<Int> = [], muted: Set<Int> = [], local: Set<Int> = []
        let deadline = ContinuousClock.now + .milliseconds(500)
        var remaining = 2400
        while let (node, parent, ownTile) = stack.popLast() {
            guard !Task.isCancelled, remaining > 0, ContinuousClock.now < deadline else { return .unknown }
            remaining -= 1
            let role: String = attr(node,kAXRoleAttribute) ?? ""
            if ["AXStaticText","AXTextArea","AXTextField","AXMenuItem"].contains(role) { continue }
            let classes: [String] = attr(node,"AXDOMClassList") ?? []
            var isLocal = ownTile
            if role == "AXCell" || classes.contains("p-huddle_peer_tile") {
                let field: String = attr(node,"AXDOMIdentifier") ?? ""
                isLocal = ownTile || field.hasPrefix("huddle-grid-gridcell-self_")
            }
            var index = parent
            if classes.contains("p-huddle_peer_tile") {
                index = names.count
                names.append([])
                if isLocal { local.insert(names.count-1) }
            }
            if let index {
                if classes.contains("p-huddle_peer_tile__overlay--active_speaker") { active.insert(index) }
                if classes.contains("p-huddle_peer_tile__name_overlay--muted") { muted.insert(index) }
                for key in [kAXDescriptionAttribute, kAXTitleAttribute] {
                    if let label: String = attr(node,key), let name = MeetingSpeakers.profile(label) {
                        names[index].insert(name)
                    }
                }
            }
            if let children: [AXUIElement] = attr(node,kAXChildrenAttribute) {
                stack += children.map { ($0,index,isLocal) }
            }
        }
        guard active.count <= 1 else { return .overlap }
        guard let index = active.first, !local.contains(index), !muted.contains(index), names[index].count == 1,
              let name = names[index].first, names.filter({ $0.contains(name) }).count == 1 else { return .unknown }
        return .single(name)
    }
}
#endif
