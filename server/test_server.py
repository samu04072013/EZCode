#!/usr/bin/env python3
"""Tests for the EZCode level server (stdlib only).

Run: python3 -m unittest discover -s server -p "test_*.py" -v
"""
import base64
import json
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path

from ezcode_server import Config, make_server

PAYLOAD = b"PK\x03\x04fake-ezp-payload"


class ServerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cfg = Config()
        cfg.host = "127.0.0.1"
        cfg.port = 0
        cfg.api_key = "secret-key"
        cfg.allow_anonymous = False
        cfg.data_dir = Path(cls.tmp.name)
        cfg.max_level_mb = 1
        cfg.max_levels = 10
        cfg.write_rate = 1000
        cls.cfg = cfg
        cls.httpd = make_server(cfg)
        cls.thread = threading.Thread(target=cls.httpd.serve_forever, daemon=True)
        cls.thread.start()
        cls.base = f"http://127.0.0.1:{cls.httpd.server_port}"

    @classmethod
    def tearDownClass(cls):
        cls.httpd.shutdown()
        cls.httpd.server_close()
        cls.tmp.cleanup()

    # -- helpers ----------------------------------------------------------
    def call(self, method, path, body=None, headers=None):
        data = None
        hdrs = dict(headers or {})
        if body is not None:
            data = json.dumps(body).encode()
            hdrs["Content-Type"] = "application/json"
        req = urllib.request.Request(self.base + path, data=data, headers=hdrs, method=method)
        try:
            with urllib.request.urlopen(req, timeout=5) as res:
                return res.status, res.read()
        except urllib.error.HTTPError as err:
            return err.code, err.read()

    def publish_body(self, level_id="test_level"):
        return {
            "id": level_id,
            "title": "Test Level",
            "author": "tester",
            "description": "A level used by the server tests.",
            "category": "Arcade",
            "tags": ["Short", "Test"],
            "version": "1.0",
            "payload_base64": base64.b64encode(PAYLOAD).decode(),
        }

    def publish(self, level_id="test_level"):
        return self.call("POST", "/api/levels", self.publish_body(level_id),
                         {"X-API-Key": "secret-key"})

    # -- tests -------------------------------------------------------------
    def test_01_info(self):
        status, body = self.call("GET", "/")
        self.assertEqual(status, 200)
        info = json.loads(body)
        self.assertEqual(info["catalog"], "/catalog.json")
        self.assertTrue(info["publish"])

    def test_02_publish_requires_key(self):
        body = self.publish_body("needs_key")
        status, _ = self.call("POST", "/api/levels", body)
        self.assertEqual(status, 401)
        status, _ = self.call("POST", "/api/levels", body, {"X-API-Key": "wrong"})
        self.assertEqual(status, 401)

    def test_03_publish_and_catalog(self):
        status, body = self.publish("test_level")
        self.assertEqual(status, 201, body)
        status, body = self.call("GET", "/catalog.json")
        self.assertEqual(status, 200)
        catalog = json.loads(body)
        entry = next(e for e in catalog["levels"] if e["id"] == "test_level")
        self.assertEqual(entry["payload"], "levels/test_level.ezp")
        self.assertEqual(entry["title"], "Test Level")
        # payload round-trips byte for byte
        status, raw = self.call("GET", "/levels/test_level.ezp")
        self.assertEqual(status, 200)
        self.assertEqual(raw, PAYLOAD)
        # duplicate id is rejected
        status, _ = self.publish("test_level")
        self.assertEqual(status, 409)

    def test_04_like(self):
        before = json.loads(self.call("GET", "/api/levels/test_level")[1])["likes"]
        status, body = self.call("POST", "/api/levels/test_level/like")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body)["likes"], before + 1)
        status, _ = self.call("POST", "/api/levels/nope/like")
        self.assertEqual(status, 404)

    def test_05_validation(self):
        bad = self.publish_body("Bad ID")
        status, _ = self.call("POST", "/api/levels", bad, {"X-API-Key": "secret-key"})
        self.assertEqual(status, 400)
        missing = self.publish_body("no_title")
        missing["title"] = ""
        status, _ = self.call("POST", "/api/levels", missing, {"X-API-Key": "secret-key"})
        self.assertEqual(status, 400)
        broken = self.publish_body("bad_b64")
        broken["payload_base64"] = "!!!not-base64!!!"
        status, _ = self.call("POST", "/api/levels", broken, {"X-API-Key": "secret-key"})
        self.assertEqual(status, 400)

    def test_06_oversized_payload(self):
        big = self.publish_body("too_big")
        big["payload_base64"] = base64.b64encode(b"x" * (2 * 1024 * 1024)).decode()
        status, _ = self.call("POST", "/api/levels", big, {"X-API-Key": "secret-key"})
        self.assertEqual(status, 413)

    def test_07_traversal_blocked(self):
        for path in ("/levels/../ezcode_server.py", "/levels/%2e%2e%2fsecret.ezp",
                     "/api/levels/..%2f..", "/levels/..%5csecret.ezp"):
            status, _ = self.call("GET", path)
            self.assertIn(status, (400, 404), path)

    def test_08_delete(self):
        self.publish("to_delete")
        status, _ = self.call("DELETE", "/api/levels/to_delete")
        self.assertEqual(status, 401)
        status, _ = self.call("DELETE", "/api/levels/to_delete", headers={"X-API-Key": "secret-key"})
        self.assertEqual(status, 200)
        status, _ = self.call("GET", "/api/levels/to_delete")
        self.assertEqual(status, 404)


if __name__ == "__main__":
    unittest.main()
