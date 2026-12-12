import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// Root Antigravity iOS App faithfully porting the official antigravity.google.com Web UI
/// and Antigravity 2.0 Desktop Workspace in pure OLED black (#000000).
struct ContentView: View {
    @EnvironmentObject private var store: AppStore

    // Navigation & View State
    @State private var selectedConversation: AGYConversation?
    @State private var transcript: [TranscriptMessage] = []
    @State private var artifacts: [ArtifactItem] = []
    @State private var gitDiff: BridgeClient.GitDiffResponse?
    @State private var liveStatus: ConversationLiveStatus?
    @State private var liveSteps: [LiveStepItem] = []
    @State private var lastSyncTime: Date?
    @State private var convFilter: AGYConversationFilter = .running
    @State private var showSearchBar = false
    @State private var searchText = ""

    // Composer State
    @State private var composerText = ""
    @State private var isSending = false
    @State private var showQueuedExpanded = true
    @State private var copiedMessageId: String?
    @State private var likedMessages: Set<String> = []
    @State private var dislikedMessages: Set<String> = []
    @State private var showTextSelectSheet: TranscriptMessage?
    @State private var pendingAttachments: [PendingAttachment] = []
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var showFolderPicker = false
    @State private var showDrivePicker = false
    @State private var showRecentToolsExpanded = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []

    // Official Bottom Sheets (matching Screenshots 1–5)
    @State private var showRemoteInstances = false
    @State private var showSettings = false
    @State private var showPlugins = false
    @State private var showAddContext = false
    @State private var showReviewSheet = false
    @State private var showDesktopAuxSheet = false
    @State private var showModelPicker = false
    @State private var showOnboardingGuide = false
    @State private var showProHub = false

    private var isAgentBusy: Bool {
        if isSending { return true }
        // `liveStatus.isRunning` from Mac Bridge already reflects BOTH live transcript
        // activity AND any running `agy` CLI session for this conversation.
        if let ls = liveStatus {
            return ls.isRunning
        }
        return selectedConversation?.isRunning == true
    }

    var body: some View {
        VStack(spacing: 0) {
            // Mode Switcher Bar (when in Desktop or Web mode, or compact top bar in Native mode)
            if store.interfaceMode == .native {
                if let conv = selectedConversation {
                    conversationTopBar(conv)
                } else {
                    homeTopBar
                }
            } else {
                modeHeaderBar
            }

            // Main Content by Mode
            switch store.interfaceMode {
            case .native:
                if let conv = selectedConversation {
                    activeConversationView(conv)
                } else {
                    homeConversationsView
                }
            case .desktop:
                DesktopWorkspaceView()
            case .web:
                WebPortalView()
            }
        }
        .background(AGYTheme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(item: $showTextSelectSheet) { msg in
            NavigationStack {
                ScrollView {
                    Text(msg.content)
                        .font(.body)
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .background(AGYTheme.bg.ignoresSafeArea())
                .navigationTitle("自由選取文字")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("複製全部") {
                            UIPasteboard.general.string = msg.content
                            showTextSelectSheet = nil
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { showTextSelectSheet = nil }
                    }
                }
            }
            .preferredColorScheme(.dark)
            .presentationBackground(AGYTheme.bg)
        }
        .sheet(isPresented: $showRemoteInstances) { RemoteControlInstancesSheet() }
        .sheet(isPresented: $showSettings) { OfficialSettingsSheet() }
        .sheet(isPresented: $showPlugins) { PluginsManagerSheet() }
        .sheet(isPresented: $showModelPicker) { ModelPickerSheet() }
        .sheet(isPresented: $showOnboardingGuide) { OnboardingGuideView() }
        .sheet(isPresented: $showProHub) { ProFeaturesView() }
        .sheet(isPresented: $showReviewSheet) {
            if let conv = selectedConversation {
                FilesReviewSheet(artifacts: artifacts, gitDiff: gitDiff, conversationId: conv.id)
            }
        }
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
        .sheet(isPresented: $showDesktopAuxSheet) {
            NavigationStack {
                DesktopWorkspaceView()
                    .navigationTitle("Desktop 輔助工作區")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { showDesktopAuxSheet = false }
                        }
                    }
            }
            .preferredColorScheme(.dark)
            .presentationBackground(AGYTheme.bg)
        }
        .onChange(of: isAgentBusy) { _, busy in
            // Auto-dequeue and send the next queued message as soon as the agent finishes!
            if !busy, let next = store.queuedMessages.first {
                store.removeQueuedMessage(next.id)
                composerText = next.text
                sendPrompt(forceImmediate: true)
            }
        }
        .task {
            if store.token.isEmpty {
                showOnboardingGuide = true
            }
            await store.refreshAll()
            // Continuous 4s background sync on Home list
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if selectedConversation == nil && store.isConnected {
                    await store.refreshAll()
                }
            }
        }
        .task(id: selectedConversation?.id) {
            guard let conv = selectedConversation else { return }
            await loadConversation(conv)
            // Continuous 1.5s live streaming & status sync while viewing a conversation
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if let active = selectedConversation, active.id == conv.id {
                    await loadConversation(active, silent: true)
                } else {
                    break
                }
            }
        }
    }

    // MARK: - Top Bars (Exact Match to Screenshots 1 & 2)

    /// Screenshot 1 Top Bar: [A] [● zeuik-m... ⌄]   🔍  ⚙️  ↻  💬  (Avatar)
    private var homeTopBar: some View {
        HStack(spacing: 10) {
            // Antigravity Logo Menu (switch 原生 / Desktop / 網頁版)
            Menu {
                ForEach(AGYInterfaceMode.allCases) { mode in
                    Button {
                        store.interfaceMode = mode
                    } label: {
                        if store.interfaceMode == mode {
                            Label(mode.rawValue, systemImage: "checkmark")
                        } else {
                            Text(mode.rawValue)
                        }
                    }
                }
            } label: {
                AntigravityLogoMark(size: 22)
            }

            // Remote Control Instance Selector Pill
            Button {
                showRemoteInstances = true
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(store.isConnected ? AGYTheme.onlineGreen : .orange)
                        .frame(width: 8, height: 8)
                    Text(store.instanceDisplayName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(maxWidth: 96, alignment: .leading)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AGYTheme.textSecondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(AGYTheme.pill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.18)) { showSearchBar.toggle() }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16))
                    .foregroundStyle(AGYTheme.textSecondary)
            }
            .buttonStyle(.plain)

            Button { showOnboardingGuide = true } label: {
                Image(systemName: "play.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(AGYTheme.accentBlue)
            }
            .buttonStyle(.plain)

            Button { showProHub = true } label: {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(AGYTheme.onlineGreen)
            }
            .buttonStyle(.plain)

            Button { Task { await store.refreshAll() } } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 16))
                    .foregroundStyle(store.isLoading ? .white : AGYTheme.textSecondary)
            }
            .buttonStyle(.plain)

            Button { store.interfaceMode = .desktop } label: {
                Image(systemName: "rectangle.split.3x1")
                    .font(.system(size: 15))
                    .foregroundStyle(AGYTheme.textSecondary)
            }
            .buttonStyle(.plain)

            Button { showSettings = true } label: {
                ProfileAvatarBadge(size: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AGYTheme.bg)
        .overlay(alignment: .bottom) { Divider().overlay(AGYTheme.borderSubtle) }
    }

    /// Screenshot 2 Top Bar: [←] [Title...]   ⋮  [sidebar]  [feedback]  (Avatar)
    private func conversationTopBar(_ conv: AGYConversation) -> some View {
        HStack(spacing: 14) {
            Button {
                selectedConversation = nil
                transcript = []
                artifacts = []
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            Text(conv.displayTitle)
                .font(.body.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)

            Spacer()

            Menu {
                Button {
                    Task {
                        try? await store.client.updateConversation(id: conv.id, annotations: ["pinned": !conv.isPinned])
                        await store.refreshAll()
                    }
                } label: {
                    Label(conv.isPinned ? "取消釘選" : "釘選對話", systemImage: "pin")
                }
                Button {
                    Task {
                        try? await store.client.updateConversation(id: conv.id, annotations: ["starred": !conv.isStarred])
                        await store.refreshAll()
                    }
                } label: {
                    Label(conv.isStarred ? "取消星號" : "加入星號", systemImage: "star")
                }
                Button {
                    UIPasteboard.general.string = conv.id
                } label: {
                    Label("複製對話 ID", systemImage: "doc.on.doc")
                }
                Divider()
                Button("切換至 Desktop 三欄模式") { store.interfaceMode = .desktop }
                Button("切換至官方網頁版") { store.interfaceMode = .web }
                Divider()
                Button(role: .destructive) {
                    Task {
                        try? await store.client.deleteConversation(id: conv.id)
                        selectedConversation = nil
                        await store.refreshAll()
                    }
                } label: {
                    Label("刪除對話", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .rotationEffect(.degrees(90))
                    .font(.system(size: 16))
                    .foregroundStyle(AGYTheme.textSecondary)
            }

            Button { showProHub = true } label: {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(AGYTheme.onlineGreen)
            }
            .buttonStyle(.plain)

            Button { showDesktopAuxSheet = true } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 16))
                    .foregroundStyle(AGYTheme.textSecondary)
            }
            .buttonStyle(.plain)

            Button { showOnboardingGuide = true } label: {
                Image(systemName: "play.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(AGYTheme.accentBlue)
            }
            .buttonStyle(.plain)

            Button { showSettings = true } label: {
                ProfileAvatarBadge(size: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AGYTheme.bg)
        .overlay(alignment: .bottom) { Divider().overlay(AGYTheme.borderSubtle) }
    }

    /// Compact Header for Desktop / Web Portal modes allowing 1-tap switch back
    private var modeHeaderBar: some View {
        HStack(spacing: 10) {
            AntigravityLogoMark(size: 20)

            Picker("模式", selection: $store.interfaceModeRaw) {
                ForEach(AGYInterfaceMode.allCases) { m in
                    Text(m.rawValue).tag(m.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 230)

            Spacer()

            Button { showRemoteInstances = true } label: {
                Circle()
                    .fill(store.isConnected ? AGYTheme.onlineGreen : .orange)
                    .frame(width: 9, height: 9)
                    .padding(6)
                    .background(AGYTheme.pill, in: Circle())
            }
            .buttonStyle(.plain)

            Button { showProHub = true } label: {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(AGYTheme.onlineGreen)
            }
            .buttonStyle(.plain)

            Button { showSettings = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15))
                    .foregroundStyle(AGYTheme.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AGYTheme.bg)
        .overlay(alignment: .bottom) { Divider().overlay(AGYTheme.borderSubtle) }
    }

    // MARK: - Home Conversations View (Screenshot 1)

    private var homeConversationsView: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if showSearchBar {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").foregroundStyle(AGYTheme.textMuted)
                            TextField("搜尋對話...", text: $searchText)
                                .font(.subheadline)
                                .foregroundStyle(.white)
                            if !searchText.isEmpty {
                                Button { searchText = "" } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(AGYTheme.textMuted)
                                }
                            }
                        }
                        .padding(10)
                        .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                    }

                    // Mode Quick Pills + ELI5 Guide button (single-line Antigravity Desktop style)
                    HStack(spacing: 6) {
                        modeChip("原生", mode: .native, icon: "sparkles")
                        modeChip("Desktop", mode: .desktop, icon: "macwindow")
                        modeChip("網頁版", mode: .web, icon: "globe")
                        Spacer(minLength: 4)
                        Button { showOnboardingGuide = true } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 10))
                                Text("教學")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AGYTheme.accentBlue.opacity(0.24), in: Capsule())
                            .overlay(Capsule().stroke(AGYTheme.accentBlue.opacity(0.55), lineWidth: 1))
                            .fixedSize()
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                    // Current Project Bar
                    HStack(spacing: 8) {
                        Image(systemName: "folder.fill")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.accentBlue)
                        Text("Project:")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.textSecondary)
                        Text(currentProjectName)
                            .font(.caption.monospaced().weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            showSettings = true
                        } label: {
                            Text("切換")
                                .font(.caption2)
                                .foregroundStyle(AGYTheme.accentBlue)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AGYTheme.borderSubtle, lineWidth: 1))
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                    // Plugins row (Screenshot 1)
                    Button { showPlugins = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "puzzlepiece.extension")
                                .font(.body)
                                .foregroundStyle(AGYTheme.textSecondary)
                            Text("Plugins")
                                .font(.body)
                                .foregroundStyle(.white)
                            Spacer()
                            if let count = store.customizations?.skills.count, count > 0 {
                                Text("\(count) Skills")
                                    .font(.caption)
                                    .foregroundStyle(AGYTheme.textMuted)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    // Section header: Running ⌄   [filter] [new folder]
                    HStack {
                        Menu {
                            ForEach(AGYConversationFilter.allCases) { f in
                                Button(f.rawValue) { convFilter = f }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(convFilter.rawValue)
                                    .font(.subheadline)
                                    .foregroundStyle(AGYTheme.textSecondary)
                                Image(systemName: "chevron.down")
                                    .font(.caption2)
                                    .foregroundStyle(AGYTheme.textMuted)
                            }
                        }

                        Spacer()

                        Button {
                            convFilter = (convFilter == .running) ? .all : .running
                        } label: {
                            Image(systemName: "line.3.horizontal.decrease")
                                .font(.subheadline)
                                .foregroundStyle(AGYTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 12)

                        Button {
                            Task { await store.runDesktop("open_workspace", path: store.defaultCwd) }
                        } label: {
                            Image(systemName: "folder.badge.plus")
                                .font(.subheadline)
                                .foregroundStyle(AGYTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 10)

                    // Error / Offline inline prompt
                    if !store.isConnected {
                        Button { showRemoteInstances = true } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("尚未連線至 Mac Bridge")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.white)
                                    Text(store.errorMessage ?? "點此設定 Tailscale 網址與連線金鑰")
                                        .font(.caption)
                                        .foregroundStyle(AGYTheme.textSecondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(AGYTheme.textMuted)
                            }
                            .padding(14)
                            .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(AGYTheme.border, lineWidth: 1))
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                        }
                        .buttonStyle(.plain)
                    }

                    // Conversation Rows (Screenshot 1)
                    let items = store.filteredConversations(convFilter, search: searchText)
                    if items.isEmpty && store.isConnected {
                        Text("目前沒有符合條件的對話，直接在下方輸入即可開啟新對話")
                            .font(.subheadline)
                            .foregroundStyle(AGYTheme.textMuted)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 24)
                    } else {
                        LazyVStack(spacing: 2) {
                            ForEach(items) { conv in
                                Button {
                                    selectedConversation = conv
                                    Task { await loadConversation(conv) }
                                } label: {
                                    HStack(spacing: 12) {
                                        Text(conv.displayTitle)
                                            .font(.body)
                                            .foregroundStyle(Color.white.opacity(0.92))
                                            .lineLimit(1)
                                        Spacer()
                                        if conv.isRunning {
                                            RunningDotsIndicator()
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 13)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .refreshable { await store.refreshAll() }

            // Floating Official Composer (Screenshot 1)
            officialComposer
        }
    }

    private func modeChip(_ title: String, mode: AGYInterfaceMode, icon: String) -> some View {
        let active = store.interfaceMode == mode
        return Button {
            store.interfaceMode = mode
        } label: {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(active ? .white : AGYTheme.textSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? AGYTheme.elevated : AGYTheme.surface, in: Capsule())
                .overlay(Capsule().stroke(active ? Color.white.opacity(0.22) : AGYTheme.borderSubtle, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Active Conversation View (Screenshot 2)

    private func activeConversationView(_ conv: AGYConversation) -> some View {
        VStack(spacing: 0) {
            // Files Changed Banner Card (Real Git Diff + Artifacts, Screenshot 2)
            let changedCount = (gitDiff?.fileCount ?? 0) > 0 ? (gitDiff?.fileCount ?? 0) : artifacts.count
            if changedCount > 0 {
                let addCount = (gitDiff?.fileCount ?? 0) > 0 ? (gitDiff?.added ?? 0) : max(1, artifacts.count * 24)
                let delCount = (gitDiff?.fileCount ?? 0) > 0 ? (gitDiff?.deleted ?? 0) : 0
                HStack {
                    Button { showReviewSheet = true } label: {
                        HStack(spacing: 6) {
                            Text("\(changedCount) files changed")
                                .font(.subheadline)
                                .foregroundStyle(.white)
                            Text("+\(addCount)")
                                .font(.subheadline.monospaced())
                                .foregroundStyle(AGYTheme.diffAdd)
                            Text("-\(delCount)")
                                .font(.subheadline.monospaced())
                                .foregroundStyle(AGYTheme.diffDel)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(AGYTheme.textMuted)
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button { showReviewSheet = true } label: {
                        Label("Review", systemImage: "doc.text.magnifyingglass")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AGYTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AGYTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
                .padding(.horizontal, 12)
                .padding(.top, 10)
            }

            // Transcript Scroll Canvas + Live Streaming Status & Steps Card
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            if transcript.isEmpty {
                                VStack(spacing: 10) {
                                    AntigravityLogoMark(size: 30)
                                    Text("讀取對話紀錄中，或直接輸入新訊息")
                                        .font(.subheadline)
                                        .foregroundStyle(AGYTheme.textSecondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.top, 80)
                            } else {
                                ForEach(transcript) { msg in
                                    messageRow(msg)
                                }
                            }

                            // Live Streaming Status & Steps Checklist Card
                            if liveStatus?.isRunning == true || !liveSteps.isEmpty {
                                liveStatusAndStepsCard
                            }

                            Color.clear.frame(height: 12).id("bottom")
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                    }
                    .refreshable {
                        await loadConversation(conv)
                    }
                    .onChange(of: transcript.count) { _, _ in
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                    .onChange(of: liveStatus?.currentFocus) { _, _ in
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    }

                    // Floating Scroll-to-Bottom button (Screenshot 2 & 3)
                    Button {
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(AGYTheme.elevated.opacity(0.92), in: Circle())
                            .overlay(Circle().stroke(AGYTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 14)
                    .padding(.bottom, 10)
                }
            }

            // Visible error / execution notice banner (e.g. if Mac has no agy CLI installed yet)
            if let err = store.errorMessage, !err.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .lineLimit(3)
                    Spacer()
                    Button("改用網頁版") {
                        store.errorMessage = nil
                        store.interfaceMode = .web
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AGYTheme.accentBlue)
                    .buttonStyle(.plain)
                    Button { store.errorMessage = nil } label: {
                        Image(systemName: "xmark").font(.caption2).foregroundStyle(AGYTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.45), lineWidth: 1))
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }

            // Queued Messages Card (Screenshot 2)
            if !store.queuedMessages.isEmpty {
                queuedMessagesCard
            }

            // Floating Official Composer
            officialComposer
        }
    }

    private func messageRow(_ msg: TranscriptMessage) -> some View {
        let isCopied = copiedMessageId == msg.id
        let isLiked = likedMessages.contains(msg.id)
        let isDisliked = dislikedMessages.contains(msg.id)
        let relTime = AGYTimestampFormatter.relative(msg.timestamp)

        return VStack(alignment: msg.role == "user" ? .trailing : .leading, spacing: 6) {
            if msg.role == "user" {
                let parsedUser = Self.splitUploadedAttachments(msg.content)
                HStack {
                    Spacer(minLength: 52)
                    VStack(alignment: .leading, spacing: 8) {
                        if !parsedUser.body.isEmpty {
                            Text(parsedUser.body)
                                .font(.body)
                                .foregroundStyle(.white)
                                .textSelection(.enabled)
                        }
                        if !parsedUser.attachments.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(parsedUser.attachments, id: \.self) { fname in
                                    HStack(spacing: 6) {
                                        Image(systemName: "paperclip")
                                            .font(.caption2)
                                            .foregroundStyle(AGYTheme.accentBlue)
                                        Text(fname)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(AGYTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(AGYTheme.elevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .contextMenu {
                        Button { copyMessage(msg) } label: { Label("複製文字", systemImage: "doc.on.doc") }
                        Button { composerText = parsedUser.body.isEmpty ? msg.content : parsedUser.body } label: { Label("重新編輯送出", systemImage: "pencil") }
                        Button { showTextSelectSheet = msg } label: { Label("自由選取文字", systemImage: "text.cursor") }
                    }
                }
                HStack(spacing: 12) {
                    Spacer()
                    if !relTime.isEmpty {
                        Text(relTime).font(.caption2).foregroundStyle(AGYTheme.textMuted)
                    }
                    Button { copyMessage(msg) } label: {
                        HStack(spacing: 3) {
                            Image(systemName: isCopied ? "checkmark" : "doc.on.doc").font(.caption)
                            if isCopied { Text("已複製").font(.caption2) }
                        }
                        .foregroundStyle(isCopied ? AGYTheme.onlineGreen : AGYTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                    Button { composerText = msg.content } label: {
                        Image(systemName: "arrow.uturn.left").font(.caption).foregroundStyle(AGYTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                MarkdownMessageView(text: msg.content) { codeSnippet in
                    composerText += (composerText.isEmpty ? "" : "\n") + "```\n\(codeSnippet)\n```\n"
                }
                .contextMenu {
                    Button { copyMessage(msg) } label: { Label("複製全文", systemImage: "doc.on.doc") }
                    Button { showTextSelectSheet = msg } label: { Label("自由選取部分文字", systemImage: "text.cursor") }
                    Button { quoteMessage(msg) } label: { Label("引用回覆", systemImage: "arrowshape.turn.up.left") }
                }

                // Interactive Assistant Action Bar (Copy, Quote, Select Text, Share, Thumbs Up/Down, Relative Timestamp)
                HStack(spacing: 14) {
                    Button { copyMessage(msg) } label: {
                        HStack(spacing: 3) {
                            Image(systemName: isCopied ? "checkmark" : "doc.on.doc").font(.caption)
                            if isCopied { Text("已複製").font(.caption2) }
                        }
                        .foregroundStyle(isCopied ? AGYTheme.onlineGreen : AGYTheme.textMuted)
                    }
                    .buttonStyle(.plain)

                    Button { quoteMessage(msg) } label: {
                        Image(systemName: "arrowshape.turn.up.left").font(.caption).foregroundStyle(AGYTheme.textMuted)
                    }
                    .buttonStyle(.plain)

                    Button { showTextSelectSheet = msg } label: {
                        Image(systemName: "text.cursor").font(.caption).foregroundStyle(AGYTheme.textMuted)
                    }
                    .buttonStyle(.plain)

                    ShareLink(item: msg.content) {
                        Image(systemName: "square.and.arrow.up").font(.caption).foregroundStyle(AGYTheme.textMuted)
                    }

                    Button {
                        if isLiked { likedMessages.remove(msg.id) }
                        else { likedMessages.insert(msg.id); dislikedMessages.remove(msg.id) }
                    } label: {
                        Image(systemName: isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                            .font(.caption)
                            .foregroundStyle(isLiked ? AGYTheme.onlineGreen : AGYTheme.textMuted)
                    }
                    .buttonStyle(.plain)

                    Button {
                        if isDisliked { dislikedMessages.remove(msg.id) }
                        else { dislikedMessages.insert(msg.id); likedMessages.remove(msg.id) }
                    } label: {
                        Image(systemName: isDisliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                            .font(.caption)
                            .foregroundStyle(isDisliked ? AGYTheme.diffDel : AGYTheme.textMuted)
                    }
                    .buttonStyle(.plain)

                    if !relTime.isEmpty {
                        Text(relTime).font(.caption2).foregroundStyle(AGYTheme.textMuted)
                    }
                    Spacer()
                }
                .padding(.top, 2)
            }
        }
    }

    private func copyMessage(_ msg: TranscriptMessage) {
        UIPasteboard.general.string = msg.content
        withAnimation { copiedMessageId = msg.id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copiedMessageId == msg.id {
                withAnimation { copiedMessageId = nil }
            }
        }
    }

    private func quoteMessage(_ msg: TranscriptMessage) {
        let preview = msg.content.prefix(120).replacingOccurrences(of: "\n", with: " ")
        composerText = "> \(preview)\n\n" + composerText
    }

    /// Screenshot 2 Queued Messages card above composer
    private var queuedMessagesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Queued Messages")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                Text("\(store.queuedMessages.count)")
                    .font(.caption2.monospaced())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AGYTheme.elevated, in: Circle())
                    .foregroundStyle(AGYTheme.textSecondary)
                Text("Sends after agent finishes...")
                    .font(.caption2)
                    .foregroundStyle(AGYTheme.textMuted)
                    .lineLimit(1)
                Spacer()
                Button { withAnimation { showQueuedExpanded.toggle() } } label: {
                    Image(systemName: showQueuedExpanded ? "chevron.down" : "chevron.up")
                        .font(.caption2)
                        .foregroundStyle(AGYTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }

            if showQueuedExpanded {
                ForEach(store.queuedMessages) { q in
                    HStack(spacing: 10) {
                        Text(q.text)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            let txt = q.text
                            store.removeQueuedMessage(q.id)
                            composerText = txt
                            sendPrompt(forceImmediate: true)
                        } label: {
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(AGYTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        Button {
                            composerText = q.text
                            store.removeQueuedMessage(q.id)
                        } label: {
                            Image(systemName: "pencil").font(.caption).foregroundStyle(AGYTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        Button {
                            store.removeQueuedMessage(q.id)
                        } label: {
                            Image(systemName: "trash").font(.caption).foregroundStyle(AGYTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Official Floating Composer (Screenshots 1, 2, 5)

    private var officialComposer: some View {
        VStack(spacing: 0) {
            ComposerSlashMentionPopup(
                text: $composerText,
                slashCommands: store.slashCommands
            ) { cmd in
                if cmd == "/model" { showModelPicker = true }
                else if cmd == "/plugin" { showPlugins = true }
            }

            VStack(spacing: 12) {
                AttachmentThumbnailStrip(attachments: $pendingAttachments)

                TextField("Ask anything, @ to mention, / for actions", text: $composerText, axis: .vertical)
                    .lineLimit(1...5)
                    .font(.body)
                    .foregroundStyle(.white)
                    .tint(.white)

                HStack(spacing: 12) {
                    // '+' -> Add Context Sheet (Screenshot 5)
                    Button { showAddContext = true } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(AGYTheme.textSecondary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)

                    // Model & Effort Picker Sheet (Screenshot 1 & 2: ✦ Gemini 4 Neon Medium ⌄)
                    Button { showModelPicker = true } label: {
                        HStack(spacing: 6) {
                            GeminiSparkleIcon(size: 13)
                            Text(store.selectedModel)
                                .font(.subheadline)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(store.selectedEffort)
                                .font(.subheadline)
                                .foregroundStyle(AGYTheme.textSecondary)
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                                .foregroundStyle(AGYTheme.textMuted)
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    // Quick '/' Slash Command trigger
                    Button {
                        composerText = composerText.hasPrefix("/") ? "" : "/"
                    } label: {
                        Text("/")
                            .font(.subheadline.monospaced().weight(.bold))
                            .foregroundStyle(composerText.hasPrefix("/") ? .white : AGYTheme.textSecondary)
                            .frame(width: 26, height: 26)
                            .background(composerText.hasPrefix("/") ? AGYTheme.elevated : Color.clear, in: Circle())
                    }
                    .buttonStyle(.plain)

                    // Mic button
                    Button {
                        showAddContext = false
                    } label: {
                        Image(systemName: "mic")
                            .font(.system(size: 16))
                            .foregroundStyle(AGYTheme.textSecondary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)

                    // Send / Red Stop Square (Screenshot 1 vs Screenshot 2)
                    let canSend = !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingAttachments.isEmpty
                    if isAgentBusy && !canSend {
                        Button { stopActiveSessions() } label: {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(AGYTheme.stopRed)
                                .frame(width: 12, height: 12)
                                .frame(width: 34, height: 34)
                                .background(AGYTheme.elevated, in: Circle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button { sendPrompt(forceImmediate: false) } label: {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(canSend ? .white : AGYTheme.textMuted)
                                .frame(width: 34, height: 34)
                                .background(canSend ? AGYTheme.accentBlue : AGYTheme.elevated, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 10)
        }
    }

    // MARK: - Actions

    private static func splitUploadedAttachments(_ raw: String) -> (body: String, attachments: [String]) {
        guard let range = raw.range(of: "\n\nUploaded files:\n") ?? raw.range(of: "Uploaded files:\n") else {
            return (raw, [])
        }
        let body = String(raw[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = String(raw[range.upperBound...])
        let files = tail
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("- ") }
            .map { line -> String in
                let path = String(line.dropFirst(2))
                return URL(fileURLWithPath: path).lastPathComponent
            }
        return (body, files)
    }

    /// Live Streaming Activity Summary + Task Checklist Card (1:1 Match to Screenshot 1)
    private var liveStatusAndStepsCard: some View {
        let awaitingReplyForNewTurn = transcript.last?.role == "user"
        let hasActiveSteps = liveSteps.contains(where: { $0.status != "done" })
        let showStepsCard = !liveSteps.isEmpty && (!awaitingReplyForNewTurn || hasActiveSteps)
        return VStack(alignment: .leading, spacing: 10) {
            // Collapsible "Ran commands, edited files >" activity summary
            if showStepsCard, let act = liveStatus?.recentActivity, !act.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { showRecentToolsExpanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(act)
                            .font(.subheadline)
                            .foregroundStyle(AGYTheme.textSecondary)
                        Image(systemName: showRecentToolsExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(AGYTheme.textMuted)
                        Spacer()
                        if let stepsCount = liveStatus?.totalSteps, stepsCount > 0 {
                            Text("\(stepsCount) steps")
                                .font(.caption2.monospaced())
                                .foregroundStyle(AGYTheme.textMuted)
                        }
                    }
                }
                .buttonStyle(.plain)

                if showRecentToolsExpanded, let tools = liveStatus?.recentTools, !tools.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(tools.enumerated()), id: \.offset) { _, line in
                            Text("• \(line)")
                                .font(.caption.monospaced())
                                .foregroundStyle(AGYTheme.textMuted)
                                .lineLimit(1)
                        }
                    }
                    .padding(.leading, 4)
                }
            }

            // Task Checklist Card (only shown when active or for the latest assistant turn)
            if showStepsCard {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(liveSteps) { st in
                        HStack(alignment: .center, spacing: 10) {
                            if st.status == "done" {
                                Image(systemName: "checkmark.circle")
                                    .font(.subheadline)
                                    .foregroundStyle(AGYTheme.textSecondary)
                            } else if st.status == "in_progress" {
                                RunningDotsIndicator()
                                    .frame(width: 16)
                            } else {
                                Image(systemName: "circle")
                                    .font(.subheadline)
                                    .foregroundStyle(AGYTheme.textMuted)
                            }
                            Text(st.title)
                                .font(.subheadline)
                                .foregroundStyle(st.status == "in_progress" ? .white : AGYTheme.textSecondary)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
            }

            // Live Working / Focus line
            if liveStatus?.isRunning == true {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(AGYTheme.onlineGreen)
                    Text(liveStatus?.currentFocus.isEmpty == false ? liveStatus!.currentFocus : "Working")
                        .font(.subheadline)
                        .foregroundStyle(AGYTheme.textSecondary)
                        .lineLimit(2)
                }
                .padding(.top, 2)
            }
        }
    }

    private func loadConversation(_ conv: AGYConversation, silent: Bool = false) async {
        if let tr = try? await store.client.transcript(conversationId: conv.id) {
            if tr.messages != transcript {
                transcript = tr.messages
            }
            if tr.liveStatus != liveStatus {
                liveStatus = tr.liveStatus
            }
            if let st = tr.steps, st != liveSteps {
                liveSteps = st
            }
            lastSyncTime = Date()
        }
        if !silent, let arts = try? await store.client.artifacts(conversationId: conv.id) {
            artifacts = arts.artifacts
        }
        if !silent, let gd = try? await store.client.fetchGitDiff(cwd: store.defaultCwd) {
            gitDiff = gd
        }
    }

    private func stopActiveSessions() {
        Task {
            for s in store.sessions where s.isRunning {
                try? await store.client.cancelSession(id: s.id)
            }
            await store.refreshSessions()
            isSending = false
        }
    }

    private var currentProjectName: String {
        let cwd = store.defaultCwd.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cwd.isEmpty {
            return URL(fileURLWithPath: cwd).lastPathComponent
        }
        return "stoat-keyboard"
    }

    private func sendPrompt(forceImmediate: Bool) {
        let basePrompt = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filesToUpload = pendingAttachments
        guard !basePrompt.isEmpty || !filesToUpload.isEmpty else { return }

        if isAgentBusy && !forceImmediate && filesToUpload.isEmpty {
            store.enqueueMessage(basePrompt)
            composerText = ""
            return
        }

        composerText = ""
        pendingAttachments = []
        isSending = true
        let previewText = filesToUpload.isEmpty
            ? basePrompt
            : (basePrompt.isEmpty ? "已上傳 \(filesToUpload.count) 個檔案" : "\(basePrompt)\n[已附加 \(filesToUpload.count) 個檔案]")
        transcript.append(TranscriptMessage(role: "user", content: previewText, timestamp: "just now"))

        Task {
            defer { isSending = false }
            var uploadedPaths: [String] = []
            for item in filesToUpload {
                if let res = try? await store.client.uploadFile(
                    filename: item.filename,
                    data: item.data,
                    conversationId: selectedConversation?.id
                ) {
                    uploadedPaths.append(res.path)
                }
            }
            let attachmentNote = uploadedPaths.isEmpty ? "" : "\n\nUploaded files:\n" + uploadedPaths.map { "- \($0)" }.joined(separator: "\n")
            let prompt = (basePrompt + attachmentNote).trimmingCharacters(in: .whitespacesAndNewlines)

            if let conv = selectedConversation {
                var cfg = CLILaunchConfig()
                cfg.prompt = prompt
                cfg.cwd = store.defaultCwd
                cfg.engine = store.selectedEngine
                cfg.model = store.cliModelFlag
                cfg.effort = store.selectedEffort.lowercased()
                cfg.mode = store.selectedMode
                cfg.conversationId = conv.id
                _ = await store.startCLISession(cfg)
                await loadConversation(conv)
            } else {
                _ = try? await store.client.createConversation(
                    title: String(previewText.prefix(32)),
                    model: store.cliModelFlag,
                    tags: [],
                    prompt: prompt,
                    cwd: store.defaultCwd
                )
                await store.refreshAll()
                if let first = store.conversations.first {
                    selectedConversation = first
                    await loadConversation(first)
                }
            }
        }
    }
}
