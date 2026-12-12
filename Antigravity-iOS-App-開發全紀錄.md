# 從零打造原生 Antigravity iOS App：架構設計、踩坑排解與克服全紀錄

> **專案名稱**：Antigravity Remote（獨立專案目錄：`/Users/zeuik/AntigravityRemote`）  
> **目標平台**：iOS 17+（SwiftUI 原生 App，無簽署 IPA 自簽安裝）＋ macOS 伴隨服務（Python 3 標準函式庫 `launchd` 常駐 Bridge）＋ Google Antigravity CLI（`agy 1.5.30`）

---

## 一、起心動念：為什麼要自己做一個原生 Antigravity iOS App？

日常開發時，經常需要在離開 Mac 的情況下，用 iPhone 追蹤正在執行的 Agent 任務、閱讀長篇 Markdown 報告、切換模型下達 `/` Slash 指令，甚至把手機截圖直接傳給 Agent 診斷問題。

雖然 Google Antigravity 已有行動網頁版（`antigravity.google.com`）與 Desktop 2.0 桌面版，但在手機瀏覽器中仍有網址列佔位、本機終端機與專案切換不便、相簿與檔案上傳步驟繁瑣等限制。因此我們決定獨立建立 `/Users/zeuik/AntigravityRemote`，從零打造一套 **100% 原生 SwiftUI 的 Antigravity iOS App**，搭配 **零外部依賴的 Mac Companion Bridge**，透過 **Tailscale** 安全遠端操控整台 Mac 上的 Antigravity。

---

## 二、系統架構：雙層解耦設計

1. **Mac Companion Bridge（`bridge/antigravity_bridge.py`）**
   - 僅使用 Python 3 標準函式庫（`ThreadingHTTPServer`），以 macOS `LaunchAgent`（`com.zeuik.antigravity.remote-bridge`）常駐於背景，並以 `agy-bridge-ctl.sh` 提供 `start / stop / restart / status / logs` 一鍵管理。
   - 全端點受 `X-AGY-Token` 保護，自動偵測本機 IP、Tailscale IP、Tailscale MagicDNS 與 Bonjour（`_agyremote._tcp`）。
   - 提供對話清單、中文對話紀錄與即時狀態串流、Artifacts 產物閱讀、Skills／Plugins／MCP 盤點、`POST /api/upload` 圖片／檔案上傳、`agy` CLI 遠端執行、官方 `agy remote-control` 控制與喚起 Mac Desktop 視窗。

2. **iOS 原生 App（SwiftUI ＋ `xcodegen`）**
   - 純黑 OLED（`#000000`）官方風格，內建 **原生模式**、**Desktop 三欄工作區**（iPad 橫向三欄、iPhone 直向三窗格秒切）與 **內建官方網頁版（`WKWebView`）** 三模式一鍵切換。
   - 完整移植 6 款官方模型（`Gemini 4 Neon / Carbon / Hydrogen`、`Orchestrator`、`Claude Opus/Sonnet 5.5`）＋思考強度、21+ 官方 `/` Slash 指令與 `@` 提及即時浮動面板、原生 `PhotosPicker`／`fileImporter` 上傳與縮圖列、目前 Project 名稱列、專屬 1024×1024 玻璃漸層 `A` 標誌 App Icon，以及原生 Markdown 渲染與文字操作列。

---

## 三、開發過程遇到的 13 個真實問題與克服方式

這套 App 並非一氣呵成，而是在真機實測與自動化測試中連續遭遇並逐一克服了 13 個關鍵問題：

### 問題 1：iOS ATS 阻擋 Tailscale `*.ts.net` 連線
- **現象**：第一版 IPA 裝上 iPhone 連到 `http://your-mac.tailnet.ts.net:8765` 時直接報錯：`The resource could not be loaded because the App Transport Security policy requires the use of a secure connection.`
- **根因**：`Info.plist` 同時寫了 `NSAllowsLocalNetworking: true` 與 `NSAllowsArbitraryLoads: true`。iOS 系統在同時存在這兩個鍵值時，會優先套用 `NSAllowsLocalNetworking` 並忽略 `NSAllowsArbitraryLoads`，而 Tailscale 的 `*.ts.net` 網域不屬於 `.local` 區網，因此被 ATS 攔截。
- **克服方式**：從 `ios/project.yml` 移除 `NSAllowsLocalNetworking`，只保留 `NSAllowsArbitraryLoads: true`，並於每次建置後以 `plutil -extract NSAppTransportSecurity` 自動驗證，Tailscale HTTP 連線立刻暢通。

### 問題 2：初版介面像設定表單，閱讀與操作遠不如官方網頁版
- **現象**：初版使用標準 SwiftUI 淺色 `Form`／`List`，缺乏官方純黑質感與工作流效率。
- **根因**：僅以功能為導向堆疊控制項，未對齊官方 `antigravity.google.com` 與 Desktop 2.0 的視覺系統與互動層級。
- **克服方式**：逐一對照 5 張官方網頁版截圖與 7 張模型／Slash／上傳截圖，建立專屬 `Theme.swift`（`#000000` 純黑底、`#111113` 浮動輸入框、`#1A1A1D` 氣泡、彩色 `A` Logo 與 Gemini 四芒星）與 `OfficialSheets.swift`，1:1 實作實例切換、模型選擇、Add Context、完整 Settings、Plugins 管理、Files Changed Review 與 Queued Messages 卡片，同時整合 Desktop 三欄與內建 `WKWebView` 網頁版。

### 問題 3：Swift 資料模型重構期間的介面欄位不對齊
- **現象**：一口氣補上 5 個官方 Sheet 與 Desktop 三欄後，編譯接連出現 `AGYConversation` 缺少 `pinned`/`starred`/`archived`、`BridgeClient` 方法名（`artifacts` vs `listArtifacts`、`updateConversation` vs `patchConversation`）、`CLILaunchConfig.conversationId` 與 `MCPServerItem` 欄位不一致。
- **根因**：UI 層快速擴充時與底層 `Models.swift`／`BridgeClient.swift` 的既有命名脫節。
- **克服方式**：在 `AGYConversation` 補上 `isPinned`／`isStarred`／`isArchived` 計算屬性，統一所有 View 對 `BridgeClient` 的呼叫簽章，並確保每次改動都必須通過 `AntigravityRemoteTests` 與 `Release` 編譯才打包。

### 問題 4：對話清單全是 UUID，還混入 `tempmediaStorage` 雜項資料夾
- **現象**：連上 Mac Bridge 後，iOS 首頁只看到 `a69b8c6d-...`、`tempmediaStorage` 等看不懂的代號，中文標題與對話內容完全讀不出來。
- **根因**：Bridge 原本假設 `transcript.jsonl` 使用通用的 `role: "user" / "assistant"` 格式，但 Antigravity 真實紀錄使用的是 `type: "USER_INPUT"`（內包 `<USER_REQUEST>...</USER_REQUEST>` 與 `<ADDITIONAL_METADATA>`）以及 `type: "PLANNER_RESPONSE"`；同時掃描 `brain/` 目錄時未過濾沒有 `transcript.jsonl` 的系統暫存資料夾。
- **克服方式**：實作 `_extract_user_request_text()` 精準剝除標籤、改為解析 `USER_INPUT` 與 `PLANNER_RESPONSE`，並規定只列出含有 `.system_generated/logs/transcript.jsonl` 的有效對話資料夾。重啟 Bridge 後，全部中文 Session 標題與 80 則中文訊息立刻正確呈現。

### 問題 5：純文字 Markdown 難以閱讀、程式碼區塊右側截斷
- **現象**：長篇回覆在手機上全擠成純文字，檔案連結顯示成一整串原始 `file:///Users/...` 路徑，且程式碼卡片因套用橫向 `ScrollView` 導致長行直接被右邊界截斷，無法一眼讀完。
- **根因**：直接以原生 `Text(msg.content)` 顯示原始 Markdown 字串，且未針對手機窄螢幕處理程式碼換行與文字選取／複製需求。
- **克服方式**：零外部依賴打造 `MarkdownMessageView.swift`，支援標題、清單、引言線、可捲動表格、官方藍紫底行內程式碼標籤，自動將 `[檔名](file:///...)` 轉為乾淨藍色 `📄 檔名`；`CodeBlockCard` 改為自動換行並附上語言標頭、`@` 引用鍵與綠色 `✓ 已複製` 確認鈕；每則訊息下方補齊一鍵複製、引用回覆、自由選取部分文字視窗、`ShareLink` 分享、讚／倒讚與相對時間（`just now`、`4m ago`）。

### 問題 6：打包腳本 `unzip | grep -q` 觸發 SIGPIPE（Exit 141）與 iCloud 根目錄卡死
- **現象**：建置腳本在 `set -o pipefail` 下執行 `unzip -l ... | grep -q` 偶發回傳 Exit 141 導致後續上傳中斷；另外若對 iCloud Drive 根目錄執行 `ls`，會因 macOS `bird` 同步程序忙碌而卡住。
- **根因**：`grep -q` 找到匹配後立刻關閉 pipe 導致 `unzip` 收到 `SIGPIPE`；iCloud 根目錄列舉會觸發大量雲端目錄元資料查詢。
- **克服方式**：改為直接操作目標子目錄 `.../com~apple~CloudDocs/AntigravityRemote/` 進行覆寫與雙邊 `shasum -a 256` 比對，確保本機與 iCloud Drive 上的 IPA 位元完全一致。

### 問題 7：即時狀態同步後，紅色停止鈕仍卡住長達 5 分鐘
- **現象**：加入每 1.5 秒輪詢後，綠色轉圈執行焦點與步驟數成功即時顯示，但 Agent 已經回完訊息時，右下角紅色停止鈕依然卡住好幾分鐘不切回送出箭頭。
- **根因**：Bridge 原本用 `now - mtime < 300`（5 分鐘）粗略推估是否執行中，且 iOS 端 `isAgentBusy` 仍以舊的 `selectedConversation.isRunning` 做聯集，導致過期狀態蓋過即時狀態。
- **克服方式**：在 Bridge 實作 `_infer_transcript_running()` 直接判讀 `transcript.jsonl` 最後一步——只要最後一步是 `PLANNER_RESPONSE`、`status == "DONE"`、有回覆內容且無待執行 `tool_calls`，就立刻回報 `isRunning = false`（0 秒延遲）；iOS 端同步改以 `liveStatus.isRunning` 為最高優先，紅點立刻精準同步。

### 問題 8：原生頁送出訊息沒有反應（Mac 尚未安裝 `agy` CLI）
- **現象**：在原生 App 送出訊息時沒有觸發 Mac 執行，畫面上也看不出失敗原因。
- **根因**：Mac 上只裝了桌面版 `/Applications/Antigravity.app`，尚未安裝獨立的 `agy` CLI（`which agy` 為空），導致 `POST /api/sessions/start` 回報找不到執行檔，而對話頁原本未將錯誤訊息顯示於輸入框上方。
- **克服方式**：
  1. 在對話頁輸入框上方加入明確的橘色錯誤提示條與「改用網頁版」一鍵切換鈕，不再靜默失敗。
  2. 透過官方腳本 `curl -fsSL https://antigravity.google/cli/install.sh | bash` 安裝 `agy 1.5.30`（`darwin_arm64`）至 `/Users/zeuik/.local/bin/agy`，實測直接承接現有 Google 憑證回覆 `PONG`，重啟 Bridge 後立即偵測成功。

### 問題 9：模型 ID 不符與桌面版對話報錯 `trajectory not found`
- **現象**：裝好 `agy 1.5.30` 後從 iPhone 送出訊息，Mac Bridge 日誌顯示 `HTTP 200`，但 `agy` 行程回傳 `exitCode: 1`：`trajectory not found: a69b8c6d-...`；此外 `agy models` 要求的實際 ID 為 `gemini-4-neon-medium`、`claude-opus-5-5-medium` 等格式，與 UI 顯示名稱略有差異。
- **根因**：`Antigravity.app` 桌面版的對話資料庫與獨立 `agy` CLI 的對話資料庫各自獨立，直接對桌面版 UUID 下 `--conversation` 會查無紀錄。
- **克服方式**：
  1. 在 Bridge 加入 `_resolve_agy_model()` 自動將 UI 模型＋思考強度對應為 `agy 1.5.30` 的標準模型 ID（並將 `yolo` 轉為 `--dangerously-skip-permissions`）。
  2. 加入 `_known_cli_conversation_ids()` 自動判斷：若為 CLI 對話就直接 `--conversation` 續聊；若為桌面版對話，首次自動擷取該對話最近 6 則上下文作為引導、啟動並配對一組專屬 CLI Session ID 維持後續多輪記憶，同時透過記憶體疊加層（不修改 Antigravity 原始日誌）將使用者訊息與 `agy` 回覆即時回傳到同一個 iOS 聊天畫面。

### 問題 10：無介面模式工具權限遭自動拒絕
- **現象**：打通送出與回覆串流後，iPhone 收到 `agy` 回覆：`jetski: no output produced — a tool required the "command" permission that headless mode cannot prompt for, so it was auto-denied.`
- **根因**：無介面 `-p` 模式下沒有互動終端機可跳出授權詢問，原本傳入的 `--mode accept-edits` 會自動拒絕需要執行指令的工具呼叫。
- **克服方式**：在 Bridge 將無介面 `-p` 的預設權限模式調整為 `--mode auto`（並保留 `plan` 與 `yolo` 選項），重啟後實測直接以繁體中文完整回答上下文問題（`exitCode: 0`），且**完全不需重新簽署安裝 iPhone App** 即刻生效。

### 問題 11：訊息卡在 `Queued Messages` 不會自動送出
- **現象**：在對話中送出訊息時，訊息進入 `Queued Messages (1)` 等待佇列後，就算 Agent 已經執行完畢也不會自動送出，必須手動點擊佇列卡片上的 `→` 才能觸發。
- **根因**：一方面 iOS 端的 `isAgentBusy` 同時檢查了未隨對話輪詢更新的 `store.sessions`，導致舊工作階段讓忙碌旗標長期維持 `true`；另一方面 `ContentView` 尚未綁定狀態轉為閒置時的自動出列（auto-dequeue）機制。
- **克服方式**：將 `isAgentBusy` 收斂為以 Mac Bridge 即時回傳的 `liveStatus.isRunning` 為準，並新增 `.onChange(of: isAgentBusy)`——一旦 Agent 結束執行，自動彈出佇列第一則訊息並呼叫 `sendPrompt(forceImmediate: true)` 送出。

### 問題 12：CLI 執行中畫面缺乏即時輸出，且缺齊官方配額／Diff 功能
- **現象**：呼叫 `agy` CLI 執行較長任務時畫面只停在靜態文字「`agy CLI 執行中...`」，且模型選單中的 `View Usage` 與頂部 `files changed [Review]` 尚未串接真實資料。
- **根因**：Bridge 尚未回傳執行中行程的最新 stdout 輸出、缺少逾時保護，且尚未封裝 `agy usage`、`agy agents` 與工作區 `git diff`。
- **克服方式**：
  1. 在 Bridge 新增 `live_focus_for()` 即時串流 `agy` 最新一行輸出，並強制加上 `--print-timeout 180s` 防止單次工具呼叫無限卡死。
  2. 新增 `/api/usage`（對應 `agy usage`，實測成功抓回 Gemini／Claude 週配額與 5 小時配額）、`/api/agents`（對應 `agy agents`）與 `/api/git-diff`（對應 CLI `/diff` 與 Desktop Review，於 iOS 實作綠增紅刪彩色 Diff 檢視器）。

### 問題 13：即時任務清單（`update_steps`）抓不到，且 `+ Add Context` 需全數實作
- **現象**：實測對話同步時 `steps` 恆為 `0`，焦點文字前後還多出雙引號（例如 `"Fixing ..."`）；同時 `+ Add Context` 選單中的 `Folder` 與 `Drive` 僅為靜態文字插入。
- **根因**：檢視 `transcript.jsonl` 原始紀錄後發現，Antigravity 寫入 `update_steps` 時會將 `steps` 陣列再序列化為**內嵌 JSON 字串**，而 `update_focus` 的 `focus` 欄位也帶有額外 JSON 引號；因此單純以 `isinstance(..., list)` 判斷會永遠略過任務清單。
- **克服方式**：
  1. 在 Bridge 加入二次 JSON 解碼與 `_unquote_json_str()`，並同步彙整近期工具呼叫產生可展開的 `Ran commands, edited files >` 操作摘要與完整任務清單卡片（已完成打勾、進行中四點動態指示、待辦空心圓）。
  2. 新增沙盒化的 `/api/fs/list` 端點與 iOS `MacFolderPickerSheet`，讓 `+ Add Context` 的全部 7 項功能（`Files`、`Photos`、`Folder` Mac 資料夾瀏覽與切換工作區、`Mentions`、`Actions`、`Browser`、`Drive` iCloud 檔案瀏覽）全部真實可用。

---

## 四、最終成果與驗證紀錄

- **獨立專案目錄**：`/Users/zeuik/AntigravityRemote`
- **Mac Bridge 驗證**：`test_bridge.py` **3/3 PASS**；端對端 API ＋ `agy 1.5.30` 實測全數通過（含中文 Session、圖片上傳、模型正規化、無介面工具執行、上下文多輪銜接、`/api/usage`、`/api/agents`、`/api/git-diff`、`/api/fs/list` 與即時 `update_steps` 任務清單）
- **iOS 單元測試**：`AntigravityRemoteTests` **5/5 PASS**（Simulator-only），`Release` `iphoneos` 無簽署編譯 `** BUILD SUCCEEDED **`、`BUILD_AND_ICLOUD_UPLOAD=PASS`
- **iCloud Drive 交付產物**：
  - 無簽署 IPA：`AntigravityRemote/AntigravityRemote.ipa`（SHA-256：`338f5625ec5d19161cd06f378f530f5bd166478155cb258e5957f140cdd8822c`）
  - 專屬 1024×1024 App Icon：`AntigravityRemote/AppIcon-1024.png`
  - 本篇完整開發紀錄：`AntigravityRemote/Antigravity-iOS-App-開發全紀錄.md`

回頭看這趟開發過程，真正決定產品能不能用的從來不是把第一個畫面畫出來，而是在真機上一個一個踩進 ATS、JSONL 格式、窄螢幕排版、狀態輪詢延遲、CLI 對話庫隔離與無介面權限模型這些深水區，再把每一個坑逐一變成自動化測試與防呆機制。


---

## 第六階段：借鏡 OpenAB 生態系，打造超越現有上架版本的 Pro 控制台

為了讓 Antigravity Remote 不只是「遠端聊天視窗」，而是真正超越市面上現有遠端開發 App 的口袋級控制中心，我們深度研究了 5 個 `openabdev` 開源專案，將其最核心的 5 大工程能力原生融入 Mac Bridge 與純黑 OLED iOS App（[ProFeaturesView.swift](ios/Sources/ProFeaturesView.swift)）：

1. **互動式遠端 PTY 終端機（借鏡 `openab-pty`）**：
   - Mac Bridge 以 Python 標準庫 `pty.openpty()` + `select.select` 背景讀取執行緒建立真實互動 `zsh`，零第三方相依。
   - iPhone 端提供手機專用快捷鍵列（`Ctrl+C`、`Tab`、`Clear`、`git status`、`ls -la`、`pwd`），隨時與 Agent 共用同一台 Mac 工作目錄。
2. **Mac 即時螢幕預覽與 Observe／Owner 安全模式（借鏡 `openab-computer`）**：
   - 新增 `GET /api/computer/screenshot`（透過 macOS `screencapture` + `sips` 壓縮至 1280px 快速傳回）與 `GET /api/computer/sysinfo`（CPU 負載、記憶體、磁碟、電池、前景 App）。
   - 明確區分 **Observe（唯讀監看）** 與 **Owner（完整控制）** 安全權限：切到 Observe 時，Bridge 會以 HTTP `403` 自動封鎖 PTY、快捷動作與桌面控制並寫入稽核日誌。
3. **多機艦隊管理（借鏡 `studio`）**：
   - 支援在 iPhone 儲存多台 Mac／Linux Bridge 主機，一鍵測速（Ping ms）並自由切換目標主機。
4. **多 CLI 引擎 Broker（借鏡 `openab`）**：
   - Mac Bridge 自動偵測本機已安裝的編碼 CLI（實測偵測到 `agy`、`claude`、`codex`，亦支援 `gemini`、`opencode`），iOS 端可直接切換執行引擎。
5. **安全稽核日誌（借鏡 `openab-sb`）**：
   - 所有遠端啟動、PTY 指令、螢幕擷取與權限封鎖皆寫入 `~/.gemini/antigravity-cli/remote-bridge-audit.jsonl`，可於 iPhone 即時檢視。

### 踩坑紀錄 #14：頂部列重複圖示與 SwiftUI 型別檢查
- **現象**：實機截圖發現對話頂部列出現兩個相同的教學播放圖示；此外 `ProFeaturesView.swift` 在 `ForEach` 內嵌較多三元運算時觸發 Swift 編譯器型別檢查逾時。
- **解法**：將 `homeTopBar` 與 `conversationTopBar` 全面去重（各保留 1 個藍色 `▶` 教學影片與 1 個綠色 `>_` Pro 控制台），並將引擎列抽出獨立函式 `engineRow(_:)`；重跑 `AntigravityRemoteTests` **7/7 PASS**、Release `iphoneos` 建置成功。

---

## 第七階段：安全審查、雙 Repo 開源上線與 GitHub Pages Landing Site

1. **開源前安全掃描**：全面掃描原始碼與紀錄檔，確認零 Token 外洩，並將預設 `@AppStorage` 與測試中的私人 Tailscale 主機名稱／IP 去識別化為通用範例，確保開源倉庫乾淨安全。
2. **主程式開源發佈**：建立並推送至 [`https://github.com/zeuikli/antigravity-remote`](https://github.com/zeuikli/antigravity-remote)（涵蓋純黑 OLED SwiftUI iOS App、零相依 Python Mac Bridge、LaunchAgent 腳本、內建導引影片與完整開發全紀錄）。
3. **雙語 Landing Site（借鏡 `openab-site`）**：獨立建立零建置靜態網站倉庫 [`https://github.com/zeuikli/antigravity-remote-site`](https://github.com/zeuikli/antigravity-remote-site)，支援中英自動語系偵測（`/` 英文、`/zh/` 繁體中文）、純黑 OLED 漸層視覺、架構圖、四步驟視覺導覽與 3 步驟快速安裝指令，並直接啟用 **GitHub Pages（HTTPS）**：
   - **正式官網**：[`https://zeuikli.github.io/antigravity-remote-site/`](https://zeuikli.github.io/antigravity-remote-site/)
   - **繁體中文官網**：[`https://zeuikli.github.io/antigravity-remote-site/zh/`](https://zeuikli.github.io/antigravity-remote-site/zh/)


---

## 第八階段：真機深度打磨、純 Antigravity Desktop + ELI5 化與關鍵效能突破

在實機（iPhone + MacBook Pro）長期壓測與逐頁截圖對照官方網頁版後，我們又一口氣解決了 6 個高影響力的真實體驗問題，並全面收斂為純 **Antigravity Desktop** 視覺與白話 **ELI5** 調性：

### 踩坑紀錄 #15：LaunchAgent 背景服務找不到 `screencapture`（`Errno 2`）
- **現象**：在 iPhone 點「拍一張」擷取 Mac 桌面時，Bridge 回報 `伺服器錯誤 (400): [Errno 2] No such file or directory: 'screencapture'`。
- **根因**：macOS LaunchAgent 背景執行環境的預設 `PATH` 不包含 `/usr/sbin`。
- **解法**：在 [antigravity_bridge.py](bridge/antigravity_bridge.py) 中改為明確解析絕對路徑 `/usr/sbin/screencapture` 與 `/usr/bin/sips`，並針對未授權螢幕錄製權限的情況提供白話引導說明。

### 踩坑紀錄 #16：`agy -p` 卡死在 `Reading additional input from stdin...` 長達 180 秒
- **現象**：從 iPhone 送出訊息後，狀態列長時間卡在 `agy: Reading additional input from stdin...`，直到逾時才失敗。
- **根因**：Bridge 啟動子行程時設定了 `stdin=subprocess.PIPE` 卻未關閉，導致無頭模式（`-p` / `exec` / `run`）的 `agy` 偵測到非 TTY 的開放管線，持續等待標準輸入 EOF。
- **解法**：對無頭單次執行模式改傳 `stdin=subprocess.DEVNULL`。實測重跑 `/api/sessions/start`，回應時間從卡死 180 秒直接降至 **4.32 秒**（`STATUS: completed`）。

### 踩坑紀錄 #17：對話清單出現內部 Subagent UUID
- **現象**：對話清單夾雜多筆 `16a30dbe-0fe0-...` 等純 UUID 項目。
- **根因**：Antigravity 內部子代理（subagent）工作階段以 `SYSTEM_MESSAGE` 開頭，沒有任何 `USER_INPUT`。
- **解法**：在 `list_local_brain_conversations()` 僅收錄具備真實使用者輸入的對話，過濾所有內部子代理工作階段，清單瞬間乾淨俐落。

### 踩坑紀錄 #18：跨端訊息排序錯置與已完成的舊進度卡卡在最下方
- **現象**：手機端送出訊息與網頁／桌面端回覆交替出現時排序不符；且回覆結束後，上一輪的 `Ran commands...` 與舊 Task 清單仍停留在最新回覆下方。
- **解法**：
  1. 在 Bridge 新增 `merge_messages_chronologically()`，嚴格依 ISO-8601 時間戳合併並去重，完全對齊網頁版時間順序。
  2. 在 `read_conversation_live_meta()` 遇到新一則 `USER_INPUT` 時立即重置當輪進度，且回覆完成（`isRunning == False`）時自動隱藏舊進度卡。
  3. 在 iOS 端（[ContentView.swift](ios/Sources/ContentView.swift)）將使用者泡泡中的 `Uploaded files:` 本機長路徑美化為精巧的 `📎 檔名` 附件膠囊。

### 介面與官網同步進化（Antigravity Desktop + ELI5）
- **純 Antigravity Desktop + ELI5 工具箱**（[ProFeaturesView.swift](ios/Sources/ProFeaturesView.swift)）：移除所有第三方專案術語，統一為「**Antigravity 工具箱**」（終端機／Mac 畫面／切換電腦／引擎與紀錄），修正左上角 `Ow\nner` 斷行改為單行 `● 可操作` / `● 唯讀`（`只看不改` vs `允許操作`），修正首頁模式膠囊與無效 SF Symbol，並補齊「新增 Mac 電腦」欄位標題。
- **GitHub Pages 官網 + 雙語 Dev Notes**：
  - 上線中英文 **Dev Notes（開發日誌）** 專頁（[`/notes/`](https://zeuikli.github.io/antigravity-remote-site/notes/)、[`/zh/notes/`](https://zeuikli.github.io/antigravity-remote-site/zh/notes/)）。
  - 修正手機版頂部導覽列換行問題，並將安裝教學改版為 4 張白話 ELI5 卡片，每張皆附橫向可滑動 `<pre><code>` 與一鍵「複製指令」按鈕。
- **最新驗證紀錄**：`test_bridge.py` **3/3 PASS**、`AntigravityRemoteTests` **7/7 PASS**、Release `iphoneos` 建置成功，最新 IPA SHA-256 `7ee5ff7ef56befaa278e1d9149d54951fdb507c169c130071b64fe3fec170eec` 已同步至 iCloud Drive。
