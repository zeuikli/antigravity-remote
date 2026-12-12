#!/usr/bin/env python3
"""Unit tests for Antigravity Remote Bridge (offline, no network side effects)."""

import json
import threading
import unittest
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


if __name__ == "__main__":
    unittest.main()
