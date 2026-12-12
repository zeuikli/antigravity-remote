import Foundation
import Network

enum BridgeClientError: LocalizedError {
    case invalidURL(String)
    case httpError(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let s): return "無效的伺服器網址：\(s)"
        case .httpError(let code, let msg): return "伺服器錯誤 (\(code))：\(msg)"
        }
    }
}

struct BridgeClient {
    let baseURLString: String
    let token: String

    static func normalizeBaseURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.isEmpty && !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "http://" + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    func makeRequest(path: String, method: String = "GET", body: [String: Any]? = nil) throws -> URLRequest {
        let norm = Self.normalizeBaseURL(baseURLString)
        guard let url = URL(string: norm + path) else {
            throw BridgeClientError.invalidURL(norm + path)
        }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !token.isEmpty {
            req.setValue(token, forHTTPHeaderField: "X-AGY-Token")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    private func perform<T: Decodable>(_ req: URLRequest) async throws -> T {
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw BridgeClientError.httpError(-1, "非預期網路回應")
        }
        if !(200...299).contains(http.statusCode) {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
                ?? String(data: data, encoding: .utf8) ?? "Unknown error"
            throw BridgeClientError.httpError(http.statusCode, msg)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func health() async throws -> BridgeHealth {
        try await perform(try makeRequest(path: "/health"))
    }

    func status() async throws -> BridgeStatus {
        try await perform(try makeRequest(path: "/api/status"))
    }

    func listConversations(includeArchived: Bool = false) async throws -> ConversationsResponse {
        try await perform(try makeRequest(path: "/api/conversations?includeArchived=\(includeArchived)"))
    }

    func createConversation(title: String, model: String, tags: [String], prompt: String, cwd: String) async throws -> [String: Any] {
        var body: [String: Any] = ["model": model]
        if !title.isEmpty { body["title"] = title }
        if !tags.isEmpty { body["tags"] = tags }
        if !prompt.isEmpty { body["prompt"] = prompt }
        if !cwd.isEmpty { body["cwd"] = cwd }
        let req = try makeRequest(path: "/api/conversations/create", method: "POST", body: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "Create failed"
            throw BridgeClientError.httpError((resp as? HTTPURLResponse)?.statusCode ?? -1, msg)
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    func updateConversation(id: String, annotations: [String: Any]) async throws {
        let req = try makeRequest(path: "/api/conversations/update", method: "POST", body: [
            "conversationId": id,
            "annotations": annotations,
        ])
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw BridgeClientError.httpError((resp as? HTTPURLResponse)?.statusCode ?? -1, String(data: data, encoding: .utf8) ?? "")
        }
    }

    func deleteConversation(id: String) async throws {
        let req = try makeRequest(path: "/api/conversations/delete", method: "POST", body: ["conversationId": id])
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw BridgeClientError.httpError((resp as? HTTPURLResponse)?.statusCode ?? -1, String(data: data, encoding: .utf8) ?? "")
        }
    }

    func transcript(conversationId: String) async throws -> TranscriptResponse {
        try await perform(try makeRequest(path: "/api/conversations/\(conversationId)/transcript"))
    }

    func artifacts(conversationId: String) async throws -> ArtifactsResponse {
        try await perform(try makeRequest(path: "/api/conversations/\(conversationId)/artifacts"))
    }

    func readArtifact(path: String) async throws -> ArtifactContentResponse {
        let q = path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? path
        return try await perform(try makeRequest(path: "/api/artifact?path=\(q)"))
    }

    func listSessions() async throws -> SessionsResponse {
        try await perform(try makeRequest(path: "/api/sessions"))
    }

    func startSession(_ config: CLILaunchConfig) async throws -> CLISession {
        try await perform(try makeRequest(path: "/api/sessions/start", method: "POST", body: config.toPayload()))
    }

    func getSession(id: String) async throws -> CLISession {
        try await perform(try makeRequest(path: "/api/sessions/\(id)"))
    }

    func sendInput(sessionId: String, text: String) async throws -> CLISession {
        try await perform(try makeRequest(path: "/api/sessions/\(sessionId)/input", method: "POST", body: ["text": text]))
    }

    func cancelSession(id: String) async throws -> CLISession {
        try await perform(try makeRequest(path: "/api/sessions/\(id)/cancel", method: "POST", body: [:]))
    }

    func remoteControl(action: String) async throws -> ActionResult {
        try await perform(try makeRequest(path: "/api/remote-control", method: "POST", body: ["action": action]))
    }

    func desktopAction(action: String, path: String? = nil) async throws -> ActionResult {
        var body: [String: Any] = ["action": action]
        if let path, !path.isEmpty { body["path"] = path }
        return try await perform(try makeRequest(path: "/api/desktop", method: "POST", body: body))
    }

    func customizations() async throws -> CustomizationsResponse {
        try await perform(try makeRequest(path: "/api/customizations"))
    }

    func getSettings() async throws -> [String: Any] {
        let req = try makeRequest(path: "/api/settings")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw BridgeClientError.httpError((resp as? HTTPURLResponse)?.statusCode ?? -1, String(data: data, encoding: .utf8) ?? "")
        }
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return (obj["settings"] as? [String: Any]) ?? [:]
    }

    func saveSettings(_ patch: [String: Any]) async throws -> [String: Any] {
        let req = try makeRequest(path: "/api/settings", method: "POST", body: ["settings": patch])
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw BridgeClientError.httpError((resp as? HTTPURLResponse)?.statusCode ?? -1, String(data: data, encoding: .utf8) ?? "")
        }
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return (obj["settings"] as? [String: Any]) ?? [:]
    }

    struct UploadResult: Codable {
        let ok: Bool
        let filename: String
        let path: String
        let bytes: Int
    }

    func uploadFile(filename: String, data: Data, conversationId: String?) async throws -> UploadResult {
        var body: [String: Any] = [
            "filename": filename,
            "contentBase64": data.base64EncodedString(),
        ]
        if let cid = conversationId, !cid.isEmpty {
            body["conversationId"] = cid
        }
        let req = try makeRequest(path: "/api/upload", method: "POST", body: body)
        return try await perform(req)
    }

    struct GitDiffFile: Codable, Identifiable, Equatable {
        var id: String { path }
        let path: String
        let added: Int
        let deleted: Int
    }

    struct GitDiffResponse: Codable, Equatable {
        let cwd: String
        let fileCount: Int
        let added: Int
        let deleted: Int
        let files: [GitDiffFile]
        let diff: String
    }

    func fetchUsage() async throws -> ActionResult {
        try await perform(try makeRequest(path: "/api/usage"))
    }

    func fetchAgents() async throws -> ActionResult {
        try await perform(try makeRequest(path: "/api/agents"))
    }

    func fetchGitDiff(cwd: String) async throws -> GitDiffResponse {
        let q = cwd.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return try await perform(try makeRequest(path: "/api/git-diff?cwd=\(q)"))
    }

    func listDirectory(path: String) async throws -> FSListResponse {
        let q = path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return try await perform(try makeRequest(path: "/api/fs/list?path=\(q)"))
    }

    struct DoctorReport: Codable, Equatable {
        let ok: Bool
        let hostname: String
        let desktopInstalled: Bool
        let agyBinary: String
        let agyVersion: String
        let tailscaleConnected: Bool
        let tailscaleIP: String
        let tailscaleDNS: String
        let bridgePort: Int
        let cliInstallCmd: String
        let bridgeControlCmd: String
    }

    struct PairingInfo: Codable, Equatable {
        let preferredURL: String
        let tailscaleIP: String
        let tailscaleDNS: String
        let deepLink: String
        let hostname: String
    }

    func fetchDoctor() async throws -> DoctorReport {
        try await perform(try makeRequest(path: "/api/doctor"))
    }

    func fetchPairingInfo() async throws -> PairingInfo {
        try await perform(try makeRequest(path: "/api/pairing-info"))
    }

    func runQuickAction(_ action: String, cwd: String) async throws -> ActionResult {
        try await perform(try makeRequest(path: "/api/quick-action", method: "POST", body: [
            "action": action,
            "cwd": cwd,
        ]))
    }

    struct HeartbeatGuardState: Codable, Equatable {
        let guardEnabled: Bool
        let daemonRunning: Bool
        let restartCount: Int
        let lastCheckAt: String
        let lastRestartAt: String
        let keepAwakeActive: Bool
    }

    struct HeartbeatResponse: Codable, Equatable {
        let ok: Bool
        let uptimeSec: Int
        let serverTime: String
        let hostname: String
        let tailscaleIP: String
        let tailscaleDNS: String
        let lanIPs: [String]
        let activeSessions: Int
        let guardState: HeartbeatGuardState

        enum CodingKeys: String, CodingKey {
            case ok, uptimeSec, serverTime, hostname, tailscaleIP, tailscaleDNS, lanIPs, activeSessions
            case guardState = "guard"
        }
    }

    func heartbeat(timeout: TimeInterval = 4.0) async throws -> HeartbeatResponse {
        var req = try makeRequest(path: "/api/heartbeat")
        req.timeoutInterval = timeout
        return try await perform(req)
    }

    func setRemoteControlGuard(enabled: Bool) async throws -> HeartbeatGuardState {
        try await perform(try makeRequest(path: "/api/remote-control/guard", method: "POST", body: ["enabled": enabled]))
    }

    func setKeepAwake(enabled: Bool, seconds: Int = 3600) async throws -> HeartbeatGuardState {
        try await perform(try makeRequest(path: "/api/keep-awake", method: "POST", body: [
            "enabled": enabled,
            "seconds": seconds,
        ]))
    }

    // MARK: - OpenAB-Inspired Pro APIs (PTY, Computer, Multi-CLI Engines, Audit)

    func fetchEngines() async throws -> EnginesResponse {
        try await perform(try makeRequest(path: "/api/engines"))
    }

    func fetchAudit(limit: Int = 80) async throws -> AuditLogResponse {
        try await perform(try makeRequest(path: "/api/audit?limit=\(limit)"))
    }

    func fetchComputerProfile() async throws -> ComputerProfileState {
        try await perform(try makeRequest(path: "/api/computer/profile"))
    }

    func setComputerProfile(_ profile: String) async throws -> ComputerProfileState {
        try await perform(try makeRequest(path: "/api/computer/profile", method: "POST", body: ["profile": profile]))
    }

    func fetchComputerSysInfo() async throws -> ComputerSysInfo {
        try await perform(try makeRequest(path: "/api/computer/sysinfo"))
    }

    func fetchComputerScreenshot(maxWidth: Int = 1280) async throws -> ComputerScreenshot {
        var req = try makeRequest(path: "/api/computer/screenshot?maxWidth=\(maxWidth)")
        req.timeoutInterval = 15
        return try await perform(req)
    }

    func listPTYSessions() async throws -> PTYListResponse {
        try await perform(try makeRequest(path: "/api/pty/list"))
    }

    func startPTY(cwd: String, cols: Int = 80, rows: Int = 24) async throws -> PTYSession {
        try await perform(try makeRequest(path: "/api/pty/start", method: "POST", body: [
            "cwd": cwd,
            "cols": cols,
            "rows": rows,
        ]))
    }

    func getPTY(id: String) async throws -> PTYSession {
        try await perform(try makeRequest(path: "/api/pty/\(id)"))
    }

    func sendPTYInput(id: String, text: String, raw: Bool = false) async throws -> PTYSession {
        try await perform(try makeRequest(path: "/api/pty/\(id)/input", method: "POST", body: [
            "text": text,
            "raw": raw,
        ]))
    }

    func cancelPTY(id: String) async throws -> PTYSession {
        try await perform(try makeRequest(path: "/api/pty/\(id)/cancel", method: "POST", body: [:]))
    }
}

/// Discovers Mac Antigravity Remote Bridges advertising `_agyremote._tcp` on the local Wi-Fi network.
final class BonjourBridgeBrowser: ObservableObject {
    @Published var discovered: [DiscoveredBridge] = []
    private var browser: NWBrowser?

    func start() {
        stop()
        let params = NWParameters()
        params.includePeerToPeer = true
        let b = NWBrowser(for: .bonjour(type: "_agyremote._tcp", domain: "local."), using: params)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            var found: [DiscoveredBridge] = []
            for r in results {
                if case let .service(name, _, domain, _) = r.endpoint {
                    let host = name.contains(".") ? name : "\(name).\(domain)"
                    found.append(DiscoveredBridge(id: name, name: name, host: host, port: 8765))
                }
            }
            DispatchQueue.main.async {
                self?.discovered = found
            }
        }
        b.start(queue: .main)
        browser = b
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}
