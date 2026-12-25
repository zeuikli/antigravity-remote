# Antigravity Remote

> **Your Mac's Antigravity Desktop, `agy` CLI, interactive PTY shell, and live screen — natively on iPhone over Tailscale.**

🌐 **Landing Site**: https://zeuikli.github.io/antigravity-remote-site/  
📦 **Site Repo**: https://github.com/zeuikli/antigravity-remote-site

---

## Why Antigravity Remote?

**Antigravity Remote** pairs a zero-dependency Python 3 **Mac Companion Bridge** with a pure-OLED (`#000000`) native **SwiftUI iOS App**, letting you drive your Mac's coding agents from anywhere over private Tailscale WireGuard encryption — without exposing any public ports or routing source code through third-party clouds.

### Highlights

- **3 Native Interfaces in One App**: Switch seamlessly between **Native OLED Chat**, **Desktop 3-Pane Workspace**, and the official **Web Portal** (`antigravity.google.com`).
- **Full `agy` CLI + Desktop Session Continuity**: Supports all 6 official models (`Gemini 4 Neon / Carbon / Hydrogen`, `Orchestrator`, `Claude Opus 5.5`, `Claude Sonnet 5.5`), Effort levels (`Low / Medium / High / Max`), 21+ `/` Slash commands, `@` Mentions, `+ Add Context` (Files, Photos, Mac Folder browser, iCloud Drive), live Task Checklists (`update_steps`), and real-time Git Diff review.
- **Interactive Remote PTY Terminal** *(inspired by `openab-pty`)*: Open a live interactive `zsh` shell right beside your agent's workspace with mobile quick keys (`Ctrl+C`, `Tab`, `Clear`, `git status`, `ls -la`, `pwd`).
- **Mac Live Screen Peek + Observe / Owner Safety Profile** *(inspired by `openab-computer`)*: Capture on-demand Mac desktop previews, monitor CPU / RAM / Disk / Battery / Frontmost App, and toggle between **Observe (read-only)** and **Owner (full control)**. In Observe mode the Bridge rejects every write request; only stopping a running session, querying remote-control status and switching the profile still work.
- **Multi-Machine Fleet Control** *(inspired by `studio`)*: Save, ping, and one-tap switch across multiple Mac / Linux Bridge hosts on your Tailnet.
- **Multi-CLI Agent Broker & Security Audit Trail** *(inspired by `openab` & `openab-sb`)*: Auto-detects installed CLIs (`agy`, `claude`, `codex`, `gemini`, `opencode`) and logs every remote action to `~/.gemini/antigravity-cli/remote-bridge-audit.jsonl`.
- **Always-On Tailscale Resilience**: 8-second Heartbeat, `NWPathMonitor` Wi-Fi ↔ 4G/5G instant wakeup, automatic endpoint failover (`MagicDNS → Tailscale IP → LAN`), Mac `RemoteControlGuard` auto-heal watchdog, and `caffeinate` keep-awake toggle.
- **Built-In ELI5 Walkthrough Video & Smart Pairing**: Bundled 4-chapter onboarding video + 1-tap `agyremote://` deep-link / clipboard pairing.

---

## 3-Step Quick Start

### 1. Install Antigravity CLI & Tailscale on Mac
```bash
curl -fsSL https://antigravity.google/cli/install.sh | bash
```
Install [Tailscale](https://tailscale.com) on both your Mac and iPhone and sign in with the same account.

### 2. Start the Mac Companion Bridge (Zero Dependencies)
```bash
bash bridge/agy-bridge-ctl.sh install
bash bridge/agy-bridge-ctl.sh status
```
This installs a macOS LaunchAgent on port `8765`, generates a 256-bit secret token in `~/.gemini/antigravity-cli/remote-bridge-token`, and prints your Tailscale URL + token.

### 3. Build the iOS App (XcodeGen)
```bash
cd ios
xcodegen generate
open AntigravityRemote.xcodeproj
```
Or build an unsigned `.ipa` for self-signing:
```bash
bash scripts/build-unsigned-ipa.sh
```

---

## Repository Layout

```text
AntigravityRemote/
├── bridge/
│   ├── antigravity_bridge.py     # Zero-dependency Python 3 HTTP+JSON Bridge (PTY, Computer, Multi-CLI, Audit, Guard)
│   ├── agy-bridge-ctl.sh         # macOS LaunchAgent installer & service controller
│   └── test_bridge.py            # Automated Bridge unit tests
├── ios/
│   ├── project.yml               # XcodeGen specification
│   ├── Sources/                  # Pure OLED SwiftUI native iOS app
│   ├── Resources/                # Bundled H.264 walkthrough video & ELI5 illustrations
│   └── Tests/                    # XCTest suite
├── scripts/
│   └── build-unsigned-ipa.sh     # Automated test + Release iphoneos unsigned IPA packager
└── Antigravity-iOS-App-開發全紀錄.md
```

## License

MIT
