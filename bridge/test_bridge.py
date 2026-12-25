#!/usr/bin/env python3
"""Unit tests for Antigravity Remote Bridge (offline, no network side effects)."""

import json
import threading
import unittest
from unittest import mock
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

import antigravity_bridge as bridge


class BridgeTests(unittest.TestCase):
    def setUp(self) -> None:
        self.token = "test-secret-token-123"
        self.sessions = bridge.SessionManager()
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), bridge.make_handler(self.token, self.sessions))
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self) -> None:
        self.server.shutdown()
        self.server.server_close()

    def _get(self, path: str, token: str | None = None):
        req = urllib.request.Request(f"http://127.0.0.1:{self.port}{path}")
        if token:
            req.add_header("X-AGY-Token", token)
        with urllib.request.urlopen(req, timeout=5) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))

    def test_health_is_public_and_api_requires_token(self) -> None:
        code, data = self._get("/health")
        self.assertEqual(code, 200)
        self.assertTrue(data["ok"])
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self._get("/api/status")
        self.assertEqual(ctx.exception.code, 401)

    def test_status_slash_commands_and_customizations(self) -> None:
        code, data = self._get("/api/status", token=self.token)
        self.assertEqual(code, 200)
        self.assertGreaterEqual(len(data["slashCommands"]), 15)
        code2, cust = self._get("/api/customizations", token=self.token)
        self.assertEqual(code2, 200)
        self.assertIn("skills", cust)
        self.assertIn("plugins", cust)
        self.assertIn("mcpServers", cust)

    def test_conversations_fallback_lists_local_brain(self) -> None:
        code, data = self._get("/api/conversations", token=self.token)
        self.assertEqual(code, 200)
        self.assertIn("conversations", data)

    def _post(self, path: str, body: dict) -> int:
        req = urllib.request.Request(
            f"http://127.0.0.1:{self.port}{path}",
            data=json.dumps(body).encode("utf-8"),
            headers={"X-AGY-Token": self.token, "Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(req, timeout=5) as resp:
                return resp.status
        except urllib.error.HTTPError as err:
            with err:
                return err.code

    def test_observe_profile_blocks_every_write(self) -> None:
        stubs = [
            mock.patch.object(self.sessions, "start", return_value={}),
            mock.patch.object(self.sessions, "send_input", return_value={}),
            mock.patch.object(self.sessions, "cancel", return_value={}),
            mock.patch.object(bridge, "call_conversation_service", return_value={}),
            mock.patch.object(bridge, "write_cli_settings", return_value={}),
            mock.patch.object(bridge, "run_remote_control_subcommand", return_value={}),
            mock.patch.object(bridge, "run_desktop_action", return_value={"ok": True}),
            mock.patch.object(bridge, "run_quick_action", return_value={"ok": True}),
            mock.patch.object(bridge.RC_GUARD, "set_guard", return_value={}),
            mock.patch.object(bridge.RC_GUARD, "set_keep_awake", return_value={}),
            mock.patch.object(bridge.PTY_MANAGER, "start", return_value={"cwd": "", "id": "x"}),
            mock.patch.object(bridge.PTY_MANAGER, "send_input", return_value={}),
            mock.patch.object(bridge.PTY_MANAGER, "cancel", return_value={}),
            mock.patch.object(bridge.AUDIT_LOG, "record"),
        ]
        for stub in stubs:
            stub.start()
            self.addCleanup(stub.stop)
        self.addCleanup(bridge.COMPUTER_CTL.set_profile, "owner")
        self.assertEqual(self._post("/api/computer/profile", {"profile": "observe"}), 200)

        blocked = {
            "/api/conversations/create": {"prompt": "hi"},
            "/api/conversations/update": {},
            "/api/conversations/delete": {},
            "/api/sessions/start": {"prompt": "hi"},
            "/api/sessions/abc/input": {"text": "y"},
            "/api/pty/start": {},
            "/api/pty/abc/input": {"text": "ls"},
            "/api/remote-control": {"action": "start"},
            "/api/remote-control/guard": {"enabled": False},
            "/api/keep-awake": {"enabled": True},
            "/api/desktop": {"action": "open"},
            "/api/quick-action": {"action": "git_status"},
            "/api/settings": {"settings": {}},
            "/api/upload": {"contentBase64": "aGk=", "filename": "a.txt"},
        }
        for path, body in blocked.items():
            with self.subTest(blocked=path):
                self.assertEqual(self._post(path, body), 403)

        # 停止工作、查狀態、切回可操作仍然可用
        for path, body in (
            ("/api/sessions/abc/cancel", {}),
            ("/api/pty/abc/cancel", {}),
            ("/api/remote-control", {"action": "status"}),
            ("/api/computer/profile", {"profile": "owner"}),
        ):
            with self.subTest(allowed=path):
                self.assertEqual(self._post(path, body), 200)
        self.assertEqual(self._post("/api/sessions/start", {"prompt": "hi"}), 200)


if __name__ == "__main__":
    unittest.main()
