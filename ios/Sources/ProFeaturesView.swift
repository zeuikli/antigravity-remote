import SwiftUI
import UIKit

enum ProHubTab: String, CaseIterable, Identifiable {
    case pty = "終端機"
    case computer = "Mac 畫面"
    case fleet = "切換電腦"
    case enginesAudit = "引擎與紀錄"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .pty: return "terminal"
        case .computer: return "macwindow"
        case .fleet: return "laptopcomputer"
        case .enginesAudit: return "sparkles"
        }
    }
}

/// Antigravity Desktop-styled companion toolbox with plain ELI5 copy:
/// Interactive Mac Terminal, Live Mac Screen & Health, Multi-Mac Switcher, and Engine & Activity Log.
struct ProFeaturesView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: ProHubTab = .pty

    // Terminal State
    @State private var ptySession: PTYSession?
    @State private var ptyInput: String = ""
    @State private var ptyError: String?
    @State private var isStartingPTY = false

    // Mac Screen & Health State
    @State private var sysInfo: ComputerSysInfo?
    @State private var screenshotImage: UIImage?
    @State private var screenshotTimestamp: String = ""
    @State private var screenshotError: String?
    @State private var isCapturingScreen = false
    @State private var showZoomedScreen = false

    // Multi-Mac Switcher State
    @State private var showAddHost = false
    @State private var newHostLabel = ""
    @State private var newHostURL = ""
    @State private var newHostToken = ""
    @State private var newHostCwd = ""
    @State private var hostPings: [String: Int] = [:]

    // Engines & Activity Log State
    @State private var engines: [CodingEngineItem] = []
    @State private var auditEntries: [AuditLogEntry] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Antigravity Desktop minimalist 4-tab bar
                HStack(spacing: 6) {
                    ForEach(ProHubTab.allCases) { tab in
                        let active = selectedTab == tab
                        Button {
                            selectedTab = tab
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 14, weight: .medium))
                                Text(tab.rawValue)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                active ? AGYTheme.pill : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(active ? AGYTheme.border : AGYTheme.borderSubtle, lineWidth: 1)
                            )
                            .foregroundStyle(active ? .white : AGYTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(AGYTheme.bg)

                Divider().overlay(AGYTheme.borderSubtle)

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
            .navigationTitle("Antigravity 工具箱")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(store.computerProfile == "owner" ? AGYTheme.onlineGreen : .orange)
                            .frame(width: 7, height: 7)
                        Text(store.computerProfile == "owner" ? "可操作" : "唯讀")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(store.computerProfile == "owner" ? AGYTheme.onlineGreen : .orange)
                            .lineLimit(1)
                    }
                    .fixedSize()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(.white)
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
                    .navigationTitle("Mac 桌面預覽")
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

    // MARK: - Tab 1: Mac Terminal (ELI5)

    private var ptyTerminalTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let sess = ptySession {
                    Circle()
                        .fill(sess.isRunning ? AGYTheme.onlineGreen : .gray)
                        .frame(width: 7, height: 7)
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
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.red.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("直接操作 Mac 命令列")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AGYTheme.textSecondary)
                    Spacer()
                }
                Button {
                    Task { await startNewPTY() }
                } label: {
                    HStack(spacing: 4) {
                        if isStartingPTY {
                            ProgressView().controlSize(.mini).tint(.black)
                        } else {
                            Image(systemName: "plus")
                                .font(.caption.weight(.bold))
                        }
                        Text(ptySession == nil ? "開啟終端機" : "新視窗")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white, in: Capsule())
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

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let sess = ptySession {
                            Text(sess.output.isEmpty ? "終端機已開啟，在下方輸入指令就能直接讓 Mac 執行。" : sess.output)
                                .font(.system(size: 12.5, design: .monospaced))
                                .foregroundStyle(Color(white: 0.90))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                        } else {
                            VStack(spacing: 10) {
                                Image(systemName: "terminal")
                                    .font(.system(size: 32))
                                    .foregroundStyle(AGYTheme.textSecondary)
                                Text("把 Mac 終端機放進口袋")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text("點右上角「開啟終端機」，就能像坐在 Mac 前一樣跑 git、建置或查看檔案，和 Antigravity 共用同一個專案資料夾。")
                                    .font(.caption)
                                    .foregroundStyle(AGYTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 28)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 72)
                        }
                        Color.clear.frame(height: 1).id("pty-bottom")
                    }
                }
                .background(Color.black)
                .onChange(of: ptySession?.output) { _, _ in
                    proxy.scrollTo("pty-bottom", anchor: .bottom)
                }
            }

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

            HStack(spacing: 8) {
                Text("$")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(AGYTheme.textSecondary)
                TextField("輸入指令（例如 git status）", text: $ptyInput)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(.white)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { sendPTYCommand() }
                Button(action: sendPTYCommand) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(ptySession?.isRunning == true ? .white : AGYTheme.textSecondary)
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
                .font(.caption.monospaced().weight(.medium))
                .foregroundStyle(tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AGYTheme.pill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(AGYTheme.borderSubtle, lineWidth: 1))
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

    // MARK: - Tab 2: Mac Screen & Health (ELI5)

    private var computerMonitorTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                // ELI5 Safety Lock
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "lock.shield")
                            .foregroundStyle(store.computerProfile == "owner" ? AGYTheme.onlineGreen : .orange)
                        Text("遠端安全鎖")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    Text(store.computerProfile == "owner"
                         ? "目前可以操作 Mac（開終端機、執行快捷指令）。如果只想安心看進度，隨時可以切成「只看不改」。"
                         : "已鎖定為「只看不改」：可以看螢幕和電腦狀態，所有會動到 Mac 的指令都會被自動擋下。")
                        .font(.caption)
                        .foregroundStyle(AGYTheme.textSecondary)

                    HStack(spacing: 10) {
                        profileButton(title: "只看不改（唯讀）", value: "observe", tint: .orange)
                        profileButton(title: "允許操作（完整）", value: "owner", tint: AGYTheme.onlineGreen)
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.borderSubtle, lineWidth: 1))

                // Live Mac Screen Preview
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("看一下 Mac 桌面", systemImage: "macwindow")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await captureMacScreen() }
                        } label: {
                            HStack(spacing: 4) {
                                if isCapturingScreen {
                                    ProgressView().controlSize(.mini).tint(.black)
                                } else {
                                    Image(systemName: "camera")
                                }
                                Text("拍一張")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.white, in: Capsule())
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
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AGYTheme.borderSubtle, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        Text("點圖片可放大檢視 · \(screenshotTimestamp)")
                            .font(.caption2)
                            .foregroundStyle(AGYTheme.textSecondary)
                    } else if let err = screenshotError {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("還沒授權 Mac 螢幕截圖")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text("請在 Mac 打開「系統設定 → 隱私權與安全性 → 螢幕錄製」，允許 Python / 終端機後再試一次。")
                                .font(.caption2)
                                .foregroundStyle(AGYTheme.textSecondary)
                            Text(err)
                                .font(.caption2.monospaced())
                                .foregroundStyle(AGYTheme.textSecondary.opacity(0.75))
                                .lineLimit(2)
                        }
                    } else {
                        Text("點一下「拍一張」，就能透過加密通道安全查看 Mac 螢幕現在的畫面。")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.textSecondary)
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.borderSubtle, lineWidth: 1))

                // Mac Health Cards
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Mac 電腦健康度", systemImage: "cpu")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await refreshSysInfo() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(AGYTheme.textSecondary)
                        }
                    }

                    if let info = sysInfo {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            metricCard("處理器忙碌度", value: "\(info.loadAvg1m) / \(info.loadAvg5m)", sub: "\(info.cpuCount) 核心")
                            metricCard("記憶體使用", value: info.memorySummary, sub: info.hostname.replacingOccurrences(of: ".local", with: ""))
                            metricCard("硬碟剩餘空間", value: "\(info.diskFreeGB) GB", sub: "總共 \(info.diskTotalGB) GB")
                            metricCard("電量與電源", value: info.battery, sub: "目前視窗：\(info.frontmostApp)")
                        }
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.borderSubtle, lineWidth: 1))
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
                .background(active ? tint.opacity(0.18) : AGYTheme.pill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(active ? tint : AGYTheme.borderSubtle, lineWidth: 1))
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
                screenshotError = res.error.isEmpty ? "無法讀取螢幕畫面" : res.error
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

    // MARK: - Tab 3: Switch Mac (ELI5)

    private var fleetManagerTab: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("我的電腦清單")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("家裡和公司有多台 Mac 時，在這裡點一下就能無縫切換。")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.textSecondary)
                    }
                    Spacer()
                    Button {
                        newHostLabel = ""
                        newHostURL = "http://"
                        newHostToken = ""
                        newHostCwd = ""
                        showAddHost = true
                    } label: {
                        Label("新增電腦", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                ForEach(store.fleetHosts) { host in
                    let isCurrent = BridgeClient.normalizeBaseURL(store.baseURL) == BridgeClient.normalizeBaseURL(host.baseURL)
                    HStack(spacing: 12) {
                        Circle()
                            .fill(isCurrent && store.isConnected ? AGYTheme.onlineGreen : (hostPings[host.id] != nil ? AGYTheme.onlineGreen : .gray))
                            .frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(host.label)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                if isCurrent {
                                    Text("連線中")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(AGYTheme.onlineGreen)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(AGYTheme.onlineGreen.opacity(0.15), in: Capsule())
                                }
                            }
                            Text(host.baseURL)
                                .font(.caption.monospaced())
                                .foregroundStyle(AGYTheme.textSecondary)
                                .lineLimit(1)
                            if let ms = hostPings[host.id] {
                                Text("連線速度：\(ms) ms")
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
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.white, in: Capsule())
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
                            .stroke(isCurrent ? AGYTheme.border : AGYTheme.borderSubtle, lineWidth: 1)
                    )
                }

                Button {
                    Task { await pingAllFleetHosts() }
                } label: {
                    Label("測試全部電腦連線速度", systemImage: "waveform.path.ecg")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AGYTheme.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(14)
        }
    }

    private var addFleetHostSheet: some View {
        NavigationStack {
            Form {
                Section("電腦名稱") {
                    TextField("例如：家裡的 Mac mini", text: $newHostLabel)
                }
                Section("Tailscale 連線網址") {
                    TextField("例如：http://my-mac.tailnet.ts.net:8765", text: $newHostURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("Bridge 連線金鑰（X-AGY-Token）") {
                    TextField("貼上 Mac Bridge 顯示的連線金鑰", text: $newHostToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("預設專案資料夾（可留空）") {
                    TextField("例如：/Users/you/my-project", text: $newHostCwd)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .scrollContentBackground(.hidden)
            .background(AGYTheme.bg)
            .navigationTitle("新增 Mac 電腦")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { showAddHost = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("儲存") {
                        let host = FleetHost(
                            label: newHostLabel.isEmpty ? "我的 Mac" : newHostLabel,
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

    // MARK: - Tab 4: AI Engines & Activity Log (ELI5)

    private var enginesAndAuditTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("選擇 Mac 上的 AI 引擎")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("預設使用 Google Antigravity 官方引擎；如果這台 Mac 也裝了其他 AI 助手，可以在這裡自由切換。")
                        .font(.caption)
                        .foregroundStyle(AGYTheme.textSecondary)

                    ForEach(engines) { eng in
                        engineRow(eng)
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.borderSubtle, lineWidth: 1))

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("最近遠端操作紀錄", systemImage: "clock.arrow.circlepath")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await refreshAudit() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(AGYTheme.textSecondary)
                        }
                    }

                    if auditEntries.isEmpty {
                        Text("目前還沒有任何遠端操作紀錄。")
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
                                        Text(friendlyActionTitle(item.action))
                                            .font(.caption.weight(.semibold))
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
                            Divider().overlay(AGYTheme.borderSubtle)
                        }
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.borderSubtle, lineWidth: 1))
            }
            .padding(14)
        }
    }

    private func friendlyActionTitle(_ raw: String) -> String {
        switch raw {
        case "session.start": return "發送 AI 任務"
        case "session.cancel": return "停止 AI 任務"
        case "pty.start": return "開啟 Mac 終端機"
        case "pty.input": return "執行終端機指令"
        case "pty.cancel": return "關閉 Mac 終端機"
        case "computer.screenshot": return "擷取 Mac 桌面畫面"
        case "computer.profile": return "切換遠端安全鎖"
        case "quick_action": return "執行快捷指令"
        case "desktop.action": return "操作 Mac 桌面視窗"
        case "security.blocked": return "安全鎖已攔截操作"
        default: return raw
        }
    }

    private func engineRow(_ eng: CodingEngineItem) -> some View {
        let selected = store.selectedEngine == eng.id
        let badgeColor: Color = eng.installed ? AGYTheme.onlineGreen : .gray
        let rowBg: Color = selected ? AGYTheme.pill : AGYTheme.bg
        let rowBorder: Color = selected ? Color.white.opacity(0.45) : AGYTheme.borderSubtle
        return Button {
            if eng.installed {
                store.selectedEngine = eng.id
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? .white : AGYTheme.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(eng.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(eng.installed ? .white : AGYTheme.textSecondary)
                        Text(eng.installed ? "可用" : "未安裝")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(badgeColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(badgeColor.opacity(0.14), in: Capsule())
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
        if let res = try? await store.client.fetchAudit(limit: 50) {
            auditEntries = res.entries
        }
    }
}
