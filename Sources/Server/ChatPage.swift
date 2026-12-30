import Foundation

struct ChatPage: Decodable {
    /// Everything open and what was settled recently. Comes with every page of history.
    var prompts: Prompts?
    var prompt: Prompt?
    var apps: AppCatalog?
    var linked: LinkedFacts?
    struct Capabilities: Decodable {
        let contract: String
        /// The kinds this server sends, each with its version. A server without it could hide that something waits.
        let prompts: [String: Int]
    }
    var capabilities: Capabilities?
    var today: DayPlan?
    struct ReplyChange: Decodable {
        var call: CallInfo?
        var steeredInto: String?
        let id: String
        let seq, rev: Int
        let state: ServerMessage.State
        let canRetry, retrying: Bool?
        var movedAt: Date?
    }
    var replyChanges: [ReplyChange]?
    var reviewParts: [PrivateReview]?
    var trace: MessageTrace?
    var evidence: ReplyEvidence?
    var part: FilePart?
    enum Mode: String, Codable { case codex }
    let chatId: String
    let messages: [ServerMessage]
    let more: Bool
    let mode: Mode
    var memory: ChatMemory?
    var topicMemory: ChatMemory?
    var workspace: ChatWorkspace?
    /// Names the content of the workspace. A server that sends it can leave out a workspace the app already has.
    var workspaceTag: String?
    struct WorkspaceUpdate: Decodable {
        let version: Int
        let connections: [ConnectorHealth]
    }
    /// Instead of the workspace, if the request named its tag.
    var workspaceUpdate: WorkspaceUpdate?
    var document: SavedDocument?
    var usage: UsageReport?
    var records: RecordList?
    var lab: DecisionLabReport?
    var activity: ActivitySnapshot?
    var work: WorkDetail?
    var pushEnabled: Bool?
}

/// The version of a page that the app can't read. An older server may lack something the app needs, and then
/// the version says what is wrong.
struct PageVersion: Decodable {
    private struct Capabilities: Decodable { let contract: String }
    private struct Page: Decodable { let capabilities: Capabilities }
    private let capabilities: Capabilities?
    /// The page in an answer over the socket.
    private let result: Page?

    static func problem(of data: Data) -> ChatError {
        guard let version = try? JSONDecoder().decode(Self.self, from: data),
              let contract = (version.capabilities ?? version.result?.capabilities)?.contract else { return .response }
        return ChatAPI.problem(contract: contract) ?? .response
    }
}
