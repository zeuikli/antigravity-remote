import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// Full Antigravity 2.0 Desktop-style 3-column workspace using the exact pure-black (#000000)
/// official palette:
/// - Left Sidebar: Conversations / Workspaces & Projects / Scheduled Tasks / Plugins & Skills
/// - Center Canvas: Chat Canvas with Slash commands, @ Mentions, Model & Effort selector
/// - Right Auxiliary Pane: Terminals / Artifacts & Review / Subagents & Tasks / Desktop Control
struct DesktopWorkspaceView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var hSize

    @State private var sidebarSection: DesktopSidebarSection = .conversations
    @State private var auxSection: DesktopAuxSection = .terminals
    @State private var selectedConv: AGYConversation?
    @State private var transcript: [TranscriptMessage] = []
    @State private var artifacts: [ArtifactItem] = []
    @State private var composerText = ""
    @State private var showAddContext = false
    @State private var showModelPicker = false
    @State private var mobilePane: MobileDesktopPane = .canvas
    @State private var pendingAttachments: [PendingAttachment] = []
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var showFolderPicker = false
    @State private var showDrivePicker = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []

    enum DesktopSidebarSection: String, CaseIterable, Identifiable {
        case conversations = "對話"
        case projects = "工作區"
        case schedules = "排程"
        case plugins = "Plugins"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .conversations: return "bubble.left.and.bubble.right"
            case .projects: return "folder"
            case .schedules: return "clock.badge.checkmark"
            case .plugins: return "square.grid.2x2"
            }
        }
    }

    enum DesktopAuxSection: String, CaseIterable, Identifiable {
        case terminals = "終端機"
        case artifacts = "產物"
        case subagents = "子代理"
        case desktop = "桌面控制"
        var id: String { rawValue }
    }

    enum MobileDesktopPane: String, CaseIterable {
        case sidebar = "側邊欄"
        case canvas = "工作畫布"
        case aux = "輔助窗格"
    }

    var body: some View {
        Group {
            if hSize == .regular {
                // iPad / Landscape: True 3-column Antigravity 2.0 Desktop layout
                HStack(spacing: 0) {
                    leftSidebar.frame(width: 250)
                    Divider().overlay(AGYTheme.border)
                    centerCanvas.frame(maxWidth: .infinity)
                    Divider().overlay(AGYTheme.border)
                    rightAuxPane.frame(width: 300)
                }
            } else {
                // iPhone Portrait: Instant 3-pane Desktop switcher
                VStack(spacing: 0) {
                    Picker("Desktop 視窗", selection: $mobilePane) {
                        ForEach(MobileDesktopPane.allCases, id: \.self) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(AGYTheme.bg)

                    Divider().overlay(AGYTheme.borderSubtle)

                    switch mobilePane {
                    case .sidebar: leftSidebar
                    case .canvas: centerCanvas
                    case .aux: rightAuxPane
                    }
                }
            }
        }
        .background(AGYTheme.bg.ignoresSafeArea())
        .sheet(isPresented: $showModelPicker) { ModelPickerSheet() }
        .sheet(isPresented: $showAddContext) {
            AddContextSheet(
                onInsert: { token in composerText += token },
                onPickFiles: { showFileImporter = true },
                onPickPhotos: { showPhotoPicker = true },
                onPickFolder: { showFolderPicker = true },
                onOpenBrowser: { store.interfaceMode = .web },
                onOpenDrive: { showDrivePicker = true }
            )
        }
        .sheet(isPresented: $showFolderPicker) {
            MacFolderPickerSheet(
                initialPath: store.defaultCwd.isEmpty ? "/Users/zeuik" : store.defaultCwd,
                title: "選擇 Mac 資料夾 / 檔案"
            ) { path, isDir in
                composerText += (composerText.isEmpty ? "" : " ") + (isDir ? "@folder \(path) " : "@file \(path) ")
            }
        }
        .sheet(isPresented: $showDrivePicker) {
            MacFolderPickerSheet(
                initialPath: "/Users/zeuik/Library/Mobile Documents/com~apple~CloudDocs/AntigravityRemote",
                title: "iCloud Drive / 雲端產物"
            ) { path, isDir in
                composerText += (composerText.isEmpty ? "" : " ") + (isDir ? "@folder \(path) " : "@file \(path) ")
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                for url in urls {
                    let ok = url.startAccessingSecurityScopedResource()
                    defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        let ext = url.pathExtension.lowercased()
                        let isImg = ["png", "jpg", "jpeg", "heic", "webp", "gif"].contains(ext)
                        pendingAttachments.append(PendingAttachment(filename: url.lastPathComponent, data: data, isImage: isImg))
                    }
                }
            }
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: 6,
            matching: .images
        )
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for (idx, item) in items.enumerated() {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        let name = "photo_\(Int(Date().timeIntervalSince1970))_\(idx).jpg"
                        pendingAttachments.append(PendingAttachment(filename: name, data: data, isImage: true))
                    }
                }
                selectedPhotoItems = []
            }
        }
    }

    // MARK: - Left Desktop Sidebar

    private var leftSidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(DesktopSidebarSection.allCases) { sec in
                    Button {
                        sidebarSection = sec
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: sec.icon).font(.caption)
                            Text(sec.rawValue).font(.caption2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(sidebarSection == sec ? AGYTheme.elevated : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(sidebarSection == sec ? .white : AGYTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(AGYTheme.bg)

            Divider().overlay(AGYTheme.border)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    switch sidebarSection {
                    case .conversations:
                        ForEach(store.conversations) { conv in
                            Button {
                                selectedConv = conv
                                mobilePane = .canvas
                                Task { await load(conv) }
                            } label: {
                                HStack(spacing: 8) {
                                    Text(conv.displayTitle)
                                        .font(.subheadline)
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    if conv.isRunning {
                                        RunningDotsIndicator()
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(selectedConv?.id == conv.id ? AGYTheme.elevated : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    case .projects:
                        Text("預設工作區")
                            .font(.caption.bold()).foregroundStyle(AGYTheme.textSecondary).padding(.horizontal, 8)
                        Text(store.defaultCwd.isEmpty ? "（未指定，使用 Mac 家目錄）" : store.defaultCwd)
                            .font(.caption.monospaced()).foregroundStyle(.white).padding(.horizontal, 8)
                        Button {
                            Task { await store.runDesktop("open_workspace", path: store.defaultCwd) }
                        } label: {
                            Label("在 Mac Antigravity Desktop 開啟", systemImage: "macwindow")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(AGYTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AGYTheme.border, lineWidth: 1))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                    case .schedules:
                        Text("使用 `/schedule` 建立背景定時排程或一次性計時任務")
                            .font(.caption).foregroundStyle(AGYTheme.textSecondary).padding(10)
                        Button {
                            composerText = "/schedule "
                            mobilePane = .canvas
                        } label: {
                            Text("插入 /schedule 指令")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(AGYTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                    case .plugins:
                        ForEach(store.customizations?.skills ?? []) { sk in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sk.name).font(.caption.bold()).foregroundStyle(.white)
                                Text(sk.description).font(.caption2).foregroundStyle(AGYTheme.textSecondary).lineLimit(2)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                        }
                    }
                }
                .padding(8)
            }
        }
        .background(AGYTheme.bg)
    }

    // MARK: - Center Desktop Chat Canvas

    private var centerCanvas: some View {
        VStack(spacing: 0) {
            HStack {
                Text(selectedConv?.displayTitle ?? "Antigravity Desktop 畫布")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                HStack(spacing: 5) {
                    GeminiSparkleIcon(size: 11)
                    Text("\(store.selectedModel) \(store.selectedEffort)")
                        .font(.caption2)
                        .foregroundStyle(AGYTheme.textSecondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(AGYTheme.surface, in: Capsule())
                .overlay(Capsule().stroke(AGYTheme.border, lineWidth: 1))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AGYTheme.bg)

            Divider().overlay(AGYTheme.border)

            ScrollView {
                if transcript.isEmpty {
                    VStack(spacing: 12) {
                        AntigravityLogoMark(size: 32)
                        Text("Antigravity 2.0 Desktop 工作畫布")
                            .font(.headline).foregroundStyle(.white)
                        Text("支援 Slash 指令 (`/plan`, `/boost`, `/teamwork`) 與 `@` 提及檔案、終端機與 MCP 工具")
                            .font(.caption).foregroundStyle(AGYTheme.textSecondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                    .padding(.horizontal, 24)
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(transcript) { m in
                            if m.role == "user" {
                                HStack {
                                    Spacer(minLength: 48)
                                    Text(m.content)
                                        .font(.callout)
                                        .foregroundStyle(.white)
                                        .textSelection(.enabled)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(AGYTheme.elevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                }
                            } else {
                                MarkdownMessageView(text: m.content) { codeSnippet in
                                    composerText += (composerText.isEmpty ? "" : "\n") + "```\n\(codeSnippet)\n```\n"
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }

            // Pure-black Official Composer + Live Slash / @ Popup
            ComposerSlashMentionPopup(
                text: $composerText,
                slashCommands: store.slashCommands
            ) { cmd in
                if cmd == "/model" { showModelPicker = true }
                else if cmd == "/plugin" { sidebarSection = .plugins; mobilePane = .sidebar }
            }

            VStack(spacing: 10) {
                AttachmentThumbnailStrip(attachments: $pendingAttachments)

                TextField("Ask anything, @ to mention, / for actions", text: $composerText, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.subheadline)
                    .foregroundStyle(.white)

                HStack(spacing: 12) {
                    Button { showAddContext = true } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.medium))
                            .foregroundStyle(AGYTheme.textSecondary)
                    }
                    .buttonStyle(.plain)

                    Button { showModelPicker = true } label: {
                        HStack(spacing: 5) {
                            GeminiSparkleIcon(size: 12)
                            Text(store.selectedModel).font(.caption).foregroundStyle(.white)
                            Text(store.selectedEffort).font(.caption).foregroundStyle(AGYTheme.textSecondary)
                            Image(systemName: "chevron.down").font(.caption2).foregroundStyle(AGYTheme.textMuted)
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        composerText = composerText.hasPrefix("/") ? "" : "/"
                    } label: {
                        Text("/")
                            .font(.caption.monospaced().weight(.bold))
                            .foregroundStyle(composerText.hasPrefix("/") ? .white : AGYTheme.textSecondary)
                            .frame(width: 24, height: 24)
                            .background(composerText.hasPrefix("/") ? AGYTheme.elevated : Color.clear, in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button { sendDesktopPrompt() } label: {
                        Image(systemName: "arrow.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(composerText.isEmpty ? AGYTheme.textMuted : .white)
                            .frame(width: 30, height: 30)
                            .background(AGYTheme.elevated, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(14)
            .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .background(AGYTheme.bg)
    }

    // MARK: - Right Desktop Auxiliary Pane

    private var rightAuxPane: some View {
        VStack(spacing: 0) {
            Picker("輔助窗格", selection: $auxSection) {
                ForEach(DesktopAuxSection.allCases) { sec in
                    Text(sec.rawValue).tag(sec)
                }
            }
            .pickerStyle(.segmented)
            .padding(8)
            .background(AGYTheme.bg)

            Divider().overlay(AGYTheme.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch auxSection {
                    case .terminals:
                        if store.sessions.isEmpty {
                            Text("尚無進行中的終端機 / CLI 工作階段")
                                .font(.caption).foregroundStyle(AGYTheme.textSecondary).padding(8)
                        } else {
                            ForEach(store.sessions) { s in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Circle().fill(s.isRunning ? AGYTheme.onlineGreen : AGYTheme.textMuted).frame(width: 7, height: 7)
                                        Text(s.id).font(.caption.monospaced().bold()).foregroundStyle(.white)
                                        Spacer()
                                        if s.isRunning {
                                            Button("停止") {
                                                Task {
                                                    try? await store.client.cancelSession(id: s.id)
                                                    await store.refreshSessions()
                                                }
                                            }
                                            .font(.caption2)
                                            .foregroundStyle(AGYTheme.stopRed)
                                        }
                                    }
                                    Text(s.command.joined(separator: " "))
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(AGYTheme.textSecondary)
                                        .lineLimit(2)
                                    if !s.output.isEmpty {
                                        Text(String(s.output.suffix(400)))
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(AGYTheme.onlineGreen)
                                            .lineLimit(6)
                                    }
                                }
                                .padding(10)
                                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AGYTheme.border, lineWidth: 1))
                            }
                        }
                    case .artifacts:
                        if artifacts.isEmpty {
                            Text("請先選擇左側對話以檢視產物檔案")
                                .font(.caption).foregroundStyle(AGYTheme.textSecondary).padding(8)
                        } else {
                            ForEach(artifacts) { item in
                                HStack {
                                    Image(systemName: "doc.text").foregroundStyle(AGYTheme.accentBlue)
                                    Text(item.name).font(.caption).foregroundStyle(.white).lineLimit(1)
                                    Spacer()
                                    Text("\(item.bytes)B").font(.caption2.monospaced()).foregroundStyle(AGYTheme.textMuted)
                                }
                                .padding(10)
                                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AGYTheme.border, lineWidth: 1))
                            }
                        }
                    case .subagents:
                        Text("活躍子代理與背景任務")
                            .font(.caption.bold()).foregroundStyle(AGYTheme.textSecondary)
                        Text("進行中對話：\(store.conversations.filter(\.isRunning).count) 個")
                            .font(.caption).foregroundStyle(.white)
                        Text("進行中終端機：\(store.sessions.filter(\.isRunning).count) 個")
                            .font(.caption).foregroundStyle(.white)
                    case .desktop:
                        Button {
                            Task { await store.runDesktop("focus") }
                        } label: {
                            Label("喚起 Mac Antigravity Desktop", systemImage: "macwindow")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(AGYTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await store.runRemoteControl("start") }
                        } label: {
                            Label("啟動官方 Remote Control", systemImage: "antenna.radiowaves.left.and.right")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AGYTheme.border, lineWidth: 1))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await store.runRemoteControl("status") }
                        } label: {
                            Label("檢查 Remote Control 狀態", systemImage: "waveform")
                                .font(.caption)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AGYTheme.border, lineWidth: 1))
                                .foregroundStyle(AGYTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }
        }
        .background(AGYTheme.bg)
    }

    private func load(_ conv: AGYConversation) async {
        if let tr = try? await store.client.transcript(conversationId: conv.id) {
            transcript = tr.messages
        }
        if let arts = try? await store.client.artifacts(conversationId: conv.id) {
            artifacts = arts.artifacts
        }
    }

    private func sendDesktopPrompt() {
        let prompt = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        composerText = ""
        transcript.append(TranscriptMessage(role: "user", content: prompt, timestamp: "just now"))
        Task {
            if let conv = selectedConv {
                var cfg = CLILaunchConfig()
                cfg.prompt = prompt
                cfg.cwd = store.defaultCwd
                cfg.model = store.cliModelFlag
                cfg.effort = store.selectedEffort.lowercased()
                cfg.mode = store.selectedMode
                cfg.conversationId = conv.id
                _ = await store.startCLISession(cfg)
                await load(conv)
            } else {
                _ = try? await store.client.createConversation(
                    title: String(prompt.prefix(32)),
                    model: store.cliModelFlag,
                    tags: [],
                    prompt: prompt,
                    cwd: store.defaultCwd
                )
                await store.refreshAll()
            }
        }
    }
}
