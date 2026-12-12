import Foundation

struct BridgeHealth: Codable, Equatable {
    let ok: Bool
    let service: String
    let version: String
    let hostname: String
}

struct SlashCommandItem: Codable, Identifiable, Equatable {
    var id: String { command }
    let command: String
    let category: String
    let description: String
}

struct BridgeStatus: Codable, Equatable {
    let hostname: String
    let ips: [String]
    let agyBinary: String?
    let conversationServiceConfigured: Bool
    let activeSessions: Int
    let slashCommands: [SlashCommandItem]
}

struct ConversationAnnotations: Codable, Equatable {
    var title: String?
    var pinned: Bool?
    var starred: Bool?
    var archived: Bool?
    var tags: [String]?
}

struct ConversationState: Codable, Equatable {
    let summary: String?
    let runState: String?
    let updateTime: String?
}

struct AGYConversation: Codable, Identifiable, Equatable {
    let id: String
    let annotations: ConversationAnnotations?
    let state: ConversationState?
    let source: String?

    var displayTitle: String {
        if let t = annotations?.title, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return t
        }
        if let s = state?.summary, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return s
        }
        return id
    }

    var isRunning: Bool {
        state?.runState == "RUN_STATE_RUNNING"
    }

    var isPinned: Bool { annotations?.pinned == true }
    var isStarred: Bool { annotations?.starred == true }
    var isArchived: Bool { annotations?.archived == true }
}

struct ConversationsResponse: Codable {
    let conversations: [AGYConversation]
    let fallback: Bool?
}

struct TranscriptMessage: Codable, Identifiable, Equatable {
    var id: String { "\(role)-\(timestamp)-\(content.prefix(24))" }
    let role: String
    let content: String
    let timestamp: String
}

struct LiveStepItem: Codable, Identifiable, Equatable {
    var id: String { "\(title)-\(status)" }
    let title: String
    let status: String
}

struct ConversationLiveStatus: Codable, Equatable {
    let isRunning: Bool
    let currentFocus: String
    let lastModel: String
    let totalSteps: Int
    let recentActivity: String?
    let recentTools: [String]?
}

struct FSEntry: Codable, Identifiable, Equatable {
    var id: String { path }
    let name: String
    let path: String
    let isDir: Bool
    let bytes: Int
}

struct FSListResponse: Codable, Equatable {
    let path: String
    let parent: String
    let items: [FSEntry]
}

struct TranscriptResponse: Codable {
    let conversationId: String
    let messages: [TranscriptMessage]
    let liveStatus: ConversationLiveStatus?
    let steps: [LiveStepItem]?
}

struct ArtifactItem: Codable, Identifiable, Equatable {
    var id: String { path }
    let name: String
    let path: String
    let bytes: Int
    let updatedAt: String
}

struct ArtifactsResponse: Codable {
    let conversationId: String
    let artifacts: [ArtifactItem]
}

struct ArtifactContentResponse: Codable {
    let name: String
    let content: String
}

struct CLISession: Codable, Identifiable, Equatable {
    let id: String
    let command: [String]
    let cwd: String
    let pid: Int
    let status: String
    let exitCode: Int?
    let createdAt: String
    let output: String
    let lineCount: Int

    var isRunning: Bool { status == "running" }
}

struct SessionsResponse: Codable {
    let sessions: [CLISession]
}

struct CLILaunchConfig: Equatable {
    var prompt: String = ""
    var cwd: String = ""
    var engine: String = "agy"
    var model: String = "flash"
    var effort: String = "medium"
    var mode: String = "accept-edits"
    var agent: String = ""
    var conversationId: String = ""
    var resumeLast: Bool = false
    var sandbox: Bool = false
    var dangerouslySkipPermissions: Bool = false
    var remoteControl: Bool = false
    var disableSlashCommands: Bool = false
    var outputFormat: String = "text"
    var addDirsText: String = ""

    func toPayload() -> [String: Any] {
        var dict: [String: Any] = [
            "resumeLast": resumeLast,
            "sandbox": sandbox,
            "dangerouslySkipPermissions": dangerouslySkipPermissions,
            "remoteControl": remoteControl,
            "disableSlashCommands": disableSlashCommands,
        ]
        if !engine.isEmpty && engine != "agy" { dict["engine"] = engine }
        if !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dict["prompt"] = prompt }
        if !cwd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dict["cwd"] = cwd }
        if !model.isEmpty { dict["model"] = model }
        if !effort.isEmpty { dict["effort"] = effort }
        if !mode.isEmpty { dict["mode"] = mode }
        if !agent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dict["agent"] = agent }
        if !conversationId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dict["conversationId"] = conversationId }
        if !outputFormat.isEmpty { dict["outputFormat"] = outputFormat }
        let dirs = addDirsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !dirs.isEmpty { dict["addDirs"] = dirs }
        return dict
    }

    var previewCommand: String {
        var parts = ["agy"]
        if resumeLast { parts.append("-c") }
        if !conversationId.isEmpty { parts.append("--conversation \(conversationId)") }
        if !model.isEmpty { parts.append("--model \(model)") }
        if !effort.isEmpty { parts.append("--effort \(effort)") }
        if !mode.isEmpty { parts.append("--mode \(mode)") }
        if !agent.isEmpty { parts.append("--agent \(agent)") }
        if sandbox { parts.append("--sandbox") }
        if dangerouslySkipPermissions { parts.append("--dangerously-skip-permissions") }
        if remoteControl { parts.append("--remote-control") }
        if disableSlashCommands { parts.append("--disable-slash-commands") }
        if outputFormat != "text" { parts.append("--output-format \(outputFormat)") }
        if !prompt.isEmpty { parts.append("-p \"\(prompt)\"") }
        return parts.joined(separator: " ")
    }
}

struct SkillItem: Codable, Identifiable, Equatable {
    var id: String { path }
    let name: String
    let scope: String
    let path: String
    let description: String
}

struct PluginItem: Codable, Identifiable, Equatable {
    var id: String { path }
    let name: String
    let path: String
}

struct MCPServerItem: Codable, Identifiable, Equatable {
    var id: String { "\(name)-\(source)" }
    let name: String
    let command: String
    let source: String
}

struct CustomizationsResponse: Codable {
    let skills: [SkillItem]
    let plugins: [PluginItem]
    let mcpServers: [MCPServerItem]
}

struct ActionResult: Codable {
    let ok: Bool
    let action: String?
    let exitCode: Int?
    let output: String
}

struct DiscoveredBridge: Identifiable, Equatable {
    let id: String
    let name: String
    let host: String
    let port: Int

    var baseURL: String { "http://\(host):\(port)" }
}

// MARK: - OpenAB-Inspired Pro Control Models (PTY, Computer, Multi-CLI, Audit, Fleet)

struct FleetHost: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var label: String
    var baseURL: String
    var token: String
    var defaultCwd: String = ""
}

struct CodingEngineItem: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let description: String
    let installed: Bool
    let path: String
}

struct EnginesResponse: Codable {
    let engines: [CodingEngineItem]
}

struct AuditLogEntry: Codable, Identifiable, Equatable {
    let id: String
    let timestamp: String
    let action: String
    let detail: String
    let status: String
    let client: String
}

struct AuditLogResponse: Codable {
    let entries: [AuditLogEntry]
    let path: String
}

struct ComputerProfileState: Codable, Equatable {
    let profile: String
    let canExecute: Bool
}

struct ComputerSysInfo: Codable, Equatable {
    let hostname: String
    let profile: String
    let cpuCount: Int
    let loadAvg1m: Double
    let loadAvg5m: Double
    let memorySummary: String
    let diskFreeGB: Double
    let diskTotalGB: Double
    let battery: String
    let frontmostApp: String
    let uptimeSec: Int
    let timestamp: String
}

struct ComputerScreenshot: Codable, Equatable {
    let ok: Bool
    let error: String
    let imageBase64: String
    let bytes: Int
    let timestamp: String
}

struct PTYSession: Codable, Identifiable, Equatable {
    let id: String
    let cwd: String
    let shell: String
    let pid: Int
    let status: String
    let exitCode: Int?
    let createdAt: String
    let output: String

    var isRunning: Bool { status == "running" }
}

struct PTYListResponse: Codable {
    let sessions: [PTYSession]
}
