import SwiftUI

// MARK: - 1. Remote Control Instances Sheet (Screenshot 4)

struct RemoteControlInstancesSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var showManualConfig = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Header: Remote Conversations
                    HStack(spacing: 12) {
                        Image(systemName: "cloud")
                            .font(.title3)
                            .foregroundStyle(AGYTheme.textSecondary)
                        Text("Remote Conversations")
                            .font(.title3.weight(.regular))
                            .foregroundStyle(.white)
                        Spacer()
                        if store.isConnected {
                            Text("\(store.latencyMs ?? 0) ms")
                                .font(.caption.monospaced())
                                .foregroundStyle(AGYTheme.onlineGreen)
                        }
                    }
                    .padding(.top, 8)

                    Divider().overlay(AGYTheme.border)

                    // Section: Remote Control Instances
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Remote Control Instances")
                            .font(.subheadline)
                            .foregroundStyle(AGYTheme.textSecondary)

                        // Active Mac instance row
                        Button {
                            Task { await store.refreshAll() }
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(store.isConnected ? AGYTheme.onlineGreen : .orange)
                                    .frame(width: 9, height: 9)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.instanceDisplayName)
                                        .font(.body)
                                        .foregroundStyle(.white)
                                    Text(store.baseURL)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(AGYTheme.textMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if store.isConnected {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)

                        // Tailscale / LAN quick endpoints from Bridge status
                        if let st = store.status {
                            ForEach(st.ips, id: \.self) { ip in
                                let label = ip.hasPrefix("100.") ? "Tailscale IP" : "區域網路 LAN"
                                endpointRow(label: label, url: "http://\(ip):8765")
                            }
                        }
                    }

                    Divider().overlay(AGYTheme.border)

                    // Official agy remote-control controls + Guard & Keep-Awake (Claude/Codex iOS reliability)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Remote Control 保護與連線喚醒")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AGYTheme.textSecondary)
                            Spacer()
                            if store.bridgeUptimeSec > 0 {
                                Text("Bridge 運行 \(store.bridgeUptimeSec / 60)m")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AGYTheme.textMuted)
                            }
                        }

                        HStack(spacing: 10) {
                            actionPill("立即喚醒", icon: "bolt.horizontal.fill", tint: AGYTheme.onlineGreen) {
                                Task { await store.wakeAndHeartbeat() }
                            }
                            actionPill("啟動 RC", icon: "play.fill") { Task { await store.runRemoteControl("start") } }
                            actionPill("狀態", icon: "waveform") { Task { await store.runRemoteControl("status") } }
                            actionPill("停止", icon: "stop.fill", tint: AGYTheme.stopRed) {
                                Task { await store.runRemoteControl("stop") }
                            }
                        }

                        Toggle(isOn: Binding(
                            get: { store.guardState?.guardEnabled ?? false },
                            set: { val in Task { await store.toggleRemoteControlGuard(val) } }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Remote Control 斷線自動重啟保護")
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                                Text("每 30 秒檢查官方守護程式，斷線時自動重啟")
                                    .font(.caption2)
                                    .foregroundStyle(AGYTheme.textSecondary)
                            }
                        }
                        .tint(AGYTheme.onlineGreen)
                        .padding(10)
                        .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))

                        Toggle(isOn: Binding(
                            get: { store.guardState?.keepAwakeActive ?? false },
                            set: { val in Task { await store.toggleKeepAwake(val) } }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mac 防休眠保活（1 小時）")
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                                Text("執行 caffeinate 避免 Mac 進入休眠導致 Tailscale 斷線")
                                    .font(.caption2)
                                    .foregroundStyle(AGYTheme.textSecondary)
                            }
                        }
                        .tint(AGYTheme.accentBlue)
                        .padding(10)
                        .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                    }

                    // Manual Bridge URL & Token disclosure
                    DisclosureGroup("連線網址與金鑰設定", isExpanded: $showManualConfig) {
                        VStack(spacing: 10) {
                            TextField("Mac Bridge 網址", text: $store.baseURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.caption.monospaced())
                                .padding(10)
                                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                            SecureField("連線金鑰 (X-AGY-Token)", text: $store.token)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.caption.monospaced())
                                .padding(10)
                                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                            Button {
                                Task {
                                    await store.refreshAll()
                                    if store.isConnected { dismiss() }
                                }
                            } label: {
                                Text("儲存並連線")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                                    .foregroundStyle(.black)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 8)
                    }
                    .foregroundStyle(AGYTheme.textSecondary)

                    if let err = store.errorMessage {
                        Text(err).font(.caption).foregroundStyle(AGYTheme.diffDel)
                    }
                    if let msg = store.lastActionMessage {
                        Text(msg).font(.caption).foregroundStyle(AGYTheme.onlineGreen)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(AGYTheme.bg.ignoresSafeArea())
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(AGYTheme.bg)
    }

    private func endpointRow(label: String, url: String) -> some View {
        let active = BridgeClient.normalizeBaseURL(store.baseURL) == BridgeClient.normalizeBaseURL(url)
        return Button {
            store.baseURL = url
            Task { await store.refreshAll() }
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(active ? AGYTheme.onlineGreen : AGYTheme.textMuted)
                    .frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.caption.weight(.medium)).foregroundStyle(.white)
                    Text(url).font(.caption2.monospaced()).foregroundStyle(AGYTheme.textMuted)
                }
                Spacer()
                if active {
                    Image(systemName: "checkmark").font(.caption).foregroundStyle(.white)
                }
            }
            .padding(10)
            .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private func actionPill(_ title: String, icon: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AGYTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 2. Add Context Sheet (Screenshot 5)

struct AddContextSheet: View {
    let onInsert: (String) -> Void
    let onPickFiles: () -> Void
    let onPickPhotos: () -> Void
    let onPickFolder: () -> Void
    let onOpenBrowser: () -> Void
    let onOpenDrive: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Add Context")
                .font(.subheadline)
                .foregroundStyle(AGYTheme.textSecondary)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 10)

            contextRow(icon: "paperclip", title: "Files", trailing: "上傳檔案") {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { onPickFiles() }
            }
            contextRow(icon: "photo.on.rectangle", title: "Photos", trailing: "上傳圖片") {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { onPickPhotos() }
            }
            contextRow(icon: "folder", title: "Folder", trailing: "瀏覽 Mac") {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { onPickFolder() }
            }
            contextRow(icon: "at", title: "Mentions") {
                onInsert("@")
                dismiss()
            }
            contextRow(icon: "slash.circle", title: "Actions") {
                onInsert("/")
                dismiss()
            }
            contextRow(icon: "globe", title: "Browser") {
                dismiss()
                onOpenBrowser()
            }
            contextRow(icon: "externaldrive", title: "Drive", trailing: "iCloud") {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { onOpenDrive() }
            }
            Spacer()
        }
        .background(AGYTheme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.height(430)])
        .presentationDragIndicator(.visible)
        .presentationBackground(AGYTheme.bg)
    }

    private func contextRow(icon: String, title: String, trailing: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(AGYTheme.textSecondary)
                    .frame(width: 22)
                Text(title)
                    .font(.body)
                    .foregroundStyle(.white)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AGYTheme.accentBlue)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 3. Official Settings Sheet (Screenshot 3)

struct OfficialSettingsSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    enum SettingsPage: String, Identifiable {
        case general = "General"
        case application = "Application"
        case appearance = "Appearance"
        case shortcuts = "Shortcuts"
        case notifications = "Notifications"
        case models = "Models"
        case browser = "Browser"
        case feedback = "Give Feedback"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Settings")
                            .font(.subheadline)
                            .foregroundStyle(AGYTheme.textSecondary)
                            .padding(.horizontal, 20)
                            .padding(.top, 18)
                            .padding(.bottom, 10)

                        ForEach([
                            SettingsPage.general,
                            .application,
                            .appearance,
                            .shortcuts,
                            .notifications,
                            .models,
                            .browser,
                            .feedback
                        ]) { page in
                            NavigationLink(value: page) {
                                HStack {
                                    Text(page.rawValue)
                                        .font(.body)
                                        .foregroundStyle(.white)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AGYTheme.textMuted)
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 15)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().overlay(AGYTheme.border)

                // Pinned bottom profile row (Screenshot 3)
                NavigationLink(value: SettingsPage.general) {
                    HStack(spacing: 12) {
                        ProfileAvatarBadge(size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.profileName)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.white)
                            Text(store.profileEmail)
                                .font(.caption)
                                .foregroundStyle(AGYTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AGYTheme.textMuted)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .buttonStyle(.plain)
            }
            .background(AGYTheme.bg.ignoresSafeArea())
            .navigationDestination(for: SettingsPage.self) { page in
                SettingsDetailView(page: page)
            }
        }
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.visible)
        .presentationBackground(AGYTheme.bg)
    }
}

private struct SettingsDetailView: View {
    let page: OfficialSettingsSheet.SettingsPage
    @EnvironmentObject private var store: AppStore
    @AppStorage("agy.webPortalURL") private var webPortalURL: String = "https://antigravity.google.com"
    @AppStorage("agy.webDesktopUA") private var webDesktopUA: Bool = false
    @State private var openFolderPath = ""

    var body: some View {
        Form {
            switch page {
            case .general:
                Section("Mac Remote Bridge") {
                    TextField("Bridge 網址", text: $store.baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("連線金鑰 (Token)", text: $store.token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("預設工作區路徑", text: $store.defaultCwd)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("測試連線並同步") { Task { await store.refreshAll() } }
                }
                Section("帳號顯示") {
                    TextField("名稱", text: $store.profileName)
                    TextField("Email", text: $store.profileEmail)
                        .textInputAutocapitalization(.never)
                }

            case .application:
                Section("Antigravity Desktop 遠端控制") {
                    Button {
                        Task { await store.runDesktop("focus") }
                    } label: {
                        Label("喚起 Mac 上的 Antigravity Desktop", systemImage: "macwindow")
                    }
                    HStack {
                        TextField("要開啟的資料夾路徑", text: $openFolderPath)
                            .textInputAutocapitalization(.never)
                        Button("開啟") {
                            let target = openFolderPath.isEmpty ? store.defaultCwd : openFolderPath
                            Task { await store.runDesktop("open_workspace", path: target) }
                        }
                    }
                }
                Section("Mac Bridge 狀態") {
                    LabeledContent("主機", value: store.instanceDisplayName)
                    LabeledContent("連線狀態", value: store.isConnected ? "已連線" : "未連線")
                    if let ms = store.latencyMs {
                        LabeledContent("延遲", value: "\(ms) ms")
                    }
                    LabeledContent("agy CLI", value: store.status?.agyBinary ?? "未偵測")
                }

            case .appearance:
                Section("介面模式") {
                    Picker("顯示模式", selection: $store.interfaceModeRaw) {
                        ForEach(AGYInterfaceMode.allCases) { m in
                            Text(m.rawValue).tag(m.rawValue)
                        }
                    }
                    .pickerStyle(.inline)
                }
                Section("配色") {
                    LabeledContent("主題", value: "Antigravity Official Pure Black (#000000)")
                }

            case .shortcuts:
                Section("官方 Slash Commands") {
                    ForEach(store.slashCommands) { cmd in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(cmd.command).font(.subheadline.monospaced().bold())
                                Spacer()
                                Text(cmd.category).font(.caption2).foregroundStyle(.secondary)
                            }
                            Text(cmd.description).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

            case .notifications:
                Section("狀態更新") {
                    LabeledContent("背景同步", value: "透過 Tailscale / LAN 即時輪詢")
                    LabeledContent("進行中對話", value: "\(store.conversations.filter(\.isRunning).count) 個")
                    LabeledContent("佇列訊息", value: "\(store.queuedMessages.count) 則")
                }

            case .models:
                Section("模型與推理強度") {
                    Picker("預設模型", selection: $store.selectedModel) {
                        ForEach(AppStore.modelDisplayOptions, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("思考強度 (Effort)", selection: $store.selectedEffort) {
                        ForEach(AppStore.effortDisplayOptions, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("權限核准模式", selection: $store.selectedMode) {
                        Text("accept-edits").tag("accept-edits")
                        Text("plan").tag("plan")
                        Text("auto").tag("auto")
                        Text("yolo").tag("yolo")
                    }
                    Toggle("CLI Sandbox 沙盒保護", isOn: $store.remoteSandboxEnabled)
                        .onChange(of: store.remoteSandboxEnabled) { _, val in
                            Task { _ = try? await store.client.saveSettings(["sandbox": val]) }
                        }
                }

            case .browser:
                Section("內建官方網頁版 (WKWebView)") {
                    TextField("預設網址", text: $webPortalURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("使用桌面版 User-Agent", isOn: $webDesktopUA)
                    Button("切換至官方網頁版") {
                        store.interfaceMode = .web
                    }
                }

            case .feedback:
                Section("診斷資訊") {
                    LabeledContent("Bridge 網址", value: store.baseURL)
                    LabeledContent("對話總數", value: "\(store.conversations.count)")
                    LabeledContent("CLI 工作階段", value: "\(store.sessions.count)")
                    if let err = store.errorMessage {
                        Text("最近錯誤：\(err)").foregroundStyle(AGYTheme.diffDel)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AGYTheme.bg.ignoresSafeArea())
        .navigationTitle(page.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 4. Plugins / Skills / MCP Sheet (Screenshot 1 "Plugins" row)

struct PluginsManagerSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("分類", selection: $tab) {
                    Text("Skills").tag(0)
                    Text("Plugins").tag(1)
                    Text("MCP").tag(2)
                    Text("Slash").tag(3)
                }
                .pickerStyle(.segmented)
                .padding()

                List {
                    if tab == 0 {
                        ForEach(store.customizations?.skills ?? []) { sk in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(sk.name).font(.headline).foregroundStyle(.white)
                                    Spacer()
                                    Text(sk.scope).font(.caption2).foregroundStyle(AGYTheme.textSecondary)
                                }
                                if !sk.description.isEmpty {
                                    Text(sk.description).font(.caption).foregroundStyle(AGYTheme.textSecondary)
                                }
                            }
                            .listRowBackground(AGYTheme.surface)
                        }
                    } else if tab == 1 {
                        ForEach(store.customizations?.plugins ?? []) { pl in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pl.name).font(.headline).foregroundStyle(.white)
                                Text(pl.path).font(.caption2.monospaced()).foregroundStyle(AGYTheme.textMuted)
                            }
                            .listRowBackground(AGYTheme.surface)
                        }
                    } else if tab == 2 {
                        let servers = store.customizations?.mcpServers ?? []
                        ForEach(servers) { mcp in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mcp.name).font(.headline).foregroundStyle(.white)
                                    Text(mcp.source).font(.caption2).foregroundStyle(AGYTheme.textMuted)
                                }
                                Spacer()
                                Text(mcp.command).font(.caption2.monospaced()).foregroundStyle(AGYTheme.textSecondary).lineLimit(1)
                            }
                            .listRowBackground(AGYTheme.surface)
                        }
                    } else {
                        ForEach(store.slashCommands) { cmd in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cmd.command).font(.headline.monospaced()).foregroundStyle(.white)
                                Text(cmd.description).font(.caption).foregroundStyle(AGYTheme.textSecondary)
                            }
                            .listRowBackground(AGYTheme.surface)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .background(AGYTheme.bg.ignoresSafeArea())
            .navigationTitle("Plugins & Skills")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.visible)
        .presentationBackground(AGYTheme.bg)
    }
}

// MARK: - 5. Files Changed / Artifacts Review Sheet (Screenshot 2 "Review")

struct FilesReviewSheet: View {
    let artifacts: [ArtifactItem]
    let gitDiff: BridgeClient.GitDiffResponse?
    let conversationId: String
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var selectedFile: String?
    @State private var fileContent: String = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("檢視", selection: $tab) {
                    Text("Git Diff (\(gitDiff?.fileCount ?? 0))").tag(0)
                    Text("產物 (\(artifacts.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding()

                if tab == 0 {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if let gd = gitDiff, gd.fileCount > 0 {
                                ForEach(gd.files) { f in
                                    HStack {
                                        Text(f.path)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("+\(f.added)").font(.caption.monospaced()).foregroundStyle(AGYTheme.diffAdd)
                                        Text("-\(f.deleted)").font(.caption.monospaced()).foregroundStyle(AGYTheme.diffDel)
                                    }
                                    .padding(10)
                                    .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                                }

                                if !gd.diff.isEmpty {
                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(Array(gd.diff.components(separatedBy: "\n").prefix(250).enumerated()), id: \.offset) { _, line in
                                            Text(line)
                                                .font(.system(.caption2, design: .monospaced))
                                                .foregroundStyle(
                                                    line.hasPrefix("+") && !line.hasPrefix("+++") ? AGYTheme.diffAdd :
                                                    line.hasPrefix("-") && !line.hasPrefix("---") ? AGYTheme.diffDel :
                                                    line.hasPrefix("@@") ? AGYTheme.accentBlue :
                                                    Color.white.opacity(0.82)
                                                )
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                    .padding(10)
                                    .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                                    .textSelection(.enabled)
                                }
                            } else {
                                Text("目前工作區沒有未提交的 Git 變更")
                                    .font(.subheadline)
                                    .foregroundStyle(AGYTheme.textSecondary)
                                    .padding(.top, 24)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 20)
                    }
                } else {
                    List {
                        if artifacts.isEmpty {
                            Text("此對話尚無產物紀錄")
                                .foregroundStyle(AGYTheme.textSecondary)
                                .listRowBackground(AGYTheme.surface)
                        } else {
                            ForEach(artifacts) { item in
                                Button {
                                    selectedFile = item.name
                                    Task {
                                        if let res = try? await store.client.readArtifact(path: item.path) {
                                            fileContent = res.content
                                        }
                                    }
                                } label: {
                                    HStack {
                                        Image(systemName: "doc.text").foregroundStyle(AGYTheme.accentBlue)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.name).font(.subheadline).foregroundStyle(.white)
                                            Text("\(item.bytes) bytes").font(.caption2.monospaced()).foregroundStyle(AGYTheme.textMuted)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(AGYTheme.textMuted)
                                    }
                                }
                                .listRowBackground(AGYTheme.surface)
                            }
                        }
                        if let name = selectedFile {
                            Section(name) {
                                Text(fileContent)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.white)
                                    .textSelection(.enabled)
                                    .listRowBackground(AGYTheme.surface)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(AGYTheme.bg.ignoresSafeArea())
            .navigationTitle("Review Changes (/diff)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.visible)
        .presentationBackground(AGYTheme.bg)
    }
}

struct UsageQuotaSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var usageText = "正在查詢 agy usage 配額..."
    @State private var agentsText = ""
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("帳號配額 (agy usage)", systemImage: "gauge.with.needle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            if isLoading { ProgressView().controlSize(.small) }
                        }
                        Text(usageText)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.9))
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AGYTheme.border, lineWidth: 1))
                    }

                    if !agentsText.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("可用 Agents (agy agents)", systemImage: "person.3")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text(agentsText)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.9))
                                .textSelection(.enabled)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AGYTheme.border, lineWidth: 1))
                        }
                    }
                }
                .padding(16)
            }
            .background(AGYTheme.bg.ignoresSafeArea())
            .navigationTitle("Usage & Agents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(AGYTheme.bg)
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        if let u = try? await store.client.fetchUsage() {
            usageText = u.output.isEmpty ? "（無輸出）" : u.output
        } else {
            usageText = "無法取得配額，請確認 Mac Bridge 連線正常。"
        }
        if let a = try? await store.client.fetchAgents() {
            agentsText = a.output
        }
    }
}


// MARK: - 6. Official Model & Thinking Effort Picker Sheet (Screenshot 7 1:1)

struct ModelPickerSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var showUsageSheet = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Model")
                        .font(.subheadline)
                        .foregroundStyle(AGYTheme.textSecondary)
                        .padding(.horizontal, 20)
                        .padding(.top, 18)

                    // Official Model Rows (Screenshot 7)
                    VStack(spacing: 2) {
                        ForEach(AppStore.officialModels) { spec in
                            let selected = store.selectedModel == spec.name
                            Button {
                                store.selectedModel = spec.name
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    if spec.isClaude {
                                        Image(systemName: "sun.max.fill")
                                            .font(.system(size: 15))
                                            .foregroundStyle(Color(red: 0.85, green: 0.47, blue: 0.34))
                                            .frame(width: 20)
                                    } else if spec.isOrchestrator {
                                        Color.clear.frame(width: 20, height: 16)
                                    } else {
                                        GeminiSparkleIcon(size: 14)
                                            .frame(width: 20)
                                    }

                                    HStack(spacing: 6) {
                                        Text(spec.name)
                                            .font(.body)
                                            .foregroundStyle(.white)
                                        if let sub = spec.subtitle {
                                            Text("\(sub) \(store.selectedEffort)")
                                                .font(.subheadline)
                                                .foregroundStyle(AGYTheme.textSecondary)
                                        } else {
                                            Text(store.selectedEffort)
                                                .font(.subheadline)
                                                .foregroundStyle(AGYTheme.textSecondary)
                                        }
                                        if spec.isNew {
                                            Text("New")
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(AGYTheme.textSecondary)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(AGYTheme.elevated, in: Capsule())
                                        }
                                        Image(systemName: "info.circle")
                                            .font(.caption)
                                            .foregroundStyle(AGYTheme.textMuted)
                                    }
                                    .lineLimit(1)

                                    Spacer()

                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.white)
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(AGYTheme.textMuted)
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 14)
                                .background(selected ? AGYTheme.surface : Color.clear)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider().overlay(AGYTheme.border).padding(.horizontal, 16)

                    // Thinking Effort Selector
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Thinking Effort")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.textSecondary)
                        HStack(spacing: 8) {
                            ForEach(AppStore.effortDisplayOptions, id: \.self) { effort in
                                let active = store.selectedEffort == effort
                                Button {
                                    store.selectedEffort = effort
                                } label: {
                                    Text(effort)
                                        .font(.caption.weight(active ? .semibold : .regular))
                                        .foregroundStyle(active ? .black : .white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(active ? Color.white : AGYTheme.surface,
                                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(AGYTheme.border, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 20)

                    Divider().overlay(AGYTheme.border).padding(.horizontal, 16)

                    // View Usage row (Screenshot 7 — live agy usage + agy agents!)
                    Button { showUsageSheet = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "gauge.with.needle")
                                .font(.body)
                                .foregroundStyle(AGYTheme.textSecondary)
                                .frame(width: 20)
                            Text("View Usage & Agents")
                                .font(.body)
                                .foregroundStyle(.white)
                            Spacer()
                            Text("\(store.conversations.count) sessions")
                                .font(.caption)
                                .foregroundStyle(AGYTheme.textMuted)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(AGYTheme.textMuted)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showUsageSheet) { UsageQuotaSheet() }
                }
                .padding(.bottom, 16)
            }

            Divider().overlay(AGYTheme.border)

            // Bottom Footer (Screenshot 7)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Google AI Pro")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                    Text("Higher limits on AI Ultra")
                        .font(.caption)
                        .foregroundStyle(AGYTheme.textSecondary)
                }
                Spacer()
                Text("Upgrade to AI Ultra")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(AGYTheme.border, lineWidth: 1))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .background(AGYTheme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.fraction(0.75), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(AGYTheme.bg)
    }
}

// MARK: - 7. Attachment Thumbnail Strip (Screenshots 3, 5, 6)

struct AttachmentThumbnailStrip: View {
    @Binding var attachments: [PendingAttachment]

    var body: some View {
        if !attachments.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(attachments) { item in
                        ZStack(alignment: .topTrailing) {
                            if item.isImage, let uiImg = UIImage(data: item.data) {
                                Image(uiImage: uiImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 52, height: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(AGYTheme.border, lineWidth: 1))
                            } else {
                                VStack(spacing: 3) {
                                    Image(systemName: "doc.fill")
                                        .font(.caption)
                                        .foregroundStyle(AGYTheme.accentBlue)
                                    Text(item.filename)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                .padding(6)
                                .frame(width: 68, height: 52)
                                .background(AGYTheme.elevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AGYTheme.border, lineWidth: 1))
                            }

                            Button {
                                attachments.removeAll { $0.id == item.id }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.white, Color.black.opacity(0.85))
                            }
                            .buttonStyle(.plain)
                            .offset(x: 4, y: -4)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.bottom, 4)
            }
        }
    }
}

// MARK: - 7. Live Floating Slash Command & @ Mention Palette (above Composer)

struct ComposerSlashMentionPopup: View {
    @Binding var text: String
    let slashCommands: [SlashCommandItem]
    let onSpecialAction: (String) -> Void

    private static let mentions: [(token: String, icon: String, desc: String)] = [
        ("@file ", "doc.text", "引用工作區檔案"),
        ("@folder ", "folder", "引用整個資料夾"),
        ("@terminal ", "terminal", "附加終端機輸出"),
        ("@artifacts ", "doc.richtext", "引用對話產物"),
        ("@skills ", "sparkles", "指定技能 (Skill)"),
        ("@mcp ", "server.rack", "呼叫 MCP 伺服器工具"),
        ("@rules ", "checklist", "套用規則 (Rules)"),
        ("@conversation ", "bubble.left.and.bubble.right", "引用另一則對話"),
    ]

    private static func iconForSlash(_ cmd: String) -> String {
        switch cmd {
        case "/btw": return "text.bubble"
        case "/goal": return "timer"
        case "/compact": return "arrow.down.forward.and.arrow.up.backward"
        case "/schedule", "/automation": return "clock"
        case "/browser": return "globe"
        case "/plan": return "list.bullet.rectangle"
        case "/grill-me": return "bubble.left.and.text.bubble.right"
        case "/teamwork": return "point.3.connected.trianglepath.dotted"
        case "/learn": return "lightbulb"
        case "/boost": return "bolt"
        case "/swarm": return "ant"
        case "/feedback": return "exclamationmark.bubble"
        case "/mcp-app-development": return "wrench.and.screwdriver"
        default: return "chevron.left.forwardslash.chevron.right"
        }
    }

    private var activeSlashQuery: String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("/") else { return nil }
        if trimmed.contains(" ") { return nil }
        return trimmed.lowercased()
    }

    private var activeMentionQuery: String? {
        guard let last = text.split(separator: " ", omittingEmptySubsequences: false).last else { return nil }
        let s = String(last)
        guard s.hasPrefix("@") else { return nil }
        return s.lowercased()
    }

    var body: some View {
        if let q = activeSlashQuery {
            let matches = slashCommands.filter {
                q == "/" || $0.command.lowercased().contains(q) || $0.description.localizedCaseInsensitiveContains(q.dropFirst())
            }
            if !matches.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Slash Commands")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AGYTheme.textSecondary)
                        Spacer()
                        Text("\(matches.count) 項")
                            .font(.caption2.monospaced())
                            .foregroundStyle(AGYTheme.textMuted)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)

                    Divider().overlay(AGYTheme.borderSubtle)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(matches) { cmd in
                                Button {
                                    if cmd.command == "/model" || cmd.command == "/plugin" {
                                        text = ""
                                        onSpecialAction(cmd.command)
                                    } else {
                                        text = cmd.command + " "
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: Self.iconForSlash(cmd.command))
                                            .font(.subheadline)
                                            .foregroundStyle(AGYTheme.textSecondary)
                                            .frame(width: 20)
                                        Text(cmd.command.dropFirst())
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.white)
                                        Text(cmd.description)
                                            .font(.subheadline)
                                            .foregroundStyle(AGYTheme.textSecondary)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Divider().overlay(AGYTheme.borderSubtle)
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                }
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }
        } else if let q = activeMentionQuery {
            let matches = Self.mentions.filter { q == "@" || $0.token.lowercased().contains(q) }
            if !matches.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Mentions")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AGYTheme.textSecondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    Divider().overlay(AGYTheme.borderSubtle)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(matches, id: \.token) { item in
                                Button {
                                    if let range = text.range(of: q, options: [.backwards, .caseInsensitive]) {
                                        text.replaceSubrange(range, with: item.token)
                                    } else {
                                        text += item.token
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: item.icon)
                                            .font(.caption)
                                            .foregroundStyle(AGYTheme.accentBlue)
                                            .frame(width: 18)
                                        Text(item.token.trimmingCharacters(in: .whitespaces))
                                            .font(.subheadline.monospaced().weight(.medium))
                                            .foregroundStyle(.white)
                                        Text(item.desc)
                                            .font(.caption)
                                            .foregroundStyle(AGYTheme.textSecondary)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 190)
                }
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }
        }
    }
}


// MARK: - 8. Interactive Mac Folder & iCloud Drive Picker Sheet

struct MacFolderPickerSheet: View {
    let initialPath: String
    let title: String
    let onSelect: (String, Bool) -> Void // (path, isDir)
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var currentPath: String = ""
    @State private var parentPath: String = ""
    @State private var entries: [FSEntry] = []
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    if !parentPath.isEmpty {
                        Button {
                            Task { await load(parentPath) }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.caption.weight(.bold))
                                .padding(7)
                                .background(AGYTheme.elevated, in: Circle())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(currentPath.isEmpty ? initialPath : currentPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(AGYTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                    Spacer()
                    Button("引用此資料夾") {
                        onSelect(currentPath.isEmpty ? initialPath : currentPath, true)
                        dismiss()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AGYTheme.accentBlue)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(AGYTheme.surface)

                Divider().overlay(AGYTheme.borderSubtle)

                if isLoading {
                    ProgressView().padding(.top, 40)
                    Spacer()
                } else {
                    List {
                        ForEach(entries) { item in
                            Button {
                                if item.isDir {
                                    Task { await load(item.path) }
                                } else {
                                    onSelect(item.path, false)
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: item.isDir ? "folder.fill" : "doc.text")
                                        .foregroundStyle(item.isDir ? AGYTheme.accentBlue : AGYTheme.textSecondary)
                                    Text(item.name)
                                        .font(.subheadline)
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    if item.isDir {
                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                            .foregroundStyle(AGYTheme.textMuted)
                                    } else {
                                        Text("\(item.bytes)B")
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(AGYTheme.textMuted)
                                    }
                                }
                            }
                            .listRowBackground(AGYTheme.bg)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(AGYTheme.bg.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("設為工作區") {
                        let p = currentPath.isEmpty ? initialPath : currentPath
                        if !p.isEmpty { store.defaultCwd = p }
                        dismiss()
                    }
                    .font(.caption)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("關閉") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(AGYTheme.bg)
        .task { await load(initialPath) }
    }

    private func load(_ path: String) async {
        isLoading = true
        defer { isLoading = false }
        if let res = try? await store.client.listDirectory(path: path) {
            currentPath = res.path
            parentPath = res.parent
            entries = res.items
        }
    }
}
