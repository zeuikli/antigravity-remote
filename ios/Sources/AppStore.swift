import Foundation
import Network
import SwiftUI

enum AGYConnectionState: Equatable {
    case connected
    case waking
    case reconnecting(Int)
    case offline

    var label: String {
        switch self {
        case .connected: return "已連線"
        case .waking: return "喚醒中..."
        case .reconnecting(let n): return "自動重連 #\(n)"
        case .offline: return "離線"
        }
    }
}

enum AGYInterfaceMode: String, CaseIterable, Identifiable {
    case native = "原生"
    case desktop = "Desktop"
    case web = "網頁版"
    var id: String { rawValue }
}

enum AGYConversationFilter: String, CaseIterable, Identifiable {
    case running = "Running"
    case all = "All"
    case pinned = "Pinned"
    case starred = "Starred"
    case archived = "Archived"
    var id: String { rawValue }
}

struct QueuedMessageItem: Identifiable, Equatable {
    let id = UUID()
    var text: String
    let createdAt = Date()
}

struct PendingAttachment: Identifiable, Equatable {
    let id = UUID()
    let filename: String
    let data: Data
    let isImage: Bool
    var uploadedPath: String?
}

struct OfficialModelSpec: Identifiable, Equatable {
    let id: String
    let name: String
    let subtitle: String?
    let isNew: Bool
    let isClaude: Bool
    let isOrchestrator: Bool
    let cliFlag: String
}

@MainActor
final class AppStore: ObservableObject {
    @AppStorage("agy.baseURL") var baseURL: String = "http://your-mac.tailnet.ts.net:8765"
    @AppStorage("agy.token") var token: String = ""
    @AppStorage("agy.defaultCwd") var defaultCwd: String = ""
    @AppStorage("agy.selectedModel") var selectedModel: String = "Gemini 4 Neon"
    @AppStorage("agy.selectedEffort") var selectedEffort: String = "Medium"
    @AppStorage("agy.selectedMode") var selectedMode: String = "accept-edits"
    @AppStorage("agy.selectedEngine") var selectedEngine: String = "agy"
    @AppStorage("agy.fleetHostsJSON") var fleetHostsJSON: String = ""
    @AppStorage("agy.interfaceMode") var interfaceModeRaw: String = AGYInterfaceMode.native.rawValue
    @AppStorage("agy.profileName") var profileName: String = "Zeuik Li"
    @AppStorage("agy.profileEmail") var profileEmail: String = "zeuik@local"
    @AppStorage("agy.cachedTailscaleDNS") var cachedTailscaleDNS: String = ""
    @AppStorage("agy.cachedTailscaleIP") var cachedTailscaleIP: String = ""
    @AppStorage("agy.cachedLanIP") var cachedLanIP: String = ""

    @Published var isConnected = false
    @Published var connectionState: AGYConnectionState = .offline
    @Published var latencyMs: Int?
    @Published var lastHeartbeatAt: Date?
    @Published var bridgeUptimeSec: Int = 0
    @Published var guardState: BridgeClient.HeartbeatGuardState?
    @Published var status: BridgeStatus?
    @Published var conversations: [AGYConversation] = []
    @Published var sessions: [CLISession] = []
    @Published var customizations: CustomizationsResponse?
    @Published var remoteSettings: [String: String] = [:]
    @Published var remoteSandboxEnabled = false
    @Published var lastActionMessage: String?
    @Published var errorMessage: String?
    @Published var isLoading = false
    @Published var queuedMessages: [QueuedMessageItem] = []
    @Published var availableEngines: [CodingEngineItem] = []
    @Published var computerProfile: String = "owner"

    static func decodeFleetHosts(_ raw: String) -> [FleetHost] {
        guard let data = raw.data(using: .utf8),
              let list = try? JSONDecoder().decode([FleetHost].self, from: data) else {
            return []
        }
        return list
    }

    static func encodeFleetHosts(_ hosts: [FleetHost]) -> String {
        guard let data = try? JSONEncoder().encode(hosts),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return str
    }

    var fleetHosts: [FleetHost] {
        var list = Self.decodeFleetHosts(fleetHostsJSON)
        if list.isEmpty && !baseURL.isEmpty {
            list = [FleetHost(id: "default-primary", label: instanceDisplayName, baseURL: baseURL, token: token, defaultCwd: defaultCwd)]
        }
        return list
    }

    func saveFleetHost(_ host: FleetHost) {
        var list = fleetHosts
        if let idx = list.firstIndex(where: { $0.id == host.id }) {
            list[idx] = host
        } else {
            list.append(host)
        }
        fleetHostsJSON = Self.encodeFleetHosts(list)
    }

    func removeFleetHost(id: String) {
        var list = fleetHosts
        list.removeAll { $0.id == id }
        fleetHostsJSON = Self.encodeFleetHosts(list)
    }

    func switchToFleetHost(_ host: FleetHost) async {
        baseURL = BridgeClient.normalizeBaseURL(host.baseURL)
        token = host.token
        if !host.defaultCwd.isEmpty {
            defaultCwd = host.defaultCwd
        }
        lastActionMessage = "已切換至主機：\(host.label)"
        await wakeAndHeartbeat()
    }

    let bonjour = BonjourBridgeBrowser()
    private var pathMonitor: NWPathMonitor?
    private var heartbeatTask: Task<Void, Never>?
    private var consecutiveFailures = 0

    /// Ordered deduplicated failover endpoints: active URL -> Tailscale MagicDNS -> Tailscale IP -> LAN IP.
    static func failoverCandidates(primary: String, tsDNS: String, tsIP: String, lanIP: String) -> [String] {
        var raw: [String] = [primary]
        if !tsDNS.isEmpty { raw.append("http://\(tsDNS):8765") }
        if !tsIP.isEmpty { raw.append("http://\(tsIP):8765") }
        if !lanIP.isEmpty { raw.append("http://\(lanIP):8765") }
        var seen = Set<String>()
        var out: [String] = []
        for item in raw {
            let norm = BridgeClient.normalizeBaseURL(item)
            if !norm.isEmpty && !seen.contains(norm) {
                seen.insert(norm)
                out.append(norm)
            }
        }
        return out
    }

    func startConnectionWatchdog() {
        // 1. Apple NWPathMonitor: instantly wake & reconnect when Wi-Fi <-> 4G/5G <-> Tailscale changes
        if pathMonitor == nil {
            let mon = NWPathMonitor()
            mon.pathUpdateHandler = { [weak self] path in
                guard path.status == .satisfied else { return }
                Task { @MainActor in
                    await self?.wakeAndHeartbeat()
                }
            }
            mon.start(queue: DispatchQueue(label: "com.zeuik.antigravity.pathmonitor"))
            pathMonitor = mon
        }
        // 2. Continuous 8-second Heartbeat loop with exponential backoff when offline
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let delaySec: UInt64 = self.isConnected ? 8 : UInt64(min(20, 3 * max(1, self.consecutiveFailures)))
                try? await Task.sleep(nanoseconds: delaySec * 1_000_000_000)
                if Task.isCancelled { break }
                if !self.token.isEmpty {
                    await self.performHeartbeat(allowFailover: true)
                }
            }
        }
    }

    func wakeOnForeground() {
        guard !token.isEmpty else { return }
        Task {
            await wakeAndHeartbeat()
        }
    }

    func wakeAndHeartbeat() async {
        guard !token.isEmpty else { return }
        if !isConnected { connectionState = .waking }
        let ok = await performHeartbeat(allowFailover: true)
        if ok {
            await refreshAll()
        }
    }

    @discardableResult
    func performHeartbeat(allowFailover: Bool) async -> Bool {
        guard !token.isEmpty else { return false }
        let candidates = allowFailover
            ? Self.failoverCandidates(primary: baseURL, tsDNS: cachedTailscaleDNS, tsIP: cachedTailscaleIP, lanIP: cachedLanIP)
            : [BridgeClient.normalizeBaseURL(baseURL)]

        for url in candidates {
            let probe = BridgeClient(baseURLString: url, token: token)
            let start = Date()
            if let hb = try? await probe.heartbeat(timeout: 3.5), hb.ok {
                let rtt = Int(Date().timeIntervalSince(start) * 1000)
                if BridgeClient.normalizeBaseURL(baseURL) != url {
                    baseURL = url
                    lastActionMessage = "已自動切換至可用端點：\(url)"
                }
                latencyMs = rtt
                lastHeartbeatAt = Date()
                bridgeUptimeSec = hb.uptimeSec
                guardState = hb.guardState
                if !hb.tailscaleDNS.isEmpty { cachedTailscaleDNS = hb.tailscaleDNS }
                if !hb.tailscaleIP.isEmpty { cachedTailscaleIP = hb.tailscaleIP }
                if let lan = hb.lanIPs.first(where: { !$0.hasPrefix("100.") && !$0.hasPrefix("127.") }) {
                    cachedLanIP = lan
                }
                consecutiveFailures = 0
                isConnected = true
                connectionState = .connected
                errorMessage = nil
                return true
            }
        }
        consecutiveFailures += 1
        isConnected = false
        latencyMs = nil
        connectionState = consecutiveFailures <= 3 ? .reconnecting(consecutiveFailures) : .offline
        return false
    }

    func toggleRemoteControlGuard(_ enabled: Bool) async {
        if let st = try? await client.setRemoteControlGuard(enabled: enabled) {
            guardState = st
            lastActionMessage = enabled ? "已開啟 Remote Control 斷線自動重啟保護" : "已關閉自動重啟保護"
        }
    }

    func toggleKeepAwake(_ enabled: Bool) async {
        if let st = try? await client.setKeepAwake(enabled: enabled, seconds: 3600) {
            guardState = st
            lastActionMessage = enabled ? "已開啟 Mac 防休眠保活（1 小時）" : "已關閉 Mac 防休眠保活"
        }
    }

    var interfaceMode: AGYInterfaceMode {
        get { AGYInterfaceMode(rawValue: interfaceModeRaw) ?? .native }
        set { interfaceModeRaw = newValue.rawValue }
    }

    var client: BridgeClient {
        BridgeClient(baseURLString: baseURL, token: token)
    }

    var instanceDisplayName: String {
        if let h = status?.hostname, !h.isEmpty {
            return h.replacingOccurrences(of: ".local", with: "")
        }
        return "zeuik-macbook-pro"
    }

    var slashCommands: [SlashCommandItem] {
        // Merge official 21+ commands with dynamically discovered Mac skills
        var list = Self.fallbackSlashCommands
        var seen = Set(list.map { $0.command.lowercased() })
        for sk in customizations?.skills ?? [] {
            let cmd = "/" + sk.name
            if !seen.contains(cmd.lowercased()) {
                seen.insert(cmd.lowercased())
                list.append(SlashCommandItem(
                    command: cmd,
                    category: "Skill",
                    description: sk.description.isEmpty ? "使用 \(sk.name) 技能" : sk.description
                ))
            }
        }
        return list
    }

    static let officialModels: [OfficialModelSpec] = [
        .init(id: "gemini-4-neon", name: "Gemini 4 Neon", subtitle: nil, isNew: true, isClaude: false, isOrchestrator: false, cliFlag: "gemini-4-neon"),
        .init(id: "gemini-4-carbon", name: "Gemini 4 Carbon", subtitle: nil, isNew: false, isClaude: false, isOrchestrator: false, cliFlag: "gemini-4-carbon"),
        .init(id: "gemini-4-hydrogen", name: "Gemini 4 Hydrogen", subtitle: nil, isNew: false, isClaude: false, isOrchestrator: false, cliFlag: "gemini-4-hydrogen"),
        .init(id: "orchestrator", name: "Orchestrator", subtitle: "Gemini 4 Neon", isNew: true, isClaude: false, isOrchestrator: true, cliFlag: "orchestrator"),
        .init(id: "claude-opus-5-5", name: "Claude Opus 5.5", subtitle: nil, isNew: false, isClaude: true, isOrchestrator: false, cliFlag: "claude-opus-5.5"),
        .init(id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5", subtitle: nil, isNew: false, isClaude: true, isOrchestrator: false, cliFlag: "claude-sonnet-5.5"),
    ]

    static let modelDisplayOptions: [String] = officialModels.map(\.name)

    static let modelDescriptions: [String: String] = [
        "Gemini 4 Neon": "旗艦全能推理與程式開發主力",
        "Gemini 4 Carbon": "高精準架構分析與複雜除錯",
        "Gemini 4 Hydrogen": "極速回應與輕量迭代任務",
        "Orchestrator": "多步驟自主編排（Gemini 4 Neon）",
        "Claude Opus 5.5": "深度程式碼審查與長上下文推理",
        "Claude Sonnet 5.5": "高速均衡的日常程式寫作模型",
    ]

    static let effortDisplayOptions: [String] = ["Low", "Medium", "High", "Max"]

    var cliModelFlag: String {
        Self.officialModels.first(where: { $0.name == selectedModel })?.cliFlag ?? "gemini-4-neon"
    }

    static let fallbackSlashCommands: [SlashCommandItem] = [
        .init(command: "/btw", category: "Session", description: "Ask a quick question without interrupting the current task"),
        .init(command: "/goal", category: "Workflow", description: "Run until the specified goal is completely finished"),
        .init(command: "/compact", category: "Session", description: "Compact the conversation now (summarize context)"),
        .init(command: "/schedule", category: "Automation", description: "Run an instruction on a recurring schedule or timer"),
        .init(command: "/browser", category: "Tools", description: "Invoke a browser agent for web tasks"),
        .init(command: "/plan", category: "Workflow", description: "Plan carefully before executing a task"),
        .init(command: "/grill-me", category: "Workflow", description: "Interview me to align on a plan"),
        .init(command: "/teamwork", category: "Workflow", description: "Invoke a team of agents to autonomously collaborate"),
        .init(command: "/learn", category: "Workflow", description: "Reflect on recent successes or corrections to persist behavior"),
        .init(command: "/boost", category: "Workflow", description: "Invoke the Boost multi-agent orchestrator for deep work"),
        .init(command: "/agy-customizations", category: "Skill", description: "Comprehensive guide and reference for Antigravity customizations"),
        .init(command: "/antigravity-guide", category: "Skill", description: "Provides a comprehensive guide for Google Antigravity"),
        .init(command: "/automation", category: "Automation", description: "Interactive guide to design and create background automations"),
        .init(command: "/generative_ui", category: "Skill", description: "How to render rich interactive HTML widgets"),
        .init(command: "/mcp-app-development", category: "Skill", description: "Build, package, and debug MCP Apps for Antigravity"),
        .init(command: "/migrate-agent-settings", category: "Skill", description: "Migrates MCP servers, skills, rules from other coding agents"),
        .init(command: "/migrate-workflows", category: "Skill", description: "Automatically migrate legacy workflows to modern skills"),
        .init(command: "/plugin", category: "Extensions", description: "How to manage and create plugins"),
        .init(command: "/run-workflow", category: "Workflow", description: "How to write and run a dynamic workflow script"),
        .init(command: "/swarm", category: "Preview", description: "(Preview & Quota Heavy) Run a swarm of agents"),
        .init(command: "/feedback", category: "System", description: "Send feedback or report a problem"),
    ]

    func filteredConversations(_ filter: AGYConversationFilter, search: String) -> [AGYConversation] {
        let base: [AGYConversation]
        switch filter {
        case .running:
            let r = conversations.filter { $0.isRunning }
            base = r.isEmpty ? conversations : r
        case .all:
            base = conversations
        case .pinned:
            base = conversations.filter { $0.isPinned }
        case .starred:
            base = conversations.filter { $0.isStarred }
        case .archived:
            base = conversations.filter { $0.isArchived }
        }
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return base }
        return base.filter { $0.displayTitle.localizedCaseInsensitiveContains(q) || $0.id.localizedCaseInsensitiveContains(q) }
    }

    func enqueueMessage(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        queuedMessages.append(QueuedMessageItem(text: t))
    }

    func removeQueuedMessage(_ id: UUID) {
        queuedMessages.removeAll { $0.id == id }
    }

    func refreshAll() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let start = Date()
        do {
            let st = try await client.status()
            latencyMs = Int(Date().timeIntervalSince(start) * 1000)
            status = st
            isConnected = true
            async let convs = client.listConversations()
            async let sess = client.listSessions()
            async let cust = client.customizations()
            async let sett = client.getSettings()
            conversations = (try? await convs)?.conversations ?? conversations
            sessions = (try? await sess)?.sessions ?? sessions
            customizations = try? await cust
            if let s = try? await sett {
                var strMap: [String: String] = [:]
                for (k, v) in s {
                    if let b = v as? Bool, k == "sandbox" { remoteSandboxEnabled = b }
                    else { strMap[k] = "\(v)" }
                }
                remoteSettings = strMap
            }
        } catch {
            isConnected = false
            latencyMs = nil
            errorMessage = error.localizedDescription
        }
    }

    func refreshSessions() async {
        do {
            sessions = try await client.listSessions().sessions
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func startCLISession(_ config: CLILaunchConfig) async -> CLISession? {
        errorMessage = nil
        do {
            let s = try await client.startSession(config)
            sessions.insert(s, at: 0)
            lastActionMessage = "已啟動工作階段 \(s.id)（PID \(s.pid)）"
            return s
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func runRemoteControl(_ action: String) async {
        errorMessage = nil
        do {
            let res = try await client.remoteControl(action: action)
            lastActionMessage = res.output.isEmpty ? "Remote Control \(action)：\(res.ok ? "成功" : "失敗")" : res.output
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func runDesktop(_ action: String, path: String? = nil) async {
        errorMessage = nil
        do {
            let res = try await client.desktopAction(action: action, path: path)
            lastActionMessage = res.output
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
