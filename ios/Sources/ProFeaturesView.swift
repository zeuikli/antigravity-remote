import SwiftUI
import UIKit

enum ProHubTab: String, CaseIterable, Identifiable {
    case pty = "終端機"
    case computer = "Mac 畫面"
    case fleet = "多機艦隊"
    case enginesAudit = "引擎・稽核"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .pty: return "terminal.fill"
        case .computer: return "desktopcomputer"
        case .fleet: return "server.rack"
        case .enginesAudit: return "cpu.fill"
        }
    }
}

/// Pro Control Center inspired by openab, openab-computer, studio, openab-sb & openab-pty.
/// Gives Antigravity Remote native PTY shell, Mac screen peek + Observe/Owner safety profile,
/// multi-machine Fleet switching, multi-CLI engine broker, and security audit trail.
struct ProFeaturesView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: ProHubTab = .pty

    // PTY State
    @State private var ptySession: PTYSession?
    @State private var ptyInput: String = ""
    @State private var ptyError: String?
    @State private var isStartingPTY = false

    // Computer State
    @State private var sysInfo: ComputerSysInfo?
    @State private var screenshotImage: UIImage?
    @State private var screenshotTimestamp: String = ""
    @State private var screenshotError: String?
    @State private var isCapturingScreen = false
    @State private var showZoomedScreen = false

    // Fleet State
    @State private var showAddHost = false
    @State private var newHostLabel = ""
    @State private var newHostURL = ""
    @State private var newHostToken = ""
    @State private var newHostCwd = ""
    @State private var hostPings: [String: Int] = [:]

    // Engines & Audit State
    @State private var engines: [CodingEngineItem] = []
    @State private var auditEntries: [AuditLogEntry] = []
    @State private var isLoadingAudit = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 4-Tab OLED Segmented Bar
                HStack(spacing: 6) {
                    ForEach(ProHubTab.allCases) { tab in
                        Button {
                            selectedTab = tab
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 14, weight: .semibold))
                                Text(tab.rawValue)
                                    .font(.caption2.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                selectedTab == tab ? AGYTheme.accentBlue.opacity(0.22) : AGYTheme.surface,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(selectedTab == tab ? AGYTheme.accentBlue : AGYTheme.border, lineWidth: 1)
                            )
                            .foregroundStyle(selectedTab == tab ? .white : AGYTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(AGYTheme.bg)

                Divider().overlay(AGYTheme.border)

                // Active Tab Content
                switch selectedTab {
                case .pty:
                    ptyTerminalTab
                case .computer:
                    computerMonitorTab
                case .fleet:
                    fleetManagerTab
                case .enginesAudit:
                    enginesAndAuditTab
                }
            }
            .background(AGYTheme.bg.ignoresSafeArea())
            .navigationTitle("Antigravity Pro 控制台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.computerProfile == "owner" ? AGYTheme.onlineGreen : .orange)
                            .frame(width: 8, height: 8)
                        Text(store.computerProfile == "owner" ? "Owner" : "Observe")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(store.computerProfile == "owner" ? AGYTheme.onlineGreen : .orange)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(AGYTheme.accentBlue)
                }
            }
            .task {
                await refreshProState()
            }
            .task(id: ptySession?.id) {
                guard let id = ptySession?.id else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    if let updated = try? await store.client.getPTY(id: id) {
                        ptySession = updated
                        if !updated.isRunning { break }
                    }
                }
            }
            .sheet(isPresented: $showZoomedScreen) {
                NavigationStack {
                    ScrollView([.horizontal, .vertical]) {
                        if let img = screenshotImage {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(minWidth: UIScreen.main.bounds.width * 1.4)
                        }
                    }
                    .background(Color.black.ignoresSafeArea())
                    .navigationTitle("Mac 螢幕預覽")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("關閉") { showZoomedScreen = false }
                        }
                    }
                }
                .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showAddHost) {
                addFleetHostSheet
            }
        }
        .preferredColorScheme(.dark)
        .presentationBackground(AGYTheme.bg)
    }

    // MARK: - Tab 1: Interactive PTY Terminal (openab-pty inspired)

    private var ptyTerminalTab: some View {
        VStack(spacing: 0) {
            // PTY Header Bar
            HStack(spacing: 10) {
                if let sess = ptySession {
                    Circle()
                        .fill(sess.isRunning ? AGYTheme.onlineGreen : .gray)
                        .frame(width: 8, height: 8)
                    Text("\(URL(fileURLWithPath: sess.cwd).lastPathComponent) · PID \(sess.pid)")
                        .font(.caption.monospaced())
                        .foregroundStyle(AGYTheme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        Task {
                            if let c = try? await store.client.cancelPTY(id: sess.id) {
                                ptySession = c
                            }
                        }
                    } label: {
                        Text("停止")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.red.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("互動式 Mac 終端機 (PTY)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AGYTheme.textSecondary)
                    Spacer()
                }
                Button {
                    Task { await startNewPTY() }
                } label: {
                    HStack(spacing: 4) {
                        if isStartingPTY {
                            ProgressView().controlSize(.mini).tint(.white)
                        } else {
                            Image(systemName: "plus.rectangle.fill")
                        }
                        Text(ptySession == nil ? "啟動 Shell" : "新視窗")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(AGYTheme.accentBlue, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AGYTheme.surface)

            if let err = ptyError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.12))
            }

            // Live Monospace Terminal Output
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let sess = ptySession {
                            Text(sess.output.isEmpty ? "zsh 已就緒，輸入下方指令即可在 Mac 執行..." : sess.output)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Color(red: 0.86, green: 0.96, blue: 0.88))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                        } else {
                            VStack(spacing: 12) {
                                Image(systemName: "terminal")
                                    .font(.system(size: 36))
                                    .foregroundStyle(AGYTheme.textSecondary)
                                Text("隨時與 Agent 共用同一台 Mac 終端機")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text("靈感來自 openab-pty：點右上角「啟動 Shell」，即可直接透過 Tailscale 在 iPhone 執行 git、xcodebuild、tail 等任何指令。")
                                    .font(.caption)
                                    .foregroundStyle(AGYTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 24)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 70)
                        }
                        Color.clear.frame(height: 1).id("pty-bottom")
                    }
                }
                .background(Color.black)
                .onChange(of: ptySession?.output) { _, _ in
                    proxy.scrollTo("pty-bottom", anchor: .bottom)
                }
            }

            // Quick Terminal Touch Keys
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ptyQuickKey("Ctrl+C", send: "\u{03}", raw: true, tint: .red)
                    ptyQuickKey("Tab", send: "\t", raw: true)
                    ptyQuickKey("Clear", send: "clear", raw: false)
                    ptyQuickKey("git status", send: "git status -sb", raw: false)
                    ptyQuickKey("ls -la", send: "ls -la", raw: false)
                    ptyQuickKey("pwd", send: "pwd", raw: false)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(AGYTheme.surface)

            // Command Input Bar
            HStack(spacing: 8) {
                Text("$")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(AGYTheme.onlineGreen)
                TextField("輸入指令（例如 git log -n 5）", text: $ptyInput)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(.white)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { sendPTYCommand() }
                Button(action: sendPTYCommand) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(ptySession?.isRunning == true ? AGYTheme.accentBlue : AGYTheme.textSecondary)
                }
                .disabled(ptySession?.isRunning != true || ptyInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AGYTheme.pill)
        }
    }

    private func ptyQuickKey(_ title: String, send: String, raw: Bool, tint: Color = .white) -> some View {
        Button {
            guard let id = ptySession?.id else { return }
            Task {
                do {
                    ptySession = try await store.client.sendPTYInput(id: id, text: send, raw: raw)
                    ptyError = nil
                } catch {
                    ptyError = error.localizedDescription
                }
            }
        } label: {
            Text(title)
                .font(.caption.monospaced().weight(.semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AGYTheme.pill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(ptySession?.isRunning != true)
    }

    private func startNewPTY() async {
        isStartingPTY = true
        ptyError = nil
        defer { isStartingPTY = false }
        do {
            ptySession = try await store.client.startPTY(cwd: store.defaultCwd)
        } catch {
            ptyError = error.localizedDescription
        }
    }

    private func sendPTYCommand() {
        let cmd = ptyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty, let id = ptySession?.id else { return }
        ptyInput = ""
        Task {
            do {
                ptySession = try await store.client.sendPTYInput(id: id, text: cmd, raw: false)
                ptyError = nil
            } catch {
                ptyError = error.localizedDescription
            }
        }
    }

    // MARK: - Tab 2: Mac Screen Peek & Observe/Owner Safety Profile (openab-computer inspired)

    private var computerMonitorTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Observe vs Owner Safety Switch
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "shield.lefthalf.filled")
                            .foregroundStyle(store.computerProfile == "owner" ? AGYTheme.onlineGreen : .orange)
                        Text("安全權限模式（Observe / Owner）")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    Text(store.computerProfile == "owner"
                         ? "Owner 模式：允許遠端終端機 (PTY)、快捷動作與視窗控制。"
                         : "Observe 唯讀模式：僅允許查看螢幕與系統狀態，自動封鎖 PTY 與遠端指令執行。")
                        .font(.caption)
                        .foregroundStyle(AGYTheme.textSecondary)

                    HStack(spacing: 10) {
                        profileButton(title: "Observe（唯讀監看）", value: "observe", tint: .orange)
                        profileButton(title: "Owner（完整控制）", value: "owner", tint: AGYTheme.onlineGreen)
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))

                // Live Mac Screen Peek
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Mac 即時螢幕預覽", systemImage: "display")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await captureMacScreen() }
                        } label: {
                            HStack(spacing: 4) {
                                if isCapturingScreen {
                                    ProgressView().controlSize(.mini).tint(.white)
                                } else {
                                    Image(systemName: "camera.viewfinder")
                                }
                                Text("擷取畫面")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(AGYTheme.accentBlue, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    if let img = screenshotImage {
                        Button {
                            showZoomedScreen = true
                        } label: {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        Text("點擊圖片可放大檢視 · \(screenshotTimestamp)")
                            .font(.caption2)
                            .foregroundStyle(AGYTheme.textSecondary)
                    } else if let err = screenshotError {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else {
                        Text("點「擷取畫面」即可透過 Tailscale 安全查看 Mac 目前桌面狀態（需 Mac 系統已允許螢幕錄製權限）。")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.textSecondary)
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))

                // System Telemetry Grid
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Mac 即時系統監控", systemImage: "gauge.with.dots.needle.67percent")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await refreshSysInfo() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(AGYTheme.accentBlue)
                        }
                    }

                    if let info = sysInfo {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            metricCard("CPU 負載 (1m / 5m)", value: "\(info.loadAvg1m) / \(info.loadAvg5m)", sub: "\(info.cpuCount) 核心")
                            metricCard("記憶體", value: info.memorySummary, sub: info.hostname.replacingOccurrences(of: ".local", with: ""))
                            metricCard("磁碟可用空間", value: "\(info.diskFreeGB) GB", sub: "總計 \(info.diskTotalGB) GB")
                            metricCard("電池 / 電源", value: info.battery, sub: "前景 App：\(info.frontmostApp)")
                        }
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
            }
            .padding(14)
        }
    }

    private func profileButton(title: String, value: String, tint: Color) -> some View {
        let active = store.computerProfile == value
        return Button {
            Task {
                if let res = try? await store.client.setComputerProfile(value) {
                    store.computerProfile = res.profile
                }
            }
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(active ? tint.opacity(0.22) : AGYTheme.pill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(active ? tint : AGYTheme.border, lineWidth: 1))
                .foregroundStyle(active ? tint : AGYTheme.textSecondary)
        }
        .buttonStyle(.plain)
    }

    private func metricCard(_ title: String, value: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(AGYTheme.textSecondary)
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
            Text(sub)
                .font(.caption2)
                .foregroundStyle(AGYTheme.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(AGYTheme.pill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func captureMacScreen() async {
        isCapturingScreen = true
        screenshotError = nil
        defer { isCapturingScreen = false }
        do {
            let res = try await store.client.fetchComputerScreenshot(maxWidth: 1280)
            if res.ok, let data = Data(base64Encoded: res.imageBase64), let img = UIImage(data: data) {
                screenshotImage = img
                screenshotTimestamp = AGYTimestampFormatter.relative(res.timestamp)
            } else {
                screenshotError = res.error.isEmpty ? "無法解碼截圖" : res.error
            }
        } catch {
            screenshotError = error.localizedDescription
        }
    }

    private func refreshSysInfo() async {
        if let info = try? await store.client.fetchComputerSysInfo() {
            sysInfo = info
            store.computerProfile = info.profile
        }
    }

    // MARK: - Tab 3: Multi-Machine Fleet Switcher (studio inspired)

    private var fleetManagerTab: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("多機艦隊管理（Fleet Control）")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("一鍵在多台 Mac / Linux Bridge 主機之間切換，支援 Tailscale 跨網段。")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.textSecondary)
                    }
                    Spacer()
                    Button {
                        newHostLabel = ""
                        newHostURL = "http://"
                        newHostToken = store.token
                        newHostCwd = ""
                        showAddHost = true
                    } label: {
                        Label("新增主機", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(AGYTheme.accentBlue, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                ForEach(store.fleetHosts) { host in
                    let isCurrent = BridgeClient.normalizeBaseURL(store.baseURL) == BridgeClient.normalizeBaseURL(host.baseURL)
                    HStack(spacing: 12) {
                        Circle()
                            .fill(isCurrent && store.isConnected ? AGYTheme.onlineGreen : (hostPings[host.id] != nil ? AGYTheme.onlineGreen : .gray))
                            .frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(host.label)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                if isCurrent {
                                    Text("使用中")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(AGYTheme.onlineGreen)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(AGYTheme.onlineGreen.opacity(0.16), in: Capsule())
                                }
                            }
                            Text(host.baseURL)
                                .font(.caption.monospaced())
                                .foregroundStyle(AGYTheme.textSecondary)
                                .lineLimit(1)
                            if let ms = hostPings[host.id] {
                                Text("Ping: \(ms) ms")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AGYTheme.onlineGreen)
                            }
                        }
                        Spacer()
                        if !isCurrent {
                            Button("切換") {
                                Task {
                                    await store.switchToFleetHost(host)
                                    await refreshProState()
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(AGYTheme.accentBlue, in: Capsule())
                            .buttonStyle(.plain)
                        }
                        if store.fleetHosts.count > 1 {
                            Button {
                                store.removeFleetHost(id: host.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.red.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(isCurrent ? AGYTheme.accentBlue : AGYTheme.border, lineWidth: 1)
                    )
                }

                Button {
                    Task { await pingAllFleetHosts() }
                } label: {
                    Label("測速所有艦隊主機", systemImage: "waveform.path.ecg")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AGYTheme.accentBlue)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(14)
        }
    }

    private var addFleetHostSheet: some View {
        NavigationStack {
            Form {
                Section("新增遠端 Bridge 主機") {
                    TextField("名稱（例如 Mac mini 伺服器）", text: $newHostLabel)
                    TextField("網址（例如 http://mac-mini.ts.net:8765）", text: $newHostURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("X-AGY-Token 金鑰", text: $newHostToken)
                    TextField("預設工作目錄（選填）", text: $newHostCwd)
                        .textInputAutocapitalization(.never)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AGYTheme.bg)
            .navigationTitle("新增艦隊主機")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { showAddHost = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("儲存") {
                        let host = FleetHost(
                            label: newHostLabel.isEmpty ? "Remote Mac" : newHostLabel,
                            baseURL: BridgeClient.normalizeBaseURL(newHostURL),
                            token: newHostToken.trimmingCharacters(in: .whitespacesAndNewlines),
                            defaultCwd: newHostCwd.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        store.saveFleetHost(host)
                        showAddHost = false
                    }
                    .disabled(newHostURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func pingAllFleetHosts() async {
        for host in store.fleetHosts {
            let client = BridgeClient(baseURLString: host.baseURL, token: host.token)
            let t0 = Date()
            if (try? await client.heartbeat(timeout: 3.0))?.ok == true {
                hostPings[host.id] = Int(Date().timeIntervalSince(t0) * 1000)
            } else {
                hostPings.removeValue(forKey: host.id)
            }
        }
    }

    // MARK: - Tab 4: Multi-CLI Agent Broker & Security Audit Log (openab + openab-sb inspired)

    private var enginesAndAuditTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Multi-CLI Engine Picker
                VStack(alignment: .leading, spacing: 10) {
                    Text("多引擎 CLI Broker（自動偵測 Mac 已安裝代理）")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("靈感來自 openab：除了預設的 Antigravity `agy` 外，可直接切換本機已安裝的 Claude Code / Codex / OpenCode / Gemini CLI 執行任務。")
                        .font(.caption)
                        .foregroundStyle(AGYTheme.textSecondary)

                    ForEach(engines) { eng in
                        engineRow(eng)
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))

                // Security Audit Trail (openab-sb inspired)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("安全稽核日誌 (audit.jsonl)", systemImage: "list.bullet.clipboard.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await refreshAudit() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(AGYTheme.accentBlue)
                        }
                    }

                    if auditEntries.isEmpty {
                        Text("尚無遠端執行紀錄。")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.textSecondary)
                    } else {
                        ForEach(auditEntries.prefix(30)) { item in
                            HStack(alignment: .top, spacing: 8) {
                                Circle()
                                    .fill(item.status == "ok" ? AGYTheme.onlineGreen : (item.status == "blocked" ? .orange : .red))
                                    .frame(width: 7, height: 7)
                                    .padding(.top, 5)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(item.action)
                                            .font(.caption.monospaced().weight(.semibold))
                                            .foregroundStyle(.white)
                                        Spacer()
                                        Text(AGYTimestampFormatter.relative(item.timestamp))
                                            .font(.caption2)
                                            .foregroundStyle(AGYTheme.textSecondary)
                                    }
                                    Text(item.detail)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(AGYTheme.textSecondary)
                                        .lineLimit(2)
                                }
                            }
                            .padding(.vertical, 4)
                            Divider().overlay(AGYTheme.border.opacity(0.6))
                        }
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
            }
            .padding(14)
        }
    }

    private func engineRow(_ eng: CodingEngineItem) -> some View {
        let selected = store.selectedEngine == eng.id
        let badgeColor: Color = eng.installed ? AGYTheme.onlineGreen : .gray
        let rowBg: Color = selected ? AGYTheme.accentBlue.opacity(0.14) : AGYTheme.pill
        let rowBorder: Color = selected ? AGYTheme.accentBlue : AGYTheme.border
        return Button {
            if eng.installed {
                store.selectedEngine = eng.id
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? AGYTheme.accentBlue : AGYTheme.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(eng.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(eng.installed ? .white : AGYTheme.textSecondary)
                        Text(eng.installed ? "已安裝" : "未安裝")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(badgeColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(badgeColor.opacity(0.15), in: Capsule())
                    }
                    Text(eng.installed ? eng.path : eng.description)
                        .font(.caption2.monospaced())
                        .foregroundStyle(AGYTheme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(10)
            .background(rowBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(rowBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!eng.installed)
    }

    private func refreshProState() async {
        await refreshSysInfo()
        if let engResp = try? await store.client.fetchEngines() {
            engines = engResp.engines
            store.availableEngines = engResp.engines
        }
        await refreshAudit()
        if let ptys = try? await store.client.listPTYSessions(), let running = ptys.sessions.first(where: { $0.isRunning }) {
            ptySession = running
        }
    }

    private func refreshAudit() async {
        isLoadingAudit = true
        defer { isLoadingAudit = false }
        if let res = try? await store.client.fetchAudit(limit: 50) {
            auditEntries = res.entries
        }
    }
}
