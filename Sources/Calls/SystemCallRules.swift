import Foundation

/// What the system's mute and hold mean for a call. Only iPhone and iPad have such calls, and the checks run on a Mac,
/// so the decisions are apart from `SystemCall`, which carries them out.
struct SystemCallRules {
    /// Changes of the microphone that started in the app. Their echo is old news.
    private var own = Set<UUID>()
    /// iOS repeats each of them once more under another ID. An "on" that is still to come must not open a microphone
    /// that was muted since. If iOS ever leaves one out, one tap on Unmute is lost, and the microphone stays off.
    private var repeats = 0
    private(set) var onHold = false
    /// Another call put this one on hold, so it comes back when that is over. Otherwise the owner did, and only they end it.
    private var forAnother = false

    mutating func told(_ on: Bool, as id: UUID) {
        own.insert(id)
        if on { repeats += 1 }
    }

    /// The system refused, so nothing comes back.
    mutating func refused(_ on: Bool, as id: UUID) {
        guard own.remove(id) != nil else { return }
        // The repeat can come although the system refused.
        if on { repeats = max(0, repeats - 1) }
    }

    /// What the system says about the microphone, and whether the call has to follow. "Off" always counts.
    mutating func microphone(on: Bool, as id: UUID) -> (isEcho: Bool, follow: Bool) {
        if own.remove(id) != nil { return (true, false) }
        if on, repeats > 0 {
            repeats -= 1
            return (false, false)
        }
        return (false, true)
    }

    mutating func hold(_ on: Bool, otherCall: Bool) {
        // Another call doesn't change that the owner chose this hold.
        forAnother = on && otherCall && (!onHold || forAnother)
        onHold = on
    }

    var comesBack: Bool { !onHold || forAnother }
}
