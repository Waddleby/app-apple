import Foundation

enum ChatError: String, LocalizedError {
    case attachment = "Couldn’t open the saved file. Is there space on this device?"
    case address = "Enter an HTTPS address, without a path."
    case token = "The saved device key is invalid. Pair this device again."
    case setupCode = "Paste the entire setup code from Waddleby web settings."
    case expiredCode = "This code expired. Create a new one in web settings."
    case loopback = "This code points to this device. Create one with the server’s HTTPS address."
    case unauthorized = "This device lost access. Disconnect and pair it again."
    case blocked = "A proxy in front of your server refused this device. Check the access header."
    case accessHeader = "Use letters, digits and hyphens for the header name, such as X-Access-Key. Authorization is taken."
    case conflict = "The server already has another message with this ID."
    case changed = "The connection changed. Check your message before you send it again."
    case rejected = "The server rejected the message."
    case tooLong = "This message is too long. Shorten it."
    case unavailable = "Can’t reach the chat server."
    case outdated = "Your server needs an update. This app works with v0.1.0-beta.15 or later."
    case response = "The server sent something unexpected. Check its address."
    case keychain = "Can’t access the Main Chat connection in Keychain."
    case memoryChanged = "Memory changed on another device. Reopen this note."
    case memoryFull = "Memory is full. Shorten this note or remove another one."
    case memoryDuplicate = "This note is already saved."
    case invalidMemory = "Enter a note of up to 1,024 bytes."

    case promptChanged = "This was already decided or it changed. See what it says now."
    case promptGone = "This expired or was settled a while ago."
    case promptLost = "No answer from the server. Your decision may have worked. Checking again never runs it twice."

    case workConflict = "This changed, or it already exists. Check the latest version."
    case workBusy = "Finish or cancel what’s open in this topic first."
    case invalidWork = "Check the title, status or response and try again."

    static func operationIssue(_ code: String?) -> ChatError? {
        switch code {
        case "prompt_changed": .promptChanged
        case "prompt_gone": .promptGone
        case "work_changed": .workConflict
        case "work_busy": .workBusy
        case "invalid_work": .invalidWork
        case "memory_changed": .memoryChanged
        case "memory_full": .memoryFull
        case "memory_duplicate": .memoryDuplicate
        case "invalid_memory": .invalidMemory
        default: nil
        }
    }

    case pending = "Can’t save the pending message on this device."

    nonisolated var errorDescription: String? { rawValue }
}
