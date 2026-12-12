#!/usr/bin/env python3
"""Antigravity Remote Bridge — Mac companion server for the AntigravityRemote iOS App.

Exposes a token-authenticated HTTP+JSON API over LAN / Tailscale / tunnel that bridges:
  1. Official Antigravity ConversationService (Connect HTTP+JSON via ANTIGRAVITY_LS_ADDRESS)
     with local read-only fallback to ~/.gemini/antigravity/brain/ transcripts & artifacts.
  2. Official Antigravity CLI (`agy`) runner supporting all documented flags, slash commands,
     interactive stdin, live output polling, and cancellation.
  3. Official Remote Control daemon controls (`agy remote-control start|status|stop`).
  4. Customizations & Settings (`~/.gemini/antigravity-cli/settings.json`, skills, plugins, MCP).
  5. Optional Bonjour/mDNS advertisement (`_agyremote._tcp`) on macOS for zero-config discovery.

Zero third-party dependencies (pure Python 3 standard library).
"""

from __future__ import annotations

import argparse
import base64
import datetime
import fcntl
import hmac
import json
import os
import pathlib
import pty
import re
import secrets
import select
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import termios
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any

HOME = pathlib.Path.home()
AGY_DIR = HOME / ".gemini" / "antigravity"
AGY_CLI_DIR = HOME / ".gemini" / "antigravity-cli"
CLI_SETTINGS_PATH = AGY_CLI_DIR / "settings.json"
BRIDGE_TOKEN_PATH = AGY_CLI_DIR / "remote-bridge-token"
AUDIT_LOG_PATH = AGY_CLI_DIR / "remote-bridge-audit.jsonl"
BRAIN_DIR = AGY_DIR / "brain"

SLASH_COMMANDS: list[dict[str, str]] = [
    {"command": "/plan", "category": "Workflow", "description": "先產出結構化執行計畫再動手改碼"},
    {"command": "/grill-me", "category": "Workflow", "description": "一題一題互動訪談釐清需求與邊界條件"},
    {"command": "/boost", "category": "Workflow", "description": "啟動多角度深度推理與嚴謹驗證"},
    {"command": "/goal", "category": "Workflow", "description": "長任務模式，持續執行直到目標完全達成"},
    {"command": "/teamwork", "category": "Workflow", "description": "多代理協作處理大型專案"},
    {"command": "/agents", "category": "Workflow", "description": "開啟 Agent Manager 檢視與管理子代理"},
    {"command": "/compact", "category": "Session", "description": "壓縮對話上下文釋放 token 視窗"},
    {"command": "/context", "category": "Session", "description": "檢視目前上下文 token 用量與載入檔案"},
    {"command": "/btw", "category": "Session", "description": "快速旁支提問，不污染主任務脈絡"},
    {"command": "/rewind", "category": "Session", "description": "回退對話步驟或復原近期檔案異動"},
    {"command": "/undo", "category": "Session", "description": "復原上一筆檔案修改"},
    {"command": "/remote-control", "category": "Remote", "description": "開啟目前工作階段的官方 Remote Control"},
    {"command": "/remote-control off", "category": "Remote", "description": "關閉目前工作階段的 Remote Control"},
    {"command": "/schedule", "category": "Automation", "description": "建立定時排程或一次性計時任務"},
    {"command": "/browser", "category": "Tools", "description": "啟動瀏覽器自動化操作網頁"},
    {"command": "/learn", "category": "Custom", "description": "將本次修正持久化為規則／技能"},
    {"command": "/config", "category": "System", "description": "開啟設定介面"},
    {"command": "/permissions", "category": "System", "description": "管理終端機與檔案權限白名單"},
    {"command": "/antigravity-guide", "category": "Docs", "description": "查詢 Antigravity 官方使用手冊"},
    {"command": "/agy-customizations", "category": "Docs", "description": "查詢 Skills / Rules / Plugins / MCP 指南"},
]


def find_agy_binary() -> str | None:
    env_bin = os.environ.get("AGY_BINARY")
    if env_bin and os.path.isfile(env_bin) and os.access(env_bin, os.X_OK):
        return env_bin
    for candidate in (
        shutil.which("agy"),
        "/opt/homebrew/bin/agy",
        "/usr/local/bin/agy",
        str(HOME / ".local" / "bin" / "agy"),
        "/Applications/Antigravity.app/Contents/Resources/app/bin/agy",
    ):
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None


def _find_cli_binary(name: str, extra_paths: tuple[str, ...] = ()) -> str | None:
    if name == "agy":
        return find_agy_binary()
    candidates = [
        shutil.which(name),
        f"/opt/homebrew/bin/{name}",
        f"/usr/local/bin/{name}",
        str(HOME / ".local" / "bin" / name),
        str(HOME / ".opencode" / "bin" / name),
        str(HOME / ".npm-global" / "bin" / name),
        *extra_paths,
    ]
    for c in candidates:
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    return None


def detect_coding_clis() -> list[dict[str, Any]]:
    """Multi-CLI Agent Broker (inspired by openab): detects installed coding CLIs on Mac."""
    specs = [
        ("agy", "Antigravity CLI", "Google Antigravity 官方引擎 (支援 ACP / 對話續接 / 工具)"),
        ("claude", "Claude Code", "Anthropic Claude Code CLI"),
        ("codex", "OpenAI Codex", "OpenAI Codex CLI"),
        ("gemini", "Gemini CLI", "Google Gemini CLI"),
        ("opencode", "OpenCode", "OpenCode 多模型終端機引擎"),
    ]
    out: list[dict[str, Any]] = []
    for eid, name, desc in specs:
        path = _find_cli_binary(eid)
        out.append({
            "id": eid,
            "name": name,
            "description": desc,
            "installed": bool(path),
            "path": path or "",
        })
    return out


def load_or_create_token(explicit_token: str | None) -> str:
    if explicit_token:
        return explicit_token.strip()
    env_tok = os.environ.get("AGY_BRIDGE_TOKEN", "").strip()
    if env_tok:
        return env_tok
    if BRIDGE_TOKEN_PATH.exists():
        tok = BRIDGE_TOKEN_PATH.read_text(encoding="utf-8").strip()
        if tok:
            return tok
    AGY_CLI_DIR.mkdir(parents=True, exist_ok=True)
    tok = secrets.token_urlsafe(24)
    BRIDGE_TOKEN_PATH.write_text(tok + "\n", encoding="utf-8")
    os.chmod(BRIDGE_TOKEN_PATH, 0o600)
    return tok


def tailscale_info() -> dict[str, Any]:
    """Detects local Tailscale IPv4 and MagicDNS hostname if Tailscale is running."""
    ts_bin = shutil.which("tailscale") or "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
    ip = None
    dns = None
    if os.path.isfile(ts_bin) and os.access(ts_bin, os.X_OK):
        try:
            r = subprocess.run([ts_bin, "ip", "-4"], capture_output=True, text=True, timeout=3)
            if r.returncode == 0:
                ip = r.stdout.strip().splitlines()[0].strip() if r.stdout.strip() else None
        except Exception:
            pass
        try:
            r = subprocess.run([ts_bin, "status", "--json"], capture_output=True, text=True, timeout=3)
            if r.returncode == 0:
                st = json.loads(r.stdout)
                dns_raw = ((st.get("Self") or {}).get("DNSName") or "").rstrip(".")
                if dns_raw:
                    dns = dns_raw
        except Exception:
            pass
    if not ip:
        for addr in local_ip_addresses():
            if addr.startswith("100."):
                ip = addr
                break
    return {"ip": ip, "dnsName": dns}


def local_ip_addresses() -> list[str]:
    ips: list[str] = []
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        if ip and ip not in ips:
            ips.append(ip)
    except OSError:
        pass
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if ip and not ip.startswith("127.") and ip not in ips:
                ips.append(ip)
    except OSError:
        pass
    return ips


class SessionManager:
    """Manages live `agy` CLI processes with ring-buffered output and stdin piping."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._sessions: dict[str, dict[str, Any]] = {}
        self._cli_conv_ids_cache: tuple[float, set[str]] = (0.0, set())
        # In-memory overlay of Bridge-executed CLI turns per conversationId so replies
        # appear immediately in the iOS chat stream without touching Antigravity's own logs.
        self._overlay_msgs: dict[str, list[dict[str, Any]]] = {}
        # Maps a Desktop conversationId -> paired agy CLI conversationId for multi-turn memory.
        self._paired_cli_conv: dict[str, str] = {}

    def _known_cli_conversation_ids(self) -> set[str]:
        now = time.time()
        ts, cached = self._cli_conv_ids_cache
        if now - ts < 10.0:
            return cached
        agy = find_agy_binary()
        ids: set[str] = set()
        if agy:
            try:
                out = subprocess.check_output([agy, "conversations", "list"], text=True, timeout=6, stderr=subprocess.DEVNULL)
                for line in out.splitlines():
                    parts = line.strip().split()
                    if parts and len(parts[0]) == 36 and parts[0].count("-") == 4:
                        ids.add(parts[0])
            except Exception:
                pass
        self._cli_conv_ids_cache = (now, ids)
        return ids

    def _newest_cli_conversation_id(self) -> str | None:
        agy = find_agy_binary()
        if not agy:
            return None
        try:
            out = subprocess.check_output([agy, "conversations", "list"], text=True, timeout=6, stderr=subprocess.DEVNULL)
            for line in out.splitlines():
                parts = line.strip().split()
                if parts and len(parts[0]) == 36 and parts[0].count("-") == 4:
                    return parts[0]
        except Exception:
            pass
        return None

    def overlay_messages(self, conv_id: str) -> list[dict[str, Any]]:
        with self._lock:
            return list(self._overlay_msgs.get(conv_id, []))

    def live_focus_for(self, conv_id: str) -> str:
        with self._lock:
            for r in self._sessions.values():
                if r["status"] == "running" and r.get("targetConvId") == conv_id:
                    for line in reversed(r["output"][-10:]):
                        clean = line.strip()
                        if clean:
                            return f"agy: {clean[:90]}"
                    return "agy CLI 執行中..."
        return ""

    def has_running_for(self, conv_id: str) -> bool:
        with self._lock:
            return any(r["status"] == "running" and r.get("targetConvId") == conv_id for r in self._sessions.values())

    @staticmethod
    def _resolve_agy_model(raw_model: str, raw_effort: str) -> str:
        m = raw_model.strip().lower().replace(".", "-")
        e = raw_effort.strip().lower()
        if e == "max":
            e = "xhigh"
        if e not in ("low", "medium", "high", "xhigh"):
            e = "medium"
        if m in ("orchestrator", "gemini-pro-orchestrator-neon"):
            return "gemini-pro-orchestrator-neon"
        if m in ("claude-opus-5-5", "claude-sonnet-5-5"):
            return f"{m}-{'high' if e == 'xhigh' else e}"
        if m in ("auto", ""):
            return ""
        return m

    def build_cli_args(self, payload: dict[str, Any]) -> list[str]:
        engine = str(payload.get("engine") or "agy").strip().lower()
        prompt = (payload.get("prompt") or "").strip()
        if engine != "agy":
            binary = _find_cli_binary(engine)
            if not binary:
                raise FileNotFoundError(f"找不到 `{engine}` CLI 執行檔，請確認已安裝於 Mac。")
            if engine == "claude":
                return [binary, "-p", prompt] if prompt else [binary]
            if engine == "codex":
                return [binary, "exec", prompt] if prompt else [binary]
            if engine == "gemini":
                return [binary, "-p", prompt] if prompt else [binary]
            if engine == "opencode":
                return [binary, "run", prompt] if prompt else [binary]
            raise ValueError(f"不支援的 CLI 引擎：{engine}")
        agy = find_agy_binary()
        if not agy:
            raise FileNotFoundError(
                "找不到 `agy` CLI 執行檔。請先安裝 Antigravity CLI，或以 AGY_BINARY=/path/to/agy 指定路徑。"
            )
        cmd = [agy]
        if payload.get("resumeLast"):
            cmd.append("-c")
        cid = str(payload.get("conversationId") or "").strip()
        known = self._known_cli_conversation_ids()
        effective_cid = cid if cid in known else self._paired_cli_conv.get(cid, "")
        if effective_cid:
            cmd.extend(["--conversation", effective_cid])
        resolved_model = self._resolve_agy_model(
            str(payload.get("model") or ""),
            str(payload.get("effort") or ""),
        )
        if resolved_model:
            cmd.extend(["--model", resolved_model])
        if payload.get("effort"):
            eff = str(payload["effort"]).strip().lower()
            if eff in ("none", "low", "medium", "high", "xhigh", "max"):
                cmd.extend(["--effort", eff])
        if payload.get("mode"):
            mode = str(payload["mode"]).strip().lower()
            if mode == "yolo":
                cmd.append("--dangerously-skip-permissions")
            elif mode == "accept-edits":
                # In headless `-p` print mode, `accept-edits` auto-denies tool commands because
                # there is no interactive terminal prompt; use `auto` so read/inspect tools work.
                cmd.extend(["--mode", "auto"])
            elif mode in ("auto", "plan"):
                cmd.extend(["--mode", mode])
        if payload.get("agent"):
            cmd.extend(["--agent", str(payload["agent"])])
        if payload.get("sandbox"):
            cmd.append("--sandbox")
        if payload.get("dangerouslySkipPermissions"):
            cmd.append("--dangerously-skip-permissions")
        if payload.get("remoteControl"):
            cmd.append("--remote-control")
        if payload.get("disableSlashCommands"):
            cmd.append("--disable-slash-commands")
        if payload.get("outputFormat"):
            cmd.extend(["--output-format", str(payload["outputFormat"])])
        for d in payload.get("addDirs") or []:
            if str(d).strip():
                cmd.extend(["--add-dir", str(d).strip()])
        prompt = (payload.get("prompt") or "").strip()
        if prompt:
            # Guard headless print mode so a stuck tool never hangs forever.
            cmd.extend(["--print-timeout", "180s"])
            # First turn bridged from a Desktop conversation: seed recent context so agy understands the thread.
            if cid and not effective_cid:
                recent = read_conversation_transcript(cid, limit=6)
                if recent:
                    ctx_lines = [f"{m['role']}: {m['content'][:300]}" for m in recent]
                    prompt = (
                        "[Context from recent Antigravity Desktop conversation]\n"
                        + "\n".join(ctx_lines)
                        + f"\n\n[New user message]\n{prompt}"
                    )
            cmd.extend(["-p", prompt])
        return cmd

    def start(self, payload: dict[str, Any]) -> dict[str, Any]:
        cmd = self.build_cli_args(payload)
        cwd = str(payload.get("cwd") or "").strip()
        if not cwd or not os.path.isdir(cwd):
            default_proj = str(HOME / "stoat-keyboard")
            cwd = default_proj if os.path.isdir(default_proj) else str(HOME)
        sid = uuid.uuid4().hex[:12]
        target_cid = str(payload.get("conversationId") or "").strip()
        prompt_text = str(payload.get("prompt") or "").strip()
        now_iso = datetime.datetime.now(datetime.timezone.utc).isoformat()
        is_headless_print = "-p" in cmd or "exec" in cmd or "run" in cmd
        proc = subprocess.Popen(
            cmd,
            cwd=cwd,
            stdin=subprocess.DEVNULL if is_headless_print else subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
            start_new_session=True,
        )
        rec: dict[str, Any] = {
            "id": sid,
            "command": cmd,
            "cwd": cwd,
            "pid": proc.pid,
            "status": "running",
            "exitCode": None,
            "createdAt": now_iso,
            "output": [],
            "targetConvId": target_cid,
            "_proc": proc,
        }
        with self._lock:
            self._sessions[sid] = rec
            if target_cid and prompt_text and target_cid not in self._known_cli_conversation_ids():
                self._overlay_msgs.setdefault(target_cid, []).append({
                    "role": "user",
                    "content": prompt_text[:4000],
                    "timestamp": now_iso,
                })

        def reader() -> None:
            assert proc.stdout is not None
            try:
                for line in proc.stdout:
                    with self._lock:
                        rec["output"].append(line)
                        if len(rec["output"]) > 4000:
                            rec["output"] = rec["output"][-3000:]
            finally:
                rc = proc.wait()
                done_iso = datetime.datetime.now(datetime.timezone.utc).isoformat()
                # If this was the first bridged turn for a Desktop conversation, pair it with the newly created CLI conversation.
                if target_cid and target_cid not in self._known_cli_conversation_ids() and target_cid not in self._paired_cli_conv:
                    self._cli_conv_ids_cache = (0.0, set())
                    newest = self._newest_cli_conversation_id()
                    if newest:
                        self._paired_cli_conv[target_cid] = newest
                with self._lock:
                    rec["exitCode"] = rc
                    if rec["status"] == "running":
                        rec["status"] = "completed" if rc == 0 else "failed"
                    reply_txt = "".join(rec["output"]).strip()
                    if target_cid and reply_txt and target_cid not in self._known_cli_conversation_ids():
                        self._overlay_msgs.setdefault(target_cid, []).append({
                            "role": "assistant",
                            "content": reply_txt[:4000],
                            "timestamp": done_iso,
                        })

        threading.Thread(target=reader, daemon=True).start()
        return self._public(rec)

    def send_input(self, sid: str, text: str) -> dict[str, Any]:
        with self._lock:
            rec = self._sessions.get(sid)
            if not rec:
                raise KeyError(sid)
            proc: subprocess.Popen[str] = rec["_proc"]
            if proc.poll() is not None or proc.stdin is None:
                raise RuntimeError("工作階段已結束，無法再送入輸入。")
            proc.stdin.write(text if text.endswith("\n") else text + "\n")
            proc.stdin.flush()
            return self._public(rec)

    def cancel(self, sid: str) -> dict[str, Any]:
        with self._lock:
            rec = self._sessions.get(sid)
            if not rec:
                raise KeyError(sid)
            proc: subprocess.Popen[str] = rec["_proc"]
            if proc.poll() is None:
                try:
                    os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
                except OSError:
                    proc.terminate()
                rec["status"] = "cancelled"
            return self._public(rec)

    def list_all(self) -> list[dict[str, Any]]:
        with self._lock:
            items = [self._public(r, tail=60) for r in self._sessions.values()]
        items.sort(key=lambda x: x["createdAt"], reverse=True)
        return items

    def get(self, sid: str) -> dict[str, Any]:
        with self._lock:
            rec = self._sessions.get(sid)
            if not rec:
                raise KeyError(sid)
            return self._public(rec, tail=1500)

    @staticmethod
    def _public(rec: dict[str, Any], tail: int = 200) -> dict[str, Any]:
        out_lines = rec["output"][-tail:]
        return {
            "id": rec["id"],
            "command": rec["command"],
            "cwd": rec["cwd"],
            "pid": rec["pid"],
            "status": rec["status"],
            "exitCode": rec["exitCode"],
            "createdAt": rec["createdAt"],
            "output": "".join(out_lines),
            "lineCount": len(rec["output"]),
        }


def call_conversation_service(method: str, body: dict[str, Any]) -> dict[str, Any] | None:
    """Calls documented Antigravity ConversationService over Connect HTTP+JSON if configured."""
    addr = os.environ.get("ANTIGRAVITY_LS_ADDRESS", "").strip()
    csrf = os.environ.get("ANTIGRAVITY_CSRF_TOKEN", "").strip()
    if not addr or not csrf:
        return None
    url = f"http://{addr}/product.v1.ConversationService/{method}"
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Connect-Protocol-Version": "1",
            "x-antigravity-csrf-token": csrf,
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=15) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _extract_user_request_text(raw: str) -> str:
    """Strips <USER_REQUEST> and <ADDITIONAL_METADATA> wrappers from Antigravity transcript entries."""
    text = raw.strip()
    start_tag = "<USER_REQUEST>"
    end_tag = "</USER_REQUEST>"
    if start_tag in text and end_tag in text:
        s = text.find(start_tag) + len(start_tag)
        e = text.find(end_tag, s)
        if e > s:
            return text[s:e].strip()
    if "<ADDITIONAL_METADATA>" in text:
        text = text.split("<ADDITIONAL_METADATA>", 1)[0].strip()
    return text


def _infer_transcript_running(tpath: pathlib.Path, tail_lines: list[str]) -> bool:
    """Accurately determines whether an Antigravity conversation is actively running
    by inspecting the last step of transcript.jsonl rather than a blind 5-minute timeout."""
    try:
        age = time.time() - tpath.stat().st_mtime
    except OSError:
        return False
    if age > 120:
        return False
    for raw in reversed(tail_lines):
        raw = raw.strip()
        if not raw:
            continue
        try:
            obj = json.loads(raw)
        except json.JSONDecodeError:
            continue
        t = obj.get("type")
        status = obj.get("status")
        # If the agent just delivered a final visible reply with no pending tool calls, it is IDLE immediately.
        if t == "PLANNER_RESPONSE" and status == "DONE" and obj.get("content") and not obj.get("tool_calls"):
            return False
        # Otherwise (USER_INPUT, GENERIC tool result, or PLANNER_RESPONSE with tool_calls/IN_PROGRESS)
        return age < 90
    return False


def list_local_brain_conversations(limit: int = 40) -> list[dict[str, Any]]:
    """Read-only fallback listing from ~/.gemini/antigravity/brain/ with Chinese title & transcript parsing."""
    if not BRAIN_DIR.is_dir():
        return []
    entries: list[tuple[float, dict[str, Any]]] = []
    for child in BRAIN_DIR.iterdir():
        if not child.is_dir() or child.name.startswith("."):
            continue
        tpath = child / ".system_generated" / "logs" / "transcript.jsonl"
        # Skip non-conversation helper folders such as tempmediaStorage
        if not tpath.is_file():
            continue
        mtime = tpath.stat().st_mtime
        summary = ""
        has_user_input = False
        tail_lines: list[str] = []
        try:
            with tpath.open(encoding="utf-8", errors="replace") as f:
                lines = f.readlines()
            tail_lines = lines[-10:]
            for line in lines[:40]:
                obj = json.loads(line)
                t = obj.get("type")
                role = obj.get("role")
                if t == "USER_INPUT" or role == "user":
                    raw = str(obj.get("content", ""))
                    clean = _extract_user_request_text(raw).replace("\n", " ").strip()
                    if clean:
                        summary = clean[:80]
                        has_user_input = True
                        break
        except Exception:
            pass
        # Skip internal subagent / system-only sessions that have no direct user prompt
        if not has_user_input:
            continue
        is_running = _infer_transcript_running(tpath, tail_lines)
        entries.append((
            mtime,
            {
                "id": child.name,
                "annotations": {"title": summary, "pinned": False, "starred": False, "archived": False, "tags": []},
                "state": {
                    "summary": summary,
                    "runState": "RUN_STATE_RUNNING" if is_running else "RUN_STATE_IDLE",
                    "updateTime": datetime.datetime.fromtimestamp(mtime, tz=datetime.timezone.utc).isoformat(),
                },
                "source": "local_brain",
            },
        ))
    entries.sort(key=lambda x: x[0], reverse=True)
    return [item for _, item in entries[:limit]]


def _parse_iso_ts(ts: str) -> float:
    s = (ts or "").strip()
    if not s:
        return 0.0
    try:
        if s.endswith("Z"):
            s = s[:-1] + "+00:00"
        return datetime.datetime.fromisoformat(s).timestamp()
    except Exception:
        return 0.0


def merge_messages_chronologically(
    base_msgs: list[dict[str, Any]],
    extra_msgs: list[dict[str, Any]],
    limit: int = 80,
) -> list[dict[str, Any]]:
    """Merges transcript messages and Bridge overlay messages in exact chronological order (Web parity)."""
    tagged: list[tuple[float, int, dict[str, Any]]] = []
    seq = 0
    for m in base_msgs:
        tagged.append((_parse_iso_ts(str(m.get("timestamp", ""))), seq, m))
        seq += 1
    for m in extra_msgs:
        tagged.append((_parse_iso_ts(str(m.get("timestamp", ""))), seq, m))
        seq += 1
    tagged.sort(key=lambda item: (item[0], item[1]))
    deduped: list[dict[str, Any]] = []
    for ts_val, _, m in tagged:
        if deduped:
            prev = deduped[-1]
            if (
                prev.get("role") == m.get("role")
                and str(prev.get("content", ""))[:120] == str(m.get("content", ""))[:120]
                and abs(ts_val - _parse_iso_ts(str(prev.get("timestamp", "")))) < 5.0
            ):
                continue
        deduped.append(m)
    return deduped[-limit:]


def read_conversation_transcript(conv_id: str, limit: int = 80) -> list[dict[str, Any]]:
    tpath = BRAIN_DIR / conv_id / ".system_generated" / "logs" / "transcript.jsonl"
    if not tpath.is_file():
        return []
    msgs: list[dict[str, Any]] = []
    with tpath.open(encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except json.JSONDecodeError:
                continue
            t = obj.get("type")
            role = obj.get("role")
            ts = str(obj.get("created_at") or obj.get("timestamp") or "")
            if t == "USER_INPUT" or role == "user":
                raw = obj.get("content", "")
                if isinstance(raw, list):
                    raw = "\n".join(str(x.get("text", x)) if isinstance(x, dict) else str(x) for x in raw)
                clean = _extract_user_request_text(str(raw))
                if clean:
                    msgs.append({
                        "role": "user",
                        "content": clean[:4000],
                        "timestamp": ts,
                    })
            elif t == "PLANNER_RESPONSE" or role == "assistant":
                raw = obj.get("content", "")
                if isinstance(raw, list):
                    raw = "\n".join(str(x.get("text", x)) if isinstance(x, dict) else str(x) for x in raw)
                clean = str(raw).strip()
                if clean:
                    msgs.append({
                        "role": "assistant",
                        "content": clean[:4000],
                        "timestamp": ts,
                    })
    return msgs[-limit:]


def _unquote_json_str(val: Any) -> str:
    s = str(val or "").strip()
    if len(s) >= 2 and s[0] == '"' and s[-1] == '"':
        try:
            decoded = json.loads(s)
            if isinstance(decoded, str):
                return decoded.strip()
        except Exception:
            pass
    return s


def read_conversation_live_meta(conv_id: str) -> dict[str, Any]:
    """Extracts live focus status, latest steps checklist, recent tool summary, and running state."""
    tpath = BRAIN_DIR / conv_id / ".system_generated" / "logs" / "transcript.jsonl"
    if not tpath.is_file():
        return {"isRunning": False, "currentFocus": "", "lastModel": "", "totalSteps": 0, "steps": [], "recentActivity": "", "recentTools": []}
    is_running = False
    current_focus = ""
    last_model = ""
    steps: list[dict[str, str]] = []
    total_steps = 0
    tool_kinds: set[str] = set()
    recent_tools: list[str] = []
    try:
        with tpath.open(encoding="utf-8", errors="replace") as f:
            tail = f.readlines()[-160:]
        is_running = _infer_transcript_running(tpath, tail[-10:])
        for line in tail:
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except json.JSONDecodeError:
                continue
            total_steps = max(total_steps, int(obj.get("step_index") or 0))
            if obj.get("model"):
                last_model = str(obj["model"])
            # Reset per-turn progress whenever a new user message starts
            if obj.get("type") == "USER_INPUT" or obj.get("role") == "user":
                current_focus = ""
                steps = []
                tool_kinds.clear()
                recent_tools = []
                continue
            for tc in obj.get("tool_calls") or []:
                name = str(tc.get("name") or "")
                args = tc.get("arguments") or tc.get("args") or {}
                if isinstance(args, str):
                    try:
                        args = json.loads(args)
                    except Exception:
                        args = {}
                if name == "update_focus" and isinstance(args, dict) and args.get("focus"):
                    current_focus = _unquote_json_str(args["focus"])
                elif name == "update_steps" and isinstance(args, dict) and args.get("steps") is not None:
                    raw_steps = args["steps"]
                    if isinstance(raw_steps, str):
                        try:
                            raw_steps = json.loads(raw_steps)
                        except Exception:
                            raw_steps = []
                    if isinstance(raw_steps, list):
                        steps = [
                            {"title": str(s.get("title", "")), "status": str(s.get("status", "pending"))}
                            for s in raw_steps
                            if isinstance(s, dict) and s.get("title")
                        ]
                elif name == "run_command":
                    tool_kinds.add("Ran commands")
                    summary = _unquote_json_str(args.get("toolSummary") or "run_command") if isinstance(args, dict) else "run_command"
                    recent_tools.append(f"終端機：{summary}")
                elif name in ("edit_file", "write_file"):
                    tool_kinds.add("edited files")
                    p = _unquote_json_str(args.get("Path") or "") if isinstance(args, dict) else ""
                    fname = pathlib.Path(p).name if p else name
                    recent_tools.append(f"修改檔案：{fname}")
                elif name == "read_file":
                    tool_kinds.add("read files")
                elif name == "search_web":
                    tool_kinds.add("searched web")
    except Exception:
        pass
    ordered = [k for k in ("Ran commands", "edited files", "read files", "searched web") if k in tool_kinds]
    # Only surface live progress & task checklist while actively running (matches official Web UI)
    if not is_running:
        return {
            "isRunning": False,
            "currentFocus": "",
            "lastModel": last_model,
            "totalSteps": total_steps,
            "steps": [],
            "recentActivity": "",
            "recentTools": [],
        }
    return {
        "isRunning": True,
        "currentFocus": current_focus,
        "lastModel": last_model,
        "totalSteps": total_steps,
        "steps": steps,
        "recentActivity": ", ".join(ordered),
        "recentTools": recent_tools[-12:],
    }


def list_directory_entries(raw_path: str) -> dict[str, Any]:
    """Lists directories & files under HOME for the iOS Folder & Drive pickers."""
    base = HOME.resolve()
    p = pathlib.Path(raw_path).expanduser().resolve() if raw_path.strip() else base
    if not str(p).startswith(str(base)) or not p.is_dir():
        p = base
    items: list[dict[str, Any]] = []
    try:
        for child in sorted(p.iterdir(), key=lambda x: (not x.is_dir(), x.name.lower())):
            if child.name.startswith("."):
                continue
            try:
                is_dir = child.is_dir()
                size = 0 if is_dir else child.stat().st_size
            except OSError:
                continue
            items.append({
                "name": child.name,
                "path": str(child),
                "isDir": is_dir,
                "bytes": size,
            })
            if len(items) >= 120:
                break
    except OSError:
        pass
    parent = str(p.parent) if p != base and str(p.parent).startswith(str(base)) else ""
    return {"path": str(p), "parent": parent, "items": items}


def list_conversation_artifacts(conv_id: str) -> list[dict[str, Any]]:
    cdir = BRAIN_DIR / conv_id
    if not cdir.is_dir():
        return []
    artifacts: list[dict[str, Any]] = []
    for p in sorted(cdir.glob("*.md")):
        st = p.stat()
        artifacts.append({
            "name": p.name,
            "path": str(p),
            "bytes": st.st_size,
            "updatedAt": datetime.datetime.fromtimestamp(st.st_mtime, tz=datetime.timezone.utc).isoformat(),
        })
    return artifacts


def run_agy_subcommand(args: list[str], timeout: int = 15) -> dict[str, Any]:
    agy = find_agy_binary()
    if not agy:
        return {"ok": False, "exitCode": -1, "output": "找不到 agy CLI 執行檔。"}
    try:
        p = subprocess.run([agy] + args, capture_output=True, text=True, timeout=timeout)
        out = (p.stdout or "") + (("\n" + p.stderr) if p.stderr else "")
        return {"ok": p.returncode == 0, "exitCode": p.returncode, "output": out.strip()}
    except Exception as e:
        return {"ok": False, "exitCode": -1, "output": str(e)}


def read_workspace_git_diff(cwd: str) -> dict[str, Any]:
    target = cwd.strip() if cwd and os.path.isdir(cwd) else str(HOME / "stoat-keyboard")
    if not os.path.isdir(target):
        target = str(HOME)
    try:
        num = subprocess.run(["git", "-C", target, "diff", "--numstat"], capture_output=True, text=True, timeout=8)
        files: list[dict[str, Any]] = []
        total_add = 0
        total_del = 0
        if num.returncode == 0:
            for line in num.stdout.splitlines():
                parts = line.split("\t")
                if len(parts) >= 3:
                    a = int(parts[0]) if parts[0].isdigit() else 0
                    d = int(parts[1]) if parts[1].isdigit() else 0
                    total_add += a
                    total_del += d
                    files.append({"path": parts[2], "added": a, "deleted": d})
        diff_res = subprocess.run(["git", "-C", target, "diff", "--no-color"], capture_output=True, text=True, timeout=8)
        return {
            "cwd": target,
            "fileCount": len(files),
            "added": total_add,
            "deleted": total_del,
            "files": files[:60],
            "diff": (diff_res.stdout or "")[:80_000],
        }
    except Exception as e:
        return {"cwd": target, "fileCount": 0, "added": 0, "deleted": 0, "files": [], "diff": str(e)}


BRIDGE_START_TIME = time.time()


class RemoteControlGuard:
    """Watches official `agy remote-control` daemon and keeps Mac awake on demand."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self.guard_enabled = False
        self.restart_count = 0
        self.last_check_at = ""
        self.last_restart_at = ""
        self.daemon_running = False
        self._caffeinate_proc: subprocess.Popen[bytes] | None = None
        threading.Thread(target=self._loop, daemon=True).start()

    def _loop(self) -> None:
        while True:
            time.sleep(30)
            with self._lock:
                enabled = self.guard_enabled
            if not enabled:
                continue
            self.check_and_heal()

    def check_and_heal(self) -> dict[str, Any]:
        st = run_remote_control_subcommand("status")
        out_lower = st.get("output", "").lower()
        running = st.get("ok", False) and ("running" in out_lower) and ("not running" not in out_lower)
        now_iso = datetime.datetime.now(datetime.timezone.utc).isoformat()
        with self._lock:
            self.last_check_at = now_iso
            self.daemon_running = running
            should_heal = self.guard_enabled and not running
        if should_heal:
            res = run_remote_control_subcommand("start")
            with self._lock:
                if res.get("ok"):
                    self.daemon_running = True
                    self.restart_count += 1
                    self.last_restart_at = datetime.datetime.now(datetime.timezone.utc).isoformat()
        return self.snapshot()

    def set_guard(self, enabled: bool) -> dict[str, Any]:
        with self._lock:
            self.guard_enabled = enabled
        if enabled:
            return self.check_and_heal()
        return self.snapshot()

    def set_keep_awake(self, enabled: bool, seconds: int = 3600) -> dict[str, Any]:
        with self._lock:
            if self._caffeinate_proc and self._caffeinate_proc.poll() is None:
                try:
                    self._caffeinate_proc.terminate()
                except OSError:
                    pass
                self._caffeinate_proc = None
            if enabled and shutil.which("caffeinate"):
                try:
                    self._caffeinate_proc = subprocess.Popen(
                        ["caffeinate", "-i", "-t", str(max(60, min(seconds, 14400)))],
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                    )
                except OSError:
                    self._caffeinate_proc = None
        return self.snapshot()

    def snapshot(self) -> dict[str, Any]:
        with self._lock:
            awake = bool(self._caffeinate_proc and self._caffeinate_proc.poll() is None)
            return {
                "guardEnabled": self.guard_enabled,
                "daemonRunning": self.daemon_running,
                "restartCount": self.restart_count,
                "lastCheckAt": self.last_check_at,
                "lastRestartAt": self.last_restart_at,
                "keepAwakeActive": awake,
            }


RC_GUARD = RemoteControlGuard()


ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b[@-Z\\-_]")


class AuditLogger:
    """Append-only remote action audit trail (inspired by openab-sb)."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._entries: list[dict[str, Any]] = []
        self._load_existing()

    def _load_existing(self) -> None:
        if not AUDIT_LOG_PATH.is_file():
            return
        try:
            lines = AUDIT_LOG_PATH.read_text(encoding="utf-8", errors="replace").splitlines()[-120:]
            for ln in lines:
                ln = ln.strip()
                if not ln:
                    continue
                try:
                    self._entries.append(json.loads(ln))
                except json.JSONDecodeError:
                    pass
        except Exception:
            pass

    def record(self, action: str, detail: str, status: str = "ok", client: str = "") -> dict[str, Any]:
        entry = {
            "id": uuid.uuid4().hex[:10],
            "timestamp": datetime.datetime.now(datetime.timezone.utc).isoformat(),
            "action": action,
            "detail": detail[:240],
            "status": status,
            "client": client,
        }
        with self._lock:
            self._entries.append(entry)
            if len(self._entries) > 200:
                self._entries = self._entries[-150:]
            try:
                AGY_CLI_DIR.mkdir(parents=True, exist_ok=True)
                with AUDIT_LOG_PATH.open("a", encoding="utf-8") as f:
                    f.write(json.dumps(entry, ensure_ascii=False) + "\n")
            except OSError:
                pass
        return entry

    def recent(self, limit: int = 80) -> list[dict[str, Any]]:
        with self._lock:
            return list(reversed(self._entries[-limit:]))


class ComputerController:
    """Mac Screen Peek, System Telemetry, and Observe vs Owner safety profile (inspired by openab-computer)."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._profile = "owner"  # "observe" (read-only) | "owner" (full remote execution)

    @property
    def profile(self) -> str:
        with self._lock:
            return self._profile

    def set_profile(self, profile: str) -> dict[str, Any]:
        p = profile.strip().lower()
        if p not in ("observe", "owner"):
            raise ValueError("profile 必須為 observe 或 owner")
        with self._lock:
            self._profile = p
        return self.snapshot()

    def require_owner(self, action_name: str) -> None:
        if self.profile != "owner":
            raise PermissionError(f"目前為 Observe（唯讀）安全模式，已封鎖操作：{action_name}。請切換至 Owner 模式後再執行。")

    def snapshot(self) -> dict[str, Any]:
        return {
            "profile": self.profile,
            "canExecute": self.profile == "owner",
        }

    def sysinfo(self) -> dict[str, Any]:
        load1, load5, load15 = (0.0, 0.0, 0.0)
        try:
            load1, load5, load15 = os.getloadavg()
        except OSError:
            pass
        cpu_count = os.cpu_count() or 1
        du = shutil.disk_usage(str(HOME))
        disk_free_gb = round(du.free / (1024 ** 3), 1)
        disk_total_gb = round(du.total / (1024 ** 3), 1)

        battery = "AC / Desktop"
        try:
            b = subprocess.check_output(["pmset", "-g", "batt"], text=True, timeout=3, stderr=subprocess.DEVNULL)
            for line in b.splitlines():
                if "%" in line:
                    battery = line.split("\t", 1)[-1].strip()
                    break
        except Exception:
            pass

        mem_summary = ""
        try:
            vm = subprocess.check_output(["vm_stat"], text=True, timeout=3, stderr=subprocess.DEVNULL)
            page_size = 16384
            m = re.search(r"page size of (\d+) bytes", vm)
            if m:
                page_size = int(m.group(1))
            pages: dict[str, int] = {}
            for line in vm.splitlines():
                if ":" in line:
                    k, v = line.split(":", 1)
                    num = v.strip().rstrip(".")
                    if num.isdigit():
                        pages[k.strip()] = int(num)
            free_gb = (pages.get("Pages free", 0) + pages.get("Pages inactive", 0) + pages.get("Pages speculative", 0)) * page_size / (1024 ** 3)
            active_gb = (pages.get("Pages active", 0) + pages.get("Pages wired down", 0)) * page_size / (1024 ** 3)
            mem_summary = f"使用中 {active_gb:.1f} GB / 可用 {free_gb:.1f} GB"
        except Exception:
            mem_summary = "N/A"

        front_app = ""
        try:
            front_app = subprocess.check_output(
                ["osascript", "-e", 'tell application "System Events" to get name of first application process whose frontmost is true'],
                text=True,
                timeout=2,
                stderr=subprocess.DEVNULL,
            ).strip()
        except Exception:
            front_app = "Unknown"

        return {
            "hostname": socket.gethostname(),
            "profile": self.profile,
            "cpuCount": cpu_count,
            "loadAvg1m": round(load1, 2),
            "loadAvg5m": round(load5, 2),
            "memorySummary": mem_summary,
            "diskFreeGB": disk_free_gb,
            "diskTotalGB": disk_total_gb,
            "battery": battery,
            "frontmostApp": front_app,
            "uptimeSec": int(time.time() - BRIDGE_START_TIME),
            "timestamp": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        }

    def screenshot(self, max_width: int = 1280) -> dict[str, Any]:
        """Captures Mac screen via macOS screencapture (requires standard Screen Recording permission)."""
        sc_bin = shutil.which("screencapture") or "/usr/sbin/screencapture"
        sips_bin = shutil.which("sips") or "/usr/bin/sips"
        with tempfile.TemporaryDirectory(prefix="agy-screen-") as td:
            raw_jpg = os.path.join(td, "screen.jpg")
            r = subprocess.run(
                [sc_bin, "-x", "-t", "jpg", raw_jpg],
                capture_output=True,
                text=True,
                timeout=8,
            )
            if r.returncode != 0 or not os.path.isfile(raw_jpg):
                err = (r.stderr or r.stdout or "無法擷取畫面").strip()
                return {
                    "ok": False,
                    "error": f"Mac 螢幕截圖失敗（請確認系統設定 → 隱私權與安全性 → 螢幕錄製已授權）：{err}",
                    "imageBase64": "",
                    "bytes": 0,
                    "timestamp": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                }
            if os.path.isfile(sips_bin):
                subprocess.run(
                    [sips_bin, "-Z", str(max(480, min(max_width, 1920))), "-s", "formatOptions", "72", raw_jpg],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=6,
                )
            data = pathlib.Path(raw_jpg).read_bytes()
            return {
                "ok": True,
                "error": "",
                "imageBase64": base64.b64encode(data).decode("ascii"),
                "bytes": len(data),
                "timestamp": datetime.datetime.now(datetime.timezone.utc).isoformat(),
            }


class PTYManager:
    """Interactive remote PTY shell beside the agent workspace (inspired by openab-pty)."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._sessions: dict[str, dict[str, Any]] = {}

    def start(self, cwd: str = "", cols: int = 80, rows: int = 24) -> dict[str, Any]:
        target_cwd = cwd.strip() if cwd and os.path.isdir(cwd) else str(HOME / "stoat-keyboard")
        if not os.path.isdir(target_cwd):
            target_cwd = str(HOME)
        master_fd, slave_fd = pty.openpty()
        try:
            winsize = struct.pack("HHHH", max(12, min(rows, 80)), max(40, min(cols, 200)), 0, 0)
            fcntl.ioctl(slave_fd, termios.TIOCSWINSZ, winsize)
        except OSError:
            pass
        shell = os.environ.get("SHELL") or "/bin/zsh"
        env = dict(os.environ)
        env["TERM"] = "xterm-256color"
        env["LANG"] = "en_US.UTF-8"
        proc = subprocess.Popen(
            [shell, "-i"],
            cwd=target_cwd,
            stdin=slave_fd,
            stdout=slave_fd,
            stderr=slave_fd,
            env=env,
            start_new_session=True,
            close_fds=True,
        )
        os.close(slave_fd)
        os.set_blocking(master_fd, False)

        pid_id = uuid.uuid4().hex[:10]
        rec: dict[str, Any] = {
            "id": pid_id,
            "cwd": target_cwd,
            "shell": shell,
            "pid": proc.pid,
            "status": "running",
            "exitCode": None,
            "createdAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
            "output": "",
            "_master_fd": master_fd,
            "_proc": proc,
        }
        with self._lock:
            self._sessions[pid_id] = rec

        def reader() -> None:
            try:
                while True:
                    rlist, _, _ = select.select([master_fd], [], [], 0.25)
                    if rlist:
                        try:
                            chunk = os.read(master_fd, 4096)
                        except OSError:
                            break
                        if not chunk:
                            break
                        text = chunk.decode("utf-8", errors="replace")
                        clean = ANSI_RE.sub("", text).replace("\r\n", "\n").replace("\r", "\n")
                        with self._lock:
                            rec["output"] = (rec["output"] + clean)[-80_000:]
                    elif proc.poll() is not None:
                        break
            finally:
                rc = proc.poll()
                if rc is None:
                    try:
                        rc = proc.wait(timeout=1)
                    except Exception:
                        rc = -1
                try:
                    os.close(master_fd)
                except OSError:
                    pass
                with self._lock:
                    rec["status"] = "completed" if rc == 0 else "exited"
                    rec["exitCode"] = rc

        threading.Thread(target=reader, daemon=True).start()
        return self._public(rec)

    def send_input(self, pid_id: str, text: str, raw: bool = False) -> dict[str, Any]:
        with self._lock:
            rec = self._sessions.get(pid_id)
            if not rec:
                raise KeyError(pid_id)
            if rec["status"] != "running":
                raise RuntimeError("終端機工作階段已結束")
            fd = rec["_master_fd"]
        payload = text if raw else (text if text.endswith("\n") else text + "\n")
        os.write(fd, payload.encode("utf-8"))
        return self._public(rec)

    def cancel(self, pid_id: str) -> dict[str, Any]:
        with self._lock:
            rec = self._sessions.get(pid_id)
            if not rec:
                raise KeyError(pid_id)
            proc: subprocess.Popen[bytes] = rec["_proc"]
        if proc.poll() is None:
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except OSError:
                proc.terminate()
        with self._lock:
            rec["status"] = "cancelled"
        return self._public(rec)

    def get(self, pid_id: str) -> dict[str, Any]:
        with self._lock:
            rec = self._sessions.get(pid_id)
            if not rec:
                raise KeyError(pid_id)
            return self._public(rec)

    def list_all(self) -> list[dict[str, Any]]:
        with self._lock:
            return [self._public(r) for r in reversed(list(self._sessions.values()))]

    @staticmethod
    def _public(rec: dict[str, Any]) -> dict[str, Any]:
        return {
            "id": rec["id"],
            "cwd": rec["cwd"],
            "shell": rec["shell"],
            "pid": rec["pid"],
            "status": rec["status"],
            "exitCode": rec["exitCode"],
            "createdAt": rec["createdAt"],
            "output": rec["output"],
        }


AUDIT_LOG = AuditLogger()
COMPUTER_CTL = ComputerController()
PTY_MANAGER = PTYManager()


def run_doctor_check() -> dict[str, Any]:
    """Comprehensive Mac environment health check for Antigravity Desktop, CLI, Tailscale & Bridge."""
    agy = find_agy_binary()
    agy_ver = ""
    if agy:
        try:
            agy_ver = subprocess.check_output([agy, "--version"], text=True, timeout=5, stderr=subprocess.DEVNULL).strip()
        except Exception:
            pass
    desktop_installed = pathlib.Path("/Applications/Antigravity.app").exists()
    ts = tailscale_info()
    return {
        "ok": bool(agy and desktop_installed),
        "hostname": socket.gethostname(),
        "desktopInstalled": desktop_installed,
        "agyBinary": agy or "",
        "agyVersion": agy_ver,
        "tailscaleConnected": bool(ts["ip"]),
        "tailscaleIP": ts["ip"] or "",
        "tailscaleDNS": ts["dnsName"] or "",
        "lanIPs": local_ip_addresses(),
        "bridgePort": 8765,
        "cliInstallCmd": "curl -fsSL https://antigravity.google/cli/install.sh | bash",
        "bridgeControlCmd": "bash ~/AntigravityRemote/bridge/agy-bridge-ctl.sh status",
    }


def run_quick_action(action: str, cwd: str) -> dict[str, Any]:
    """Exclusive Mac Desktop & CLI remote quick actions triggered from iPhone."""
    target = cwd.strip() if cwd and os.path.isdir(cwd) else str(HOME / "stoat-keyboard")
    if not os.path.isdir(target):
        target = str(HOME)
    if action == "git_status":
        p = subprocess.run(["git", "-C", target, "status", "-sb"], capture_output=True, text=True, timeout=8)
        return {"ok": p.returncode == 0, "action": action, "exitCode": p.returncode, "output": (p.stdout + p.stderr).strip()}
    if action == "git_log":
        p = subprocess.run(["git", "-C", target, "log", "-n", "8", "--oneline"], capture_output=True, text=True, timeout=8)
        return {"ok": p.returncode == 0, "action": action, "exitCode": p.returncode, "output": (p.stdout + p.stderr).strip()}
    if action == "cli_models":
        return run_agy_subcommand(["models"], timeout=15)
    if action == "cli_usage":
        return run_agy_subcommand(["usage"], timeout=15)
    if action == "cli_conversations":
        return run_agy_subcommand(["conversations", "list"], timeout=10)
    if action == "remote_control_start":
        return run_remote_control_subcommand("start")
    if action == "remote_control_status":
        return run_remote_control_subcommand("status")
    if action == "focus_desktop":
        return run_desktop_action("focus")
    if action == "open_workspace":
        return run_desktop_action("open_workspace", target)
    return {"ok": False, "action": action, "exitCode": -1, "output": f"不支援的快捷動作：{action}"}


def list_skills_and_plugins() -> dict[str, Any]:
    skills: list[dict[str, str]] = []
    for root in (AGY_DIR / "builtin" / "skills", AGY_DIR / "skills"):
        if not root.is_dir():
            continue
        for sk in sorted(root.glob("*/SKILL.md")):
            desc = ""
            try:
                for line in sk.read_text(encoding="utf-8", errors="replace").splitlines()[:15]:
                    if line.startswith("description:"):
                        desc = line.split(":", 1)[1].strip().strip('"').strip("'")
                        break
            except Exception:
                pass
            skills.append({
                "name": sk.parent.name,
                "scope": "builtin" if "builtin" in str(root) else "user",
                "path": str(sk),
                "description": desc,
            })

    plugins: list[dict[str, str]] = []
    pdata = AGY_DIR / "plugin_data"
    if pdata.is_dir():
        for child in sorted(pdata.iterdir()):
            plugins.append({"name": child.name, "path": str(child)})

    mcp_servers: list[dict[str, Any]] = []
    for mcp_file in (AGY_DIR / "mcp_config.json", AGY_CLI_DIR / "mcp_config.json"):
        if mcp_file.is_file():
            try:
                data = json.loads(mcp_file.read_text(encoding="utf-8"))
                for name, cfg in (data.get("mcpServers") or {}).items():
                    mcp_servers.append({"name": name, "command": cfg.get("command", ""), "source": str(mcp_file)})
            except Exception:
                pass
    return {"skills": skills, "plugins": plugins, "mcpServers": mcp_servers}


def read_cli_settings() -> dict[str, Any]:
    if CLI_SETTINGS_PATH.is_file():
        try:
            return json.loads(CLI_SETTINGS_PATH.read_text(encoding="utf-8"))
        except Exception:
            return {}
    return {}


def write_cli_settings(patch: dict[str, Any]) -> dict[str, Any]:
    current = read_cli_settings()
    current.update(patch)
    AGY_CLI_DIR.mkdir(parents=True, exist_ok=True)
    CLI_SETTINGS_PATH.write_text(json.dumps(current, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return current


def run_remote_control_subcommand(action: str) -> dict[str, Any]:
    if action not in ("start", "status", "stop"):
        raise ValueError("action must be start, status, or stop")
    agy = find_agy_binary()
    if not agy:
        return {"ok": False, "action": action, "output": "agy CLI not installed on this Mac (Bridge API is still active)."}
    r = subprocess.run([agy, "remote-control", action], capture_output=True, text=True, timeout=15)
    return {
        "ok": r.returncode == 0,
        "action": action,
        "exitCode": r.returncode,
        "output": (r.stdout + "\n" + r.stderr).strip(),
    }


def run_desktop_action(action: str, path: str | None = None) -> dict[str, Any]:
    if action == "focus_desktop":
        r = subprocess.run(["open", "-a", "Antigravity"], capture_output=True, text=True, timeout=10)
        return {"ok": r.returncode == 0, "output": (r.stdout + r.stderr).strip() or "已喚起 Antigravity Desktop"}
    if action == "open_workspace":
        target = path or str(HOME)
        if not os.path.exists(target):
            raise ValueError(f"路徑不存在：{target}")
        r = subprocess.run(["open", "-a", "Antigravity", target], capture_output=True, text=True, timeout=10)
        return {"ok": r.returncode == 0, "output": (r.stdout + r.stderr).strip() or f"已開啟工作區：{target}"}
    raise ValueError(f"不支援的桌面操作：{action}")


def make_handler(token: str, sessions: SessionManager) -> type[BaseHTTPRequestHandler]:
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt: str, *args: Any) -> None:
            sys.stderr.write(f"[bridge] {self.address_string()} - {fmt % args}\n")

        def _send_json(self, code: int, obj: Any) -> None:
            raw = json.dumps(obj, ensure_ascii=False).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def _authorized(self) -> bool:
            got = self.headers.get("X-AGY-Token") or ""
            if not got and self.headers.get("Authorization", "").startswith("Bearer "):
                got = self.headers["Authorization"][7:].strip()
            return hmac.compare_digest(got, token)

        def _read_body(self) -> dict[str, Any]:
            n = int(self.headers.get("Content-Length") or "0")
            if n <= 0:
                return {}
            if n > 24 * 1024 * 1024:
                raise ValueError("Payload too large")
            return json.loads(self.rfile.read(n).decode("utf-8"))

        def do_GET(self) -> None:
            parsed = urllib.parse.urlparse(self.path)
            path = parsed.path
            qs = urllib.parse.parse_qs(parsed.query)

            # Unauthenticated health ping returns minimal metadata only
            if path == "/health":
                self._send_json(HTTPStatus.OK, {
                    "ok": True,
                    "service": "AntigravityRemoteBridge",
                    "version": "1.0.0",
                    "hostname": socket.gethostname(),
                })
                return

            if not self._authorized():
                self._send_json(HTTPStatus.UNAUTHORIZED, {"error": "Unauthorized: invalid X-AGY-Token"})
                return

            try:
                if path == "/api/status":
                    ts = tailscale_info()
                    self._send_json(HTTPStatus.OK, {
                        "hostname": socket.gethostname(),
                        "ips": local_ip_addresses(),
                        "tailscaleIP": ts["ip"],
                        "tailscaleDNS": ts["dnsName"],
                        "agyBinary": find_agy_binary(),
                        "conversationServiceConfigured": bool(
                            os.environ.get("ANTIGRAVITY_LS_ADDRESS") and os.environ.get("ANTIGRAVITY_CSRF_TOKEN")
                        ),
                        "activeSessions": len([s for s in sessions.list_all() if s["status"] == "running"]),
                        "slashCommands": SLASH_COMMANDS,
                    })
                elif path == "/api/conversations":
                    include_archived = qs.get("includeArchived", ["false"])[0].lower() == "true"
                    res = call_conversation_service("ListConversations", {
                        "pageSize": 50,
                        "includeArchived": include_archived,
                    })
                    if res is not None:
                        self._send_json(HTTPStatus.OK, res)
                    else:
                        self._send_json(HTTPStatus.OK, {"conversations": list_local_brain_conversations(), "fallback": True})
                elif path.startswith("/api/conversations/") and path.endswith("/transcript"):
                    cid = path.split("/")[3]
                    meta = read_conversation_live_meta(cid)
                    base_msgs = read_conversation_transcript(cid)
                    extra_msgs = sessions.overlay_messages(cid)
                    merged_msgs = merge_messages_chronologically(base_msgs, extra_msgs, limit=80)
                    is_live_running = bool(meta["isRunning"]) or sessions.has_running_for(cid)
                    self._send_json(HTTPStatus.OK, {
                        "conversationId": cid,
                        "messages": merged_msgs,
                        "liveStatus": {
                            "isRunning": is_live_running,
                            "currentFocus": sessions.live_focus_for(cid) or meta["currentFocus"],
                            "lastModel": meta["lastModel"],
                            "totalSteps": meta["totalSteps"],
                            "recentActivity": meta.get("recentActivity", ""),
                            "recentTools": meta.get("recentTools", []),
                        },
                        "steps": meta["steps"],
                    })
                elif path.startswith("/api/conversations/") and path.endswith("/artifacts"):
                    cid = path.split("/")[3]
                    self._send_json(HTTPStatus.OK, {"conversationId": cid, "artifacts": list_conversation_artifacts(cid)})
                elif path == "/api/artifact":
                    ap = pathlib.Path(qs.get("path", [""])[0]).resolve()
                    if not str(ap).startswith(str(BRAIN_DIR.resolve())) or not ap.is_file():
                        self._send_json(HTTPStatus.FORBIDDEN, {"error": "Artifact path outside brain directory"})
                        return
                    self._send_json(HTTPStatus.OK, {"name": ap.name, "content": ap.read_text(encoding="utf-8", errors="replace")[:200_000]})
                elif path == "/api/sessions":
                    self._send_json(HTTPStatus.OK, {"sessions": sessions.list_all()})
                elif path.startswith("/api/sessions/"):
                    sid = path.split("/")[3]
                    self._send_json(HTTPStatus.OK, sessions.get(sid))
                elif path == "/api/customizations":
                    self._send_json(HTTPStatus.OK, list_skills_and_plugins())
                elif path == "/api/settings":
                    self._send_json(HTTPStatus.OK, {"settings": read_cli_settings(), "path": str(CLI_SETTINGS_PATH)})
                elif path == "/api/slash-commands":
                    self._send_json(HTTPStatus.OK, {"commands": SLASH_COMMANDS})
                elif path == "/api/usage":
                    self._send_json(HTTPStatus.OK, run_agy_subcommand(["usage"], timeout=15))
                elif path == "/api/agents":
                    self._send_json(HTTPStatus.OK, run_agy_subcommand(["agents"], timeout=10))
                elif path == "/api/git-diff":
                    cwd = qs.get("cwd", [""])[0]
                    self._send_json(HTTPStatus.OK, read_workspace_git_diff(cwd))
                elif path == "/api/fs/list":
                    target = qs.get("path", [""])[0]
                    self._send_json(HTTPStatus.OK, list_directory_entries(target))
                elif path == "/api/doctor":
                    self._send_json(HTTPStatus.OK, run_doctor_check())
                elif path == "/api/pairing-info":
                    ts = tailscale_info()
                    preferred = f"http://{ts['dnsName']}:8765" if ts["dnsName"] else (f"http://{ts['ip']}:8765" if ts["ip"] else "http://127.0.0.1:8765")
                    deep_link = f"agyremote://connect?url={urllib.parse.quote(preferred, safe='')}&token={urllib.parse.quote(token, safe='')}"
                    self._send_json(HTTPStatus.OK, {
                        "preferredURL": preferred,
                        "tailscaleIP": ts["ip"] or "",
                        "tailscaleDNS": ts["dnsName"] or "",
                        "deepLink": deep_link,
                        "hostname": socket.gethostname(),
                    })
                elif path == "/api/heartbeat":
                    ts = tailscale_info()
                    self._send_json(HTTPStatus.OK, {
                        "ok": True,
                        "uptimeSec": int(time.time() - BRIDGE_START_TIME),
                        "serverTime": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                        "hostname": socket.gethostname(),
                        "tailscaleIP": ts["ip"] or "",
                        "tailscaleDNS": ts["dnsName"] or "",
                        "lanIPs": local_ip_addresses(),
                        "activeSessions": len([s for s in sessions.list_all() if s["status"] == "running"]),
                        "guard": RC_GUARD.snapshot(),
                    })
                elif path == "/api/engines":
                    self._send_json(HTTPStatus.OK, {"engines": detect_coding_clis()})
                elif path == "/api/audit":
                    limit = int(qs.get("limit", ["80"])[0] or "80")
                    self._send_json(HTTPStatus.OK, {"entries": AUDIT_LOG.recent(limit=limit), "path": str(AUDIT_LOG_PATH)})
                elif path == "/api/computer/profile":
                    self._send_json(HTTPStatus.OK, COMPUTER_CTL.snapshot())
                elif path == "/api/computer/sysinfo":
                    self._send_json(HTTPStatus.OK, COMPUTER_CTL.sysinfo())
                elif path == "/api/computer/screenshot":
                    max_w = int(qs.get("maxWidth", ["1280"])[0] or "1280")
                    res = COMPUTER_CTL.screenshot(max_width=max_w)
                    AUDIT_LOG.record("computer.screenshot", f"maxWidth={max_w}, bytes={res.get('bytes', 0)}", "ok" if res.get("ok") else "error", self.address_string())
                    self._send_json(HTTPStatus.OK, res)
                elif path == "/api/pty/list":
                    self._send_json(HTTPStatus.OK, {"sessions": PTY_MANAGER.list_all()})
                elif path.startswith("/api/pty/"):
                    pid_id = path.split("/")[3]
                    self._send_json(HTTPStatus.OK, PTY_MANAGER.get(pid_id))
                else:
                    self._send_json(HTTPStatus.NOT_FOUND, {"error": f"Unknown endpoint: {path}"})
            except KeyError as e:
                self._send_json(HTTPStatus.NOT_FOUND, {"error": f"Not found: {e}"})
            except PermissionError as e:
                AUDIT_LOG.record("security.blocked", str(e), "blocked", self.address_string())
                self._send_json(HTTPStatus.FORBIDDEN, {"error": str(e)})
            except Exception as e:
                self._send_json(HTTPStatus.BAD_REQUEST, {"error": str(e)})

        def do_POST(self) -> None:
            if not self._authorized():
                self._send_json(HTTPStatus.UNAUTHORIZED, {"error": "Unauthorized: invalid X-AGY-Token"})
                return
            path = urllib.parse.urlparse(self.path).path
            try:
                body = self._read_body()
                if path == "/api/conversations/create":
                    req_body: dict[str, Any] = {}
                    for k in ("title", "model", "tags", "projectId", "environmentId"):
                        if body.get(k):
                            req_body[k] = body[k]
                    if body.get("prompt"):
                        req_body["prompt"] = [{"text": str(body["prompt"])}]
                    res = call_conversation_service("CreateConversation", req_body)
                    if res is not None:
                        self._send_json(HTTPStatus.OK, res)
                    else:
                        # Fallback to headless `agy -p` session when LS env isn't attached
                        sess = sessions.start({
                            "prompt": body.get("prompt", ""),
                            "model": body.get("model"),
                            "cwd": body.get("cwd") or str(HOME),
                        })
                        self._send_json(HTTPStatus.OK, {"session": sess, "fallback": True})
                elif path == "/api/conversations/update":
                    res = call_conversation_service("UpdateConversation", body)
                    if res is None:
                        raise RuntimeError("需要 ANTIGRAVITY_LS_ADDRESS 與 ANTIGRAVITY_CSRF_TOKEN 才能修改對話屬性。")
                    self._send_json(HTTPStatus.OK, res)
                elif path == "/api/conversations/delete":
                    res = call_conversation_service("DeleteConversation", body)
                    if res is None:
                        raise RuntimeError("需要 ANTIGRAVITY_LS_ADDRESS 與 ANTIGRAVITY_CSRF_TOKEN 才能刪除對話。")
                    self._send_json(HTTPStatus.OK, res)
                elif path == "/api/sessions/start":
                    eng = str(body.get("engine") or "agy")
                    prompt_preview = str(body.get("prompt") or "")[:60]
                    res = sessions.start(body)
                    AUDIT_LOG.record("session.start", f"engine={eng} {prompt_preview}", "ok", self.address_string())
                    self._send_json(HTTPStatus.OK, res)
                elif path.startswith("/api/sessions/") and path.endswith("/input"):
                    sid = path.split("/")[3]
                    self._send_json(HTTPStatus.OK, sessions.send_input(sid, str(body.get("text", ""))))
                elif path.startswith("/api/sessions/") and path.endswith("/cancel"):
                    sid = path.split("/")[3]
                    AUDIT_LOG.record("session.cancel", f"sid={sid}", "ok", self.address_string())
                    self._send_json(HTTPStatus.OK, sessions.cancel(sid))
                elif path == "/api/pty/start":
                    COMPUTER_CTL.require_owner("啟動遠端互動終端機 (PTY)")
                    res = PTY_MANAGER.start(
                        cwd=str(body.get("cwd") or ""),
                        cols=int(body.get("cols") or 80),
                        rows=int(body.get("rows") or 24),
                    )
                    AUDIT_LOG.record("pty.start", f"cwd={res['cwd']} id={res['id']}", "ok", self.address_string())
                    self._send_json(HTTPStatus.OK, res)
                elif path.startswith("/api/pty/") and path.endswith("/input"):
                    COMPUTER_CTL.require_owner("傳送終端機指令 (PTY)")
                    pid_id = path.split("/")[3]
                    txt = str(body.get("text") or "")
                    raw = bool(body.get("raw", False))
                    res = PTY_MANAGER.send_input(pid_id, txt, raw=raw)
                    AUDIT_LOG.record("pty.input", f"id={pid_id} {repr(txt[:60])}", "ok", self.address_string())
                    self._send_json(HTTPStatus.OK, res)
                elif path.startswith("/api/pty/") and path.endswith("/cancel"):
                    pid_id = path.split("/")[3]
                    res = PTY_MANAGER.cancel(pid_id)
                    AUDIT_LOG.record("pty.cancel", f"id={pid_id}", "ok", self.address_string())
                    self._send_json(HTTPStatus.OK, res)
                elif path == "/api/computer/profile":
                    prof = str(body.get("profile") or "owner")
                    res = COMPUTER_CTL.set_profile(prof)
                    AUDIT_LOG.record("computer.profile", f"profile={res['profile']}", "ok", self.address_string())
                    self._send_json(HTTPStatus.OK, res)
                elif path == "/api/remote-control":
                    self._send_json(HTTPStatus.OK, run_remote_control_subcommand(str(body.get("action", "status"))))
                elif path == "/api/remote-control/guard":
                    self._send_json(HTTPStatus.OK, RC_GUARD.set_guard(bool(body.get("enabled", True))))
                elif path == "/api/keep-awake":
                    self._send_json(HTTPStatus.OK, RC_GUARD.set_keep_awake(
                        bool(body.get("enabled", True)),
                        int(body.get("seconds", 3600)),
                    ))
                elif path == "/api/desktop":
                    COMPUTER_CTL.require_owner("控制 Mac Desktop 視窗")
                    act = str(body.get("action", ""))
                    res = run_desktop_action(act, body.get("path"))
                    AUDIT_LOG.record("desktop.action", f"{act} {body.get('path') or ''}".strip(), "ok" if res.get("ok") else "error", self.address_string())
                    self._send_json(HTTPStatus.OK, res)
                elif path == "/api/quick-action":
                    COMPUTER_CTL.require_owner("執行遠端快捷動作")
                    act = str(body.get("action", ""))
                    res = run_quick_action(act, str(body.get("cwd", "")))
                    AUDIT_LOG.record("quick_action", act, "ok" if res.get("ok") else "error", self.address_string())
                    self._send_json(HTTPStatus.OK, res)
                elif path == "/api/settings":
                    updated = write_cli_settings(body.get("settings") or {})
                    self._send_json(HTTPStatus.OK, {"settings": updated})
                elif path == "/api/upload":
                    raw_b64 = str(body.get("contentBase64") or "")
                    if not raw_b64:
                        raise ValueError("Missing contentBase64")
                    data = base64.b64decode(raw_b64)
                    orig_name = pathlib.Path(str(body.get("filename") or "upload.bin")).name
                    safe_name = "".join(c if (c.isalnum() or c in "._-") else "_" for c in orig_name) or "upload.bin"
                    cid = str(body.get("conversationId") or "").strip()
                    if cid and "/" not in cid and ".." not in cid and (BRAIN_DIR / cid).is_dir():
                        dest_dir = BRAIN_DIR / cid / ".user_uploaded"
                    else:
                        dest_dir = AGY_DIR / "uploads"
                    dest_dir.mkdir(parents=True, exist_ok=True)
                    stamp = int(time.time() * 1000)
                    dest = dest_dir / f"{stamp}_{safe_name}"
                    dest.write_bytes(data)
                    self._send_json(HTTPStatus.OK, {
                        "ok": True,
                        "filename": dest.name,
                        "path": str(dest),
                        "bytes": len(data),
                    })
                else:
                    self._send_json(HTTPStatus.NOT_FOUND, {"error": f"Unknown endpoint: {path}"})
            except PermissionError as e:
                AUDIT_LOG.record("security.blocked", str(e), "blocked", self.address_string())
                self._send_json(HTTPStatus.FORBIDDEN, {"error": str(e)})
            except Exception as e:
                self._send_json(HTTPStatus.BAD_REQUEST, {"error": str(e)})

    return Handler


def start_bonjour_advertisement(port: int) -> subprocess.Popen[bytes] | None:
    if shutil.which("dns-sd") is None:
        return None
    try:
        return subprocess.Popen(
            ["dns-sd", "-R", f"Antigravity ({socket.gethostname()})", "_agyremote._tcp", "local", str(port)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except OSError:
        return None


def main() -> int:
    parser = argparse.ArgumentParser(description="Antigravity Remote Bridge Server")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--token", default=None, help="Shared secret token (default: auto-generated in ~/.gemini/antigravity-cli/remote-bridge-token)")
    parser.add_argument("--no-bonjour", action="store_true")
    args = parser.parse_args()

    token = load_or_create_token(args.token)
    sessions = SessionManager()
    server = ThreadingHTTPServer((args.host, args.port), make_handler(token, sessions))
    bonjour = None if args.no_bonjour else start_bonjour_advertisement(args.port)

    ips = local_ip_addresses()
    ts = tailscale_info()
    print("=" * 64)
    print("Antigravity Remote Bridge 已啟動")
    print(f"  本機網址      : http://127.0.0.1:{args.port}")
    if ts["ip"]:
        print(f"  Tailscale IP  : http://{ts['ip']}:{args.port}")
    if ts["dnsName"]:
        print(f"  Tailscale DNS : http://{ts['dnsName']}:{args.port}")
    for ip in ips:
        if ip != ts["ip"]:
            print(f"  區網網址      : http://{ip}:{args.port}")
    print(f"  連線金鑰      : {token}")
    print(f"  agy CLI       : {find_agy_binary() or '未偵測到（可設定 AGY_BINARY）'}")
    print("=" * 64)
    sys.stdout.flush()

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        if bonjour is not None:
            bonjour.terminate()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
