"""
AI control: a Model Context Protocol (MCP) server, so an AI assistant on this computer can look at the library, run
the player and keep playlists. This file is the protocol and the door (plain Python, no Qt); the tools themselves
are `aibridge.py`'s.

**The transport** is MCP's Streamable HTTP in its simplest form: one address, `POST /mcp`, a JSON-RPC message in and
a JSON answer out (no SSE stream: `GET` is 405; nothing here is pushed). Written out by hand, as the DLNA and tag
code are: the `mcp` SDK would bring starlette, uvicorn and pydantic into the build for five methods.

**The door has four locks**, all checked before a message is read:
- it listens on 127.0.0.1 only, never the LAN;
- the `Host` header must be this address (a web page that points a name of its own at 127.0.0.1, DNS rebinding,
  sends its own name);
- an `Origin` header, which only a browser sends, must be this address too: no web page may call it;
- `Authorization: Bearer <token>`, 32 random bytes kept by the app (compared in constant time).

**What a tool may do is the owner's setting**, read on every call (`access()`): look < play < manage. A tool above
the level answers an error that says so; the list of tools is the same at every level, so the assistant can tell
its user what to switch on. No tool removes a video, deletes a file, touches phones, Link, the live room or the
settings of this server: those are not here to be allowed.

Never log the token, a message's arguments or an answer: only a tool's name and whether it worked.
"""
from __future__ import annotations

import hmac
import json
import logging
import threading
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Callable

log = logging.getLogger("p2pstream.ai")

PROTOCOLS = ("2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05")     # newest first
LOOK, PLAY, MANAGE = "look", "play", "manage"
LEVELS = (LOOK, PLAY, MANAGE)
PORT = 47311
PORT_SPAN = 10               # 47311-47320: the port used last first, so the address an assistant was given stays
BODY_MAX = 1 << 20
PATH = "/mcp"


class Refused(Exception):
    """A tool said no: `text` is for the assistant to read (and pass on)."""

    def __init__(self, code: str, text: str = ""):
        super().__init__(code)
        self.code, self.text = code, text or code


@dataclass
class Tool:
    name: str
    level: str
    text: str                              # what it does, for the assistant
    run: Callable[[dict], dict]
    args: dict = field(default_factory=dict)       # JSON Schema properties
    need: tuple = ()                       # required arguments
    reads: bool = False                    # changes nothing
    outside: bool = False                  # reaches beyond this PC (add_video: the BitTorrent network)

    def listed(self) -> dict:
        return {"name": self.name, "description": self.text,
                "inputSchema": {"type": "object", "properties": self.args, "required": list(self.need),
                                "additionalProperties": False},
                "annotations": {"readOnlyHint": self.reads, "destructiveHint": False,
                                "idempotentHint": self.reads, "openWorldHint": self.outside}}


def _error(mid, code: int, text: str) -> dict:
    return {"jsonrpc": "2.0", "id": mid, "error": {"code": code, "message": text}}


class Server:
    def __init__(self, tools: list[Tool], token: str, access: Callable[[], str] = lambda: LOOK,
                 on_call: Callable[[str, bool], None] | None = None, name: str = "p2pstream", version: str = "0",
                 about: str = ""):
        self.tools = {t.name: t for t in tools}
        self.token = token
        self.access = access
        self.on_call = on_call
        self.name, self.version, self.about = name, version, about
        self.port = 0
        self._http: ThreadingHTTPServer | None = None

    # -- the protocol (JSON-RPC 2.0) ------------------------------------------------------------------------------------
    def handle(self, msg) -> dict | None:
        """One message in, its answer out (None for a notification or a client's own answer)."""
        if not isinstance(msg, dict) or msg.get("jsonrpc") != "2.0":
            return _error(None, -32600, "Invalid Request")
        method, mid = msg.get("method"), msg.get("id")
        if not isinstance(method, str):
            return None if "result" in msg or "error" in msg else _error(mid, -32600, "Invalid Request")
        if "id" not in msg:
            return None                                # notifications/initialized, notifications/cancelled
        v = msg.get("params")
        v = v if isinstance(v, dict) else {}
        if method == "initialize":
            asked = v.get("protocolVersion")
            out = {"protocolVersion": asked if asked in PROTOCOLS else PROTOCOLS[0],
                   "capabilities": {"tools": {"listChanged": False}},
                   "serverInfo": {"name": self.name, "title": "P2P Stream Play", "version": self.version}}
            if self.about:
                out["instructions"] = self.about
            return {"jsonrpc": "2.0", "id": mid, "result": out}
        if method == "ping":
            return {"jsonrpc": "2.0", "id": mid, "result": {}}
        if method == "tools/list":
            return {"jsonrpc": "2.0", "id": mid, "result": {"tools": [t.listed() for t in self.tools.values()]}}
        if method == "tools/call":
            name, args = v.get("name"), v.get("arguments")
            tool = self.tools.get(name) if isinstance(name, str) else None
            if tool is None:
                return _error(mid, -32602, "Unknown tool")
            return {"jsonrpc": "2.0", "id": mid, "result": self._call(tool, args if isinstance(args, dict) else {})}
        return _error(mid, -32601, "Method not found")

    def _call(self, tool: Tool, args: dict) -> dict:
        level = self.access()
        ok, out = False, None
        if LEVELS.index(tool.level) > (LEVELS.index(level) if level in LEVELS else 0):
            text = (f"not_allowed: this tool needs the access level '{tool.level}', and the owner of this PC has set "
                    f"'{level}'. Only they can change it, in the app: AI control in the sidebar.")
        elif any(k not in args for k in tool.need) or any(k not in tool.args for k in args):
            text = "bad_args: this tool takes " + (", ".join(tool.args) or "no arguments")
        else:
            try:
                out = tool.run(args)
                ok = True
            except Refused as e:
                text = f"{e.code}: {e.text}" if e.text != e.code else e.code
            except (KeyError, ValueError, TypeError):
                text = "bad_args"
            except Exception:                       # noqa: BLE001 (a tool that breaks answers, the server stays up)
                log.exception("ai: %s failed", tool.name)
                text = "failed"
        if self.on_call is not None:
            try:
                self.on_call(tool.name, ok)
            except Exception:                       # noqa: BLE001
                pass
        if not ok:
            return {"content": [{"type": "text", "text": text}], "isError": True}
        return {"content": [{"type": "text", "text": json.dumps(out, ensure_ascii=False, separators=(",", ":"))}],
                "structuredContent": out, "isError": False}

    # -- the door (HTTP on 127.0.0.1) -----------------------------------------------------------------------------------
    def start(self, ports) -> int:
        """Listens on the first free port of `ports`; 0 = none was free."""
        me = self

        class Door(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            server_version = "p2pstream"
            sys_version = ""

            def log_message(self, *a):          # nothing of a request goes to stderr or the log
                pass

            def _send(self, status: int, body: bytes = b"", kind: str = "application/json", extra=()):
                self.send_response(status)
                if body:
                    self.send_header("Content-Type", kind)
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Cache-Control", "no-store")
                for k, val in extra:
                    self.send_header(k, val)
                self.end_headers()
                if body:
                    self.wfile.write(body)

            def _let_in(self) -> bool:
                mine = {f"127.0.0.1:{me.port}", f"localhost:{me.port}"}
                if (self.headers.get("Host") or "").lower() not in mine:
                    self._send(403)
                    return False
                origin = self.headers.get("Origin")
                if origin is not None and origin.lower() not in {"http://" + h for h in mine}:
                    self._send(403)
                    return False
                if self.path.split("?", 1)[0] != PATH:
                    self._send(404)
                    return False
                got = (self.headers.get("Authorization") or "").encode("utf-8", "replace")
                if not hmac.compare_digest(got, b"Bearer " + me.token.encode("ascii")):
                    self._send(401, extra=[("WWW-Authenticate", "Bearer")])
                    return False
                return True

            def do_POST(self):                  # noqa: N802
                try:
                    size = int(self.headers.get("Content-Length") or -1)
                except ValueError:
                    size = -1
                if size < 0 or size > BODY_MAX:
                    self.close_connection = True
                    return self._send(413 if size > BODY_MAX else 411)
                raw = self.rfile.read(size)
                if not self._let_in():
                    return
                try:
                    msg = json.loads(raw)
                except ValueError:
                    return self._send(200, json.dumps(_error(None, -32700, "Parse error")).encode())
                if isinstance(msg, list):       # a batch (the older protocol versions)
                    out = [a for a in (me.handle(m) for m in msg[:50]) if a is not None]
                    out = out or None
                else:
                    out = me.handle(msg)
                if out is None:
                    return self._send(202)
                self._send(200, json.dumps(out, ensure_ascii=False).encode("utf-8"))

            def _no(self):
                if self._let_in():
                    self._send(405, extra=[("Allow", "POST")])

            do_GET = do_DELETE = do_PUT = _no   # noqa: N815

            def do_OPTIONS(self):               # noqa: N802 (a browser's preflight: no page may call this)
                self._send(403)

        class Http(ThreadingHTTPServer):
            allow_reuse_address = False         # on Windows "reuse" lets two programs listen on one port
            daemon_threads = True

        for port in ports:
            try:
                http = Http(("127.0.0.1", port), Door)
            except OSError:
                continue
            self._http, self.port = http, http.server_address[1]
            threading.Thread(target=http.serve_forever, kwargs={"poll_interval": 0.2}, name="ai-mcp",
                             daemon=True).start()
            return self.port
        return 0

    def stop(self) -> None:
        http, self._http, self.port = self._http, None, 0
        if http is not None:
            http.shutdown()
            http.server_close()
