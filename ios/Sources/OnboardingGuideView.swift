import SwiftUI
import AVKit

/// Interactive ELI5 Onboarding Guide, Bundled Walkthrough Video Player,
/// Tailscale One-Tap Lazy Pairing, and Exclusive Desktop + CLI Quick Actions Hub.
struct OnboardingGuideView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab = 0
    @State private var doctor: BridgeClient.DoctorReport?
    @State private var quickOutput: String = ""
    @State private var quickLoading = false
    @State private var smartPasteBanner: String?
    @State private var player: AVPlayer?

    private struct GuideStep: Identifiable {
        let id: Int
        let imageName: String
        let badge: String
        let title: String
        let eli5: String
        let bullets: [String]
        let copyCmd: String?
        let copyLabel: String?
    }

    private let steps: [GuideStep] = [
        GuideStep(
            id: 1,
            imageName: "guide_step1.jpg",
            badge: "STEP 1",
            title: "安裝 Antigravity Desktop 與 agy CLI",
            eli5: "把 Mac 變成你的 AI 引擎主機：Desktop 負責視覺工作區，agy CLI 負責在背景幫 iPhone 即時跑指令。",
            bullets: [
                "前往 antigravity.google/download 下載並拖進「應用程式」資料夾。",
                "打開 Mac 終端機，貼上下方一行官方指令安裝 agy CLI。",
                "安裝完直接沿用原本的 Google 登入，免重複驗證。"
            ],
            copyCmd: "curl -fsSL https://antigravity.google/cli/install.sh | bash",
            copyLabel: "複製 agy CLI 安裝指令"
        ),
        GuideStep(
            id: 2,
            imageName: "guide_step2.jpg",
            badge: "STEP 2 • ELI5 懶人教學",
            title: "30 秒設定 Tailscale（像專屬隱形專線）",
            eli5: "白話說：Tailscale 就像在你的 iPhone 跟 Mac 之間拉一條「只有你自己鑰匙開得起來的隱形加密隧道」。不管你在家連 Wi-Fi，還是出門用 4G/5G，手機都能直接找到家裡的 Mac，完全不用設定路由器！",
            bullets: [
                "1. Mac 與 iPhone 都裝好 Tailscale App，用「同一個帳號」登入。",
                "2. 打開兩邊的開關（看到綠燈就完成！）。",
                "3. 之後 Mac 會自動獲得一個專屬網址（例如 zeuiks-macbook-pro.tail....ts.net），永遠不會跑掉。"
            ],
            copyCmd: nil,
            copyLabel: nil
        ),
        GuideStep(
            id: 3,
            imageName: "guide_step3.jpg",
            badge: "STEP 3",
            title: "啟動 Mac Bridge 與一鍵懶人配對",
            eli5: "Bridge 是 Mac 上的小管家，開機自動在背景待命；複製一次設定文字，點下方「智慧貼上配對」就會自動填好網址與金鑰並連線！",
            bullets: [
                "在 Mac 執行下方指令即可背景常駐並顯示連線網址與金鑰。",
                "或直接在 Mac 複製 agyremote://connect?... 連結，在 iPhone 點開就能一秒配對。",
                "連線後可隨時使用「獨家快捷」遠端檢查 Git、配額與喚起 Desktop。"
            ],
            copyCmd: "bash ~/AntigravityRemote/bridge/agy-bridge-ctl.sh start",
            copyLabel: "複製 Mac Bridge 啟動指令"
        ),
        GuideStep(
            id: 4,
            imageName: "guide_step4.jpg",
            badge: "STEP 4",
            title: "介面切換、模型、Slash 與進階技巧",
            eli5: "三個模式隨你切：通勤看進度用「原生純黑」、大螢幕寫程式用「Desktop 三欄」、想連官方雲端直接點「官方網頁版」。",
            bullets: [
                "點左下角「+」可直接上傳 iPhone 相簿截圖、檔案，或瀏覽 Mac／iCloud 資料夾。",
                "輸入「/」立即叫出 21+ 官方 Slash 指令與全部 Mac Skills。",
                "點模型膠囊可切換 Gemini 4 Neon／Carbon／Hydrogen／Orchestrator／Claude 5.5 與即時查配額。",
                "對話頂端「files changed [Review]」可直接在手機上看彩色 Git Diff！"
            ],
            copyCmd: nil,
            copyLabel: nil
        )
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("分頁", selection: $selectedTab) {
                    Text("導引影片").tag(0)
                    Text("ELI5 教學").tag(1)
                    Text("獨家快捷").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider().overlay(AGYTheme.borderSubtle)

                if selectedTab == 0 {
                    videoTab
                } else if selectedTab == 1 {
                    eli5GuideTab
                } else {
                    exclusiveQuickHubTab
                }
            }
            .background(AGYTheme.bg.ignoresSafeArea())
            .navigationTitle("上手導引 & 獨家控制")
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
        .onAppear {
            if player == nil, let url = Bundle.main.url(forResource: "AntigravityGuide", withExtension: "mp4") {
                player = AVPlayer(url: url)
            }
        }
        .onDisappear {
            player?.pause()
        }
    }

    // MARK: - Tab 1: Bundled HD Walkthrough Video

    private var videoTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let p = player {
                    VideoPlayer(player: p)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AGYTheme.border, lineWidth: 1))
                } else {
                    VStack(spacing: 10) {
                        AntigravityLogoMark(size: 36)
                        Text("正在載入導引影片...")
                            .font(.subheadline)
                            .foregroundStyle(AGYTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 200)
                    .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                }

                // One-tap Smart Clipboard Pairing Card
                VStack(alignment: .leading, spacing: 10) {
                    Label("超懶人一鍵智慧配對", systemImage: "wand.and.stars")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("只要在 Mac 複製 Bridge 啟動訊息或 agyremote:// 連結，點下方按鈕就會自動辨識網址與金鑰並立刻連線！")
                        .font(.caption)
                        .foregroundStyle(AGYTheme.textSecondary)

                    Button {
                        smartPasteFromClipboard()
                    } label: {
                        Label("從剪貼簿自動解析並連線", systemImage: "doc.on.clipboard")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)

                    if let msg = smartPasteBanner {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(AGYTheme.onlineGreen)
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(AGYTheme.border, lineWidth: 1))

                // Quick chapter overview
                VStack(alignment: .leading, spacing: 8) {
                    Text("影片章節導覽")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    ForEach(steps) { st in
                        Button {
                            selectedTab = 1
                        } label: {
                            HStack(spacing: 10) {
                                Text(st.badge)
                                    .font(.caption2.monospaced().bold())
                                    .foregroundStyle(AGYTheme.accentBlue)
                                Text(st.title)
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(AGYTheme.textMuted)
                            }
                            .padding(10)
                            .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - Tab 2: ELI5 4-Step Illustrated Guide

    private var eli5GuideTab: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(steps) { st in
                    VStack(alignment: .leading, spacing: 10) {
                        if let path = Bundle.main.path(forResource: st.imageName.replacingOccurrences(of: ".jpg", with: ""), ofType: "jpg"),
                           let img = UIImage(contentsOfFile: path) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(height: 155)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        Text(st.badge)
                            .font(.caption2.monospaced().bold())
                            .foregroundStyle(AGYTheme.accentBlue)

                        Text(st.title)
                            .font(.headline)
                            .foregroundStyle(.white)

                        Text(st.eli5)
                            .font(.subheadline)
                            .foregroundStyle(Color.white.opacity(0.9))
                            .lineSpacing(3)

                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(st.bullets, id: \.self) { b in
                                HStack(alignment: .top, spacing: 6) {
                                    Text("•").foregroundStyle(AGYTheme.accentBlue)
                                    Text(b).font(.caption).foregroundStyle(AGYTheme.textSecondary)
                                }
                            }
                        }

                        if let cmd = st.copyCmd, let label = st.copyLabel {
                            Button {
                                UIPasteboard.general.string = cmd
                                smartPasteBanner = "已複製：\(cmd)"
                            } label: {
                                Label(label, systemImage: "doc.on.doc")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(AGYTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(AGYTheme.border, lineWidth: 1))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
                }
            }
            .padding(16)
        }
    }

    // MARK: - Tab 3: Exclusive Desktop + CLI Quick Actions Hub

    private var exclusiveQuickHubTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Live Mac Doctor Card
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Mac 環境即時健檢 (Doctor)", systemImage: "stethoscope")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button("重測") { Task { await loadDoctor() } }
                            .font(.caption)
                            .foregroundStyle(AGYTheme.accentBlue)
                    }
                    if let d = doctor {
                        doctorRow("Antigravity Desktop", ok: d.desktopInstalled, value: d.desktopInstalled ? "已安裝" : "未安裝")
                        doctorRow("agy CLI", ok: !d.agyBinary.isEmpty, value: d.agyVersion.isEmpty ? "未偵測" : "v\(d.agyVersion)")
                        doctorRow("Tailscale 通道", ok: d.tailscaleConnected, value: d.tailscaleIP.isEmpty ? "未連線" : d.tailscaleIP)
                    } else {
                        Text("點「重測」檢查 Mac 狀態")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.textSecondary)
                    }
                }
                .padding(14)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(AGYTheme.border, lineWidth: 1))

                // Exclusive Remote Actions Grid
                Text("Desktop & CLI 獨家一鍵遙控")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    quickButton("Git 狀態", icon: "arrow.triangle.branch", action: "git_status")
                    quickButton("最近 Commits", icon: "clock.arrow.circlepath", action: "git_log")
                    quickButton("帳號配額", icon: "gauge.with.needle", action: "cli_usage")
                    quickButton("可用模型清單", icon: "sparkles", action: "cli_models")
                    quickButton("喚起 Desktop", icon: "macwindow", action: "focus_desktop")
                    quickButton("開啟工作區", icon: "folder.badge.gearshape", action: "open_workspace")
                    quickButton("啟動 Remote", icon: "antenna.radiowaves.left.and.right", action: "remote_control_start")
                    quickButton("複製配對連結", icon: "link.badge.plus", action: "copy_pairing")
                }

                if quickLoading {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在 Mac 上執行...")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.textSecondary)
                    }
                }

                if !quickOutput.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("執行結果")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AGYTheme.textSecondary)
                            Spacer()
                            Button("複製") { UIPasteboard.general.string = quickOutput }
                                .font(.caption2)
                                .foregroundStyle(AGYTheme.accentBlue)
                        }
                        Text(quickOutput)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(AGYTheme.onlineGreen)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(AGYTheme.border, lineWidth: 1))
                }
            }
            .padding(16)
        }
        .task { await loadDoctor() }
    }

    private func doctorRow(_ label: String, ok: Bool, value: String) -> some View {
        HStack {
            Circle().fill(ok ? AGYTheme.onlineGreen : .orange).frame(width: 7, height: 7)
            Text(label).font(.caption).foregroundStyle(AGYTheme.textSecondary)
            Spacer()
            Text(value).font(.caption.monospaced()).foregroundStyle(.white)
        }
    }

    private func quickButton(_ title: String, icon: String, action: String) -> some View {
        Button {
            if action == "copy_pairing" {
                Task {
                    quickLoading = true
                    defer { quickLoading = false }
                    if let p = try? await store.client.fetchPairingInfo() {
                        UIPasteboard.general.string = p.deepLink
                        quickOutput = "已複製一鍵配對連結：\n\(p.deepLink)"
                    }
                }
            } else {
                Task {
                    quickLoading = true
                    defer { quickLoading = false }
                    if let res = try? await store.client.runQuickAction(action, cwd: store.defaultCwd) {
                        quickOutput = res.output.isEmpty ? (res.ok ? "執行完成（無輸出）" : "執行失敗") : res.output
                    } else {
                        quickOutput = "連線失敗，請確認 Mac Bridge 已啟動。"
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundStyle(AGYTheme.accentBlue)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
            }
            .padding(12)
            .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AGYTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func loadDoctor() async {
        doctor = try? await store.client.fetchDoctor()
    }

    /// Parses either an `agyremote://connect?url=...&token=...` link or raw Bridge startup text.
    private func smartPasteFromClipboard() {
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            smartPasteBanner = "剪貼簿是空的，請先在 Mac 複製啟動資訊或配對連結。"
            return
        }
        if let u = URL(string: raw), u.scheme?.lowercased() == "agyremote",
           let comps = URLComponents(url: u, resolvingAgainstBaseURL: false) {
            if let base = comps.queryItems?.first(where: { $0.name == "url" })?.value { store.baseURL = base }
            if let tok = comps.queryItems?.first(where: { $0.name == "token" })?.value { store.token = tok }
            smartPasteBanner = "已解析一鍵配對連結，正在連線..."
            Task { await store.refreshAll() }
            return
        }
        // Extract Tailscale / LAN URL and token from Bridge terminal output
        var foundURL: String?
        var foundToken: String?
        for line in raw.components(separatedBy: .newlines) {
            if let range = line.range(of: "http://[^\\s]+:8765", options: .regularExpression) {
                let candidate = String(line[range])
                if candidate.contains(".ts.net") || candidate.contains("100.") {
                    foundURL = candidate
                } else if foundURL == nil {
                    foundURL = candidate
                }
            }
            if line.contains("連線金鑰"), let part = line.split(separator: ":").last {
                foundToken = part.trimmingCharacters(in: .whitespaces)
            }
        }
        if let u = foundURL { store.baseURL = u }
        if let t = foundToken { store.token = t }
        if foundURL != nil || foundToken != nil {
            smartPasteBanner = "已自動填入設定並開始連線！"
            Task { await store.refreshAll() }
        } else {
            smartPasteBanner = "找不到網址或金鑰，請複製 Mac Bridge 啟動畫面文字或 agyremote:// 連結。"
        }
    }
}
