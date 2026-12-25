#!/usr/bin/env bash
set -euo pipefail

LABEL="com.zeuik.antigravity.remote-bridge"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
BRIDGE_PY="$(cd "$(dirname "$0")" && pwd)/antigravity_bridge.py"
TOKEN_FILE="$HOME/.gemini/antigravity-cli/remote-bridge-token"
LOG_OUT="$HOME/Library/Logs/AntigravityRemoteBridge.log"
LOG_ERR="$HOME/Library/Logs/AntigravityRemoteBridge.err.log"
PORT="${AGY_BRIDGE_PORT:-8765}"
UID_NUM="$(id -u)"

install_plist() {
  mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
  local py_bin
  py_bin="$(command -v python3)"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$py_bin</string>
        <string>$BRIDGE_PY</string>
        <string>--host</string>
        <string>0.0.0.0</string>
        <string>--port</string>
        <string>$PORT</string>
    </array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key>
        <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$HOME/.local/bin</string>
        <key>PYTHONUNBUFFERED</key>
        <string>1</string>
    </dict>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>$LOG_OUT</string>
    <key>StandardErrorPath</key>
    <string>$LOG_ERR</string>
</dict>
</plist>
EOF
}

cmd="${1:-status}"
case "$cmd" in
  start|install)
    install_plist
    launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
    # bootout 是非同步的；服務還沒卸載完就 bootstrap 會得到 error 5
    for _ in $(seq 50); do
      launchctl print "gui/$UID_NUM/$LABEL" >/dev/null 2>&1 || break
      sleep 0.2
    done
    launchctl bootstrap "gui/$UID_NUM" "$PLIST"
    launchctl kickstart -k "gui/$UID_NUM/$LABEL"
    sleep 1
    "$0" status
    ;;
  stop)
    launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
    echo "Antigravity Remote Bridge 已停止"
    ;;
  restart)
    "$0" start
    ;;
  logs)
    tail -n 40 "$LOG_OUT" "$LOG_ERR" 2>/dev/null || true
    ;;
  status)
    echo "=== LaunchAgent 狀態 ==="
    launchctl print "gui/$UID_NUM/$LABEL" 2>/dev/null | grep -E "state =|pid =" || echo "未執行"
    echo "=== 健康檢查 ==="
    curl -sS "http://127.0.0.1:$PORT/health" || echo "無法連線"
    echo ""
    if [ -f "$TOKEN_FILE" ]; then
      echo "=== 連線金鑰 ==="
      cat "$TOKEN_FILE"
    fi
    if [ -f "$LOG_OUT" ]; then
      echo "=== 啟動網址 ==="
      tail -n 12 "$LOG_OUT"
    fi
    ;;
  *)
    echo "用法: $0 {start|stop|restart|status|logs}"
    exit 1
    ;;
esac
