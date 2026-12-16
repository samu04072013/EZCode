#!/usr/bin/env python3
"""EZCode level server - a tiny, dependency-free, self-hostable API.

Why a server: players publish levels from inside EZCode, so something must
accept writes. This server is deliberately small enough to run on a VPS, a
Raspberry Pi or a home NAS, and is meant to be shared on forums.

Endpoints
---------
GET    /                          info + capabilities
GET    /catalog.json              catalog consumed by EZCode's Online Levels browser
GET    /levels/<id>.ezp           payload download
GET    /api/levels/<id>           one level's metadata
POST   /api/levels                publish a level (JSON, API key required)
POST   /api/levels/<id>/like      increment likes (no key)
DELETE /api/levels/<id>           remove a level (API key required)

Publish body (application/json):
  {
    "id": "my_level", "title": "My Level", "author": "me",
    "description": "...", "category": "Arcade", "tags": ["Short"],
    "version": "1.0",
    "payload_base64": "..."
  }

Configuration (environment)
--------------------------
  EZCODE_SERVER_HOST       bind address (default 0.0.0.0)
  EZCODE_SERVER_PORT       port (default 8080)
  EZCODE_API_KEY           required to publish/delete; unset disables publishing
  EZCODE_ALLOW_ANONYMOUS   "1" also allows publishing without a key
  EZCODE_DATA_DIR          storage directory (default ./data)
  EZCODE_MAX_LEVEL_MB      max payload size (default 8)
  EZCODE_MAX_LEVELS        max stored levels (default 500)
  EZCODE_WRITE_RATE        max write requests per minute per IP (default 30)

Storage is plain files - no database:
  <data>/levels/<id>/level.json
  <data>/levels/<id>/payload.ezp
"""
from __future__ import annotations

import base64
import hmac
import json
import os
import re
import sys
import threading
import time
from collections import defaultdict, deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlparse

ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,63}$")
META_FIELDS = ("id", "title", "author", "description", "category", "tags", "version")


def env_int(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, default))
    except ValueError:
        return default


class Config:
    def __init__(self) -> None:
        self.host = os.environ.get("EZCODE_SERVER_HOST", "0.0.0.0")
        self.port = env_int("EZCODE_SERVER_PORT", 8080)
        self.api_key = os.environ.get("EZCODE_API_KEY", "")
        self.allow_anonymous = os.environ.get("EZCODE_ALLOW_ANONYMOUS", "") == "1"
        self.data_dir = Path(os.environ.get("EZCODE_DATA_DIR", "data"))
        self.max_level_mb = env_int("EZCODE_MAX_LEVEL_MB", 8)
        self.max_levels = env_int("EZCODE_MAX_LEVELS", 500)
        self.write_rate = env_int("EZCODE_WRITE_RATE", 30)

    @property
    def max_body(self) -> int:
        # base64 overhead + room for metadata
        return int(self.max_level_mb * 1024 * 1024 * 1.5) + 64 * 1024

    def can_publish(self) -> bool:
        return bool(self.api_key) or self.allow_anonymous

    def wants_key(self) -> bool:
        return bool(self.api_key)


class LevelStore:
    def __init__(self, data_dir: Path, max_levels: int) -> None:
        self.root = data_dir / "levels"
        self.root.mkdir(parents=True, exist_ok=True)
        self.max_levels = max_levels
        self.lock = threading.Lock()

    def _dir(self, level_id: str) -> Path:
        return self.root / level_id

    def list_levels(self) -> list[dict]:
        out: list[dict] = []
        for entry in self.root.iterdir():
            if not entry.is_dir():
                continue
            meta = self.get_level(entry.name)
            if meta:
                out.append(meta)
        out.sort(key=lambda m: (m.get("updated", ""), m.get("id", "")), reverse=True)
        return out

    def get_level(self, level_id: str) -> dict | None:
        if not ID_RE.match(level_id):
            return None
        meta_path = self._dir(level_id) / "level.json"
        if not meta_path.exists():
            return None
        try:
            return json.loads(meta_path.read_text())
        except (json.JSONDecodeError, OSError):
            return None

    def payload_path(self, level_id: str) -> Path | None:
        if not ID_RE.match(level_id):
            return None
        p = self._dir(level_id) / "payload.ezp"
        return p if p.exists() else None

    def publish(self, meta: dict, payload: bytes) -> tuple[int, str]:
        level_id = meta["id"]
        with self.lock:
            if self.get_level(level_id) is not None:
                return 409, "a level with that id already exists"
            if len(self.list_levels()) >= self.max_levels:
                return 507, "the server is full"
            folder = self._dir(level_id)
            folder.mkdir(parents=True, exist_ok=True)
            tmp = folder / "payload.tmp"
            tmp.write_bytes(payload)
            os.replace(tmp, folder / "payload.ezp")
            stored = dict(meta)
            stored["likes"] = int(stored.get("likes", 0))
            stored["size_kb"] = max(1, round(len(payload) / 1024))
            stored.setdefault("updated", time.strftime("%Y-%m-%d"))
            meta_tmp = folder / "level.tmp"
            meta_tmp.write_text(json.dumps(stored, indent=2) + "\n")
            os.replace(meta_tmp, folder / "level.json")
            return 201, "created"

    def delete(self, level_id: str) -> bool:
        with self.lock:
            folder = self._dir(level_id)
            if not folder.is_dir():
                return False
            for child in folder.iterdir():
                child.unlink()
            folder.rmdir()
            return True

    def like(self, level_id: str) -> int | None:
        with self.lock:
            meta = self.get_level(level_id)
            if meta is None:
                return None
            meta["likes"] = int(meta.get("likes", 0)) + 1
            path = self._dir(level_id) / "level.json"
            tmp = path.with_suffix(".tmp")
            tmp.write_text(json.dumps(meta, indent=2) + "\n")
            os.replace(tmp, path)
            return meta["likes"]


class RateLimiter:
    def __init__(self, per_minute: int) -> None:
        self.per_minute = per_minute
        self.hits: dict[str, deque[float]] = defaultdict(deque)
        self.lock = threading.Lock()

    def allow(self, ip: str) -> bool:
        if self.per_minute <= 0:
            return True
        now = time.monotonic()
        with self.lock:
            q = self.hits[ip]
            while q and now - q[0] > 60:
                q.popleft()
            if len(q) >= self.per_minute:
                return False
            q.append(now)
            return True


class Handler(BaseHTTPRequestHandler):
    server_version = "EZCodeLevels/1.0"
    config: Config
    store: LevelStore
    limiter: RateLimiter

    # ---- plumbing -------------------------------------------------------
    def log_message(self, fmt: str, *args) -> None:
        sys.stderr.write("%s %s\n" % (time.strftime("%H:%M:%S"), fmt % args))

    def _cors(self) -> None:
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization, X-API-Key")

    def _json(self, code: int, obj: dict) -> None:
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self._cors()
        self.end_headers()
        self.wfile.write(body)

    def _bytes(self, code: int, data: bytes, ctype: str, cache: str = "no-store") -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", cache)
        self._cors()
        self.end_headers()
        self.wfile.write(data)

    def _authorized(self) -> bool:
        if not self.config.wants_key():
            return True
        supplied = self.headers.get("X-API-Key", "")
        auth = self.headers.get("Authorization", "")
        if auth.startswith("Bearer "):
            supplied = auth[7:]
        return bool(supplied) and hmac.compare_digest(supplied, self.config.api_key)

    def _read_json(self) -> dict | None:
        ctype = self.headers.get("Content-Type", "")
        if "application/json" not in ctype:
            self._json(415, {"error": "expected application/json"})
            return None
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length <= 0 or length > self.config.max_body:
            self._json(413, {"error": "body too large or empty"})
            return None
        raw = self.rfile.read(length)
        try:
            data = json.loads(raw)
        except json.JSONDecodeError:
            self._json(400, {"error": "invalid JSON"})
            return None
        return data if isinstance(data, dict) else None

    def _client_ip(self) -> str:
        return self.client_address[0]

    # ---- routes ---------------------------------------------------------
    def do_OPTIONS(self) -> None:
        self.send_response(204)
        self._cors()
        self.end_headers()

    def do_GET(self) -> None:
        path = unquote(urlparse(self.path).path)
        if path in ("/", "/index.json"):
            self._json(200, {
                "name": "EZCode level server",
                "version": 1,
                "catalog": "/catalog.json",
                "publish": self.config.can_publish(),
                "levels": len(self.store.list_levels()),
            })
            return
        if path == "/catalog.json":
            levels = []
            for meta in self.store.list_levels():
                entry = dict(meta)
                entry["payload"] = f"levels/{meta['id']}.ezp"
                levels.append(entry)
            self._json(200, {
                "format": 1,
                "source": "self-hosted",
                "note": "Self-hosted community catalog.",
                "levels": levels,
            })
            return
        m = re.match(r"^/levels/([^/]+)\.ezp$", path)
        if m:
            payload = self.store.payload_path(m.group(1))
            if payload is None:
                self._json(404, {"error": "level not found"})
                return
            self._bytes(200, payload.read_bytes(), "application/octet-stream", "public, max-age=300")
            return
        m = re.match(r"^/api/levels/([^/]+)$", path)
        if m:
            meta = self.store.get_level(m.group(1))
            if meta is None:
                self._json(404, {"error": "level not found"})
                return
            self._json(200, meta)
            return
        self._json(404, {"error": "not found"})

    def do_POST(self) -> None:
        path = unquote(urlparse(self.path).path)
        if not self.limiter.allow(self._client_ip()):
            self._json(429, {"error": "too many requests"})
            return
        if path == "/api/levels":
            if not self.config.can_publish():
                self._json(403, {"error": "publishing is disabled on this server"})
                return
            if not self._authorized():
                self._json(401, {"error": "invalid or missing API key"})
                return
            data = self._read_json()
            if data is None:
                return
            meta, payload, error = self._validate_publish(data)
            if error:
                self._json(400, {"error": error})
                return
            code, message = self.store.publish(meta, payload)
            if code == 201:
                self._json(201, {"id": meta["id"], "status": message})
            else:
                self._json(code, {"error": message})
            return
        m = re.match(r"^/api/levels/([^/]+)/like$", path)
        if m:
            likes = self.store.like(m.group(1))
            if likes is None:
                self._json(404, {"error": "level not found"})
                return
            self._json(200, {"id": m.group(1), "likes": likes})
            return
        self._json(404, {"error": "not found"})

    def do_DELETE(self) -> None:
        path = unquote(urlparse(self.path).path)
        if not self.limiter.allow(self._client_ip()):
            self._json(429, {"error": "too many requests"})
            return
        m = re.match(r"^/api/levels/([^/]+)$", path)
        if not m:
            self._json(404, {"error": "not found"})
            return
        if not self._authorized():
            self._json(401, {"error": "invalid or missing API key"})
            return
        if self.store.delete(m.group(1)):
            self._json(200, {"deleted": m.group(1)})
        else:
            self._json(404, {"error": "level not found"})

    def _validate_publish(self, data: dict) -> tuple[dict, bytes, str]:
        level_id = str(data.get("id", "")).strip()
        if not ID_RE.match(level_id):
            return {}, b"", "id must match [a-z0-9][a-z0-9_-]{0,63}"
        for field in ("title", "author", "description"):
            if not str(data.get(field, "")).strip():
                return {}, b"", f"missing {field}"
        payload_b64 = data.get("payload_base64", "")
        if not isinstance(payload_b64, str) or not payload_b64:
            return {}, b"", "missing payload_base64"
        try:
            payload = base64.b64decode(payload_b64, validate=True)
        except (ValueError, base64.binascii.Error):
            return {}, b"", "payload_base64 is not valid base64"
        if not payload:
            return {}, b"", "payload is empty"
        if len(payload) > self.config.max_level_mb * 1024 * 1024:
            return {}, b"", f"payload exceeds {self.config.max_level_mb} MB"
        meta = {"id": level_id}
        for field in META_FIELDS[1:]:
            value = data.get(field)
            if field == "tags":
                meta[field] = [str(t)[:32] for t in value] if isinstance(value, list) else []
            elif value is not None:
                meta[field] = str(value)[:512]
        meta.setdefault("category", "Homebrew")
        meta.setdefault("version", "1.0")
        meta.setdefault("likes", 0)
        meta["updated"] = time.strftime("%Y-%m-%d")
        return meta, payload, ""


def make_server(config: Config) -> ThreadingHTTPServer:
    handler = type("BoundHandler", (Handler,), {
        "config": config,
        "store": LevelStore(config.data_dir, config.max_levels),
        "limiter": RateLimiter(config.write_rate),
    })
    return ThreadingHTTPServer((config.host, config.port), handler)


def main() -> None:
    config = Config()
    httpd = make_server(config)
    print(f"EZCode level server on http://{config.host}:{httpd.server_port}")
    print(f"  data: {config.data_dir.resolve()}")
    print(f"  publishing: {'enabled' if config.can_publish() else 'disabled (set EZCODE_API_KEY)'}")
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()


if __name__ == "__main__":
    main()
