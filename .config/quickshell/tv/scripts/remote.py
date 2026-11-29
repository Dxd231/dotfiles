#!/usr/bin/env python3
"""TV's phone remote (tv/Services/TvRemote.qml): a small web page on the LAN that drives TV, no app to install.

HTTP + WebSocket on 0.0.0.0:<port> (QS_TV_REMOTE_PORT, default 8787; the next free one up to +9). The page is
tv/remote/index.html (/font is the shell's Google Sans Flex for it). A phone pairs once by opening the QR code's URL (`#pair=<secret>`, one use, 120 s); it trades
the secret for a device token (POST /pair) that it keeps. Tokens are stored hashed in
<state>/quickshell/tv-remote.json (0600). Every WebSocket must send {"auth": <token>} first; nothing but the page
/pair and /show-code answer without one. POST /show-code (an unpaired app that found the TV) only tells TV to show
its pairing code, at most once per 3 s.

One JSON object per line on stdin (from TV), one per line on stdout (to TV). EOF on stdin ends the server.

TV -> here:
  {"id", "op": "pair"}               -> {"id", "ok": true, "url", "svg", "expires"}   a fresh one-time code
  {"id", "op": "devices"}            -> {"id", "ok": true, "devices": [{label, added, seen}]}
  {"id", "op": "forget"}             -> {"id", "ok": true}     drops every phone (open sockets close)
  {"op": "state", "state": {...}}    (no reply) sent to every phone as {"state": {...}}; "art" (a file path or
                                     file:// url) is rewritten to /art?..., only that one file is ever served
here -> TV (events, no id):
  {"ready": true, "ip", "port"}  {"paired": label}  {"clients": n}  {"showCode": true}
  {"cmd": "key", "name": up|down|left|right|ok|back|home}
  {"cmd": "media", "how": play-pause|next|previous}   {"cmd": "volume", "how": up|down|mute}
  {"cmd": "volume", "set": 0..100}   {"cmd": "seek", "by": seconds}   {"cmd": "seek", "to": seconds}   {"cmd": "text", "text": str}   {"cmd": "submit"}   {"cmd": "open"}
  {"cmd": "grow"} (the mini player back to full screen)
  {"cmd": "wheel", "dy": -10..10}
Phones send the same {"cmd": ...} objects over the WebSocket; anything else is dropped. Two more never reach TV:
  {"cmd": "pointer", "dx", "dy"}  {"cmd": "click", "button": left|right}
move and click the real pointer through ydotoold's socket (the same input_event datagrams `ydotool mousemove`
sends; no process per move), and only while the last state said TV is shown.

The phone app (~/Projects/qs-tv-remote) finds this server by mDNS: `_qstvremote._tcp` named after the host, TXT
v=1 id=<server id> (python-zeroconf; skipped with a warning when it is missing, or with QS_TV_REMOTE_MDNS=off). GET /info
answers {"app": "qs-tv-remote", "v": 1, "name": the advert's instance name, "id"} without a token: the app checks a host
with it and follows the TV by the id (random, kept in the store; the name can gain a "-2" after an mDNS clash).
"""
import asyncio
import hashlib
import hmac
import json
import mimetypes
import re
import os
import secrets
import socket
import struct
import subprocess
import sys
import threading
import time
import urllib.parse

from aiohttp import web, WSMsgType

HERE = os.path.dirname(os.path.abspath(__file__))
PAGE = os.path.join(HERE, "..", "remote", "index.html")
ICONS = os.path.join(HERE, "..", "..", "Components", "icons.json")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "quickshell")
STORE = os.path.join(STATE, "tv-remote.json")
PORT = int(os.environ.get("QS_TV_REMOTE_PORT") or 8787)
PAIR_SEC = 120
PAIR_TRIES = 5
SHOW_CODE_GAP = 3  # s between two "show the code" asks (anyone on the LAN may ask)

KEYS = {"up", "down", "left", "right", "ok", "back", "home"}
MEDIA = {"play-pause", "next", "previous"}
VOLUME = {"up", "down", "mute"}


def out(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


class Pointer:
    """ydotoold's virtual mouse: one struct input_event per datagram, like ydotool's own client (1.0.x)."""
    EV_SYN, EV_KEY, EV_REL = 0, 1, 2
    REL_X, REL_Y = 0, 1
    BUTTONS = {"left": 0x110, "right": 0x111}

    def __init__(self):
        self.path = os.environ.get("YDOTOOL_SOCKET") or os.path.join(
            os.environ.get("XDG_RUNTIME_DIR") or "/tmp", ".ydotool_socket")
        self.sock = None
        self.fx = self.fy = 0.0  # sub-pixel rest of the phone's deltas
        self.warned = False

    def _send(self, events):
        try:
            if self.sock is None:
                s = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
                s.connect(self.path)
                self.sock = s
            for t, c, v in events:
                self.sock.send(struct.pack("llHHi", 0, 0, t, c, v))
            self.warned = False
        except OSError as e:
            if self.sock:
                self.sock.close()
            self.sock = None
            if not self.warned:
                self.warned = True
                print(f"remote.py: ydotoold not reachable at {self.path}: {e}", file=sys.stderr, flush=True)

    def move(self, dx, dy):
        self.fx += dx
        self.fy += dy
        ix, iy = int(self.fx), int(self.fy)
        self.fx -= ix
        self.fy -= iy
        ev = []
        if ix:
            ev.append((self.EV_REL, self.REL_X, ix))
        if iy:
            ev.append((self.EV_REL, self.REL_Y, iy))
        if ev:
            self._send(ev + [(self.EV_SYN, 0, 0)])

    def click(self, button):
        code = self.BUTTONS[button]
        self._send([(self.EV_KEY, code, 1), (self.EV_SYN, 0, 0), (self.EV_KEY, code, 0), (self.EV_SYN, 0, 0)])


def lan_ip():
    # the address the default route leaves from (a UDP connect sends nothing)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("192.0.2.1", 9))
        return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        s.close()


def digest(token):
    return hashlib.sha256(token.encode()).hexdigest()


class Store:
    def __init__(self):
        self.devices = []  # {hash, label, added, seen}
        self.id = ""  # stable server id phones follow the TV by (outlives the port, IP and mDNS name)
        try:
            with open(STORE) as f:
                data = json.load(f)
            self.devices = data.get("devices", [])
            self.id = data.get("id", "")
        except (OSError, ValueError):
            pass
        if not self.id:
            self.id = secrets.token_hex(8)
            self.save()

    def save(self):
        os.makedirs(STATE, exist_ok=True)
        tmp = STORE + ".tmp"
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            json.dump({"id": self.id, "devices": self.devices}, f)
        os.replace(tmp, STORE)

    def add(self, label):
        token = secrets.token_urlsafe(32)
        now = int(time.time())
        self.devices.append({"hash": digest(token), "label": label, "added": now, "seen": now})
        self.save()
        return token

    def find(self, token):
        if not isinstance(token, str) or not token:
            return None
        h = digest(token)
        for d in self.devices:
            if hmac.compare_digest(d["hash"], h):
                return d
        return None

    def touch(self, d):
        d["seen"] = int(time.time())
        self.save()

    def clear(self):
        self.devices = []
        self.save()


def fill_icons(html):
    """The page's @ICON:name@ / @PATH:name@ marks -> the shell's own icon paths (Components/icons.json)."""
    try:
        with open(ICONS) as f:
            icons = json.load(f).get("filled", {})
    except (OSError, ValueError):
        icons = {}
    def sub(m):
        d = icons.get(m.group(2), "")
        if m.group(1) == "PATH":
            return d
        return f'<svg class="icon" viewBox="0 -960 960 960" aria-hidden="true"><path d="{d}"/></svg>'
    return re.sub(r"@(ICON|PATH):(\w+)@", sub, html)


def clean_cmd(m):
    """A phone's command, checked and clamped; None when it isn't one."""
    if not isinstance(m, dict):
        return None
    c = m.get("cmd")
    if c == "key" and m.get("name") in KEYS:
        return {"cmd": "key", "name": m["name"]}
    if c == "media" and m.get("how") in MEDIA:
        return {"cmd": "media", "how": m["how"]}
    if c == "volume" and m.get("how") in VOLUME:
        return {"cmd": "volume", "how": m["how"]}
    if c in ("submit", "open", "grow"):
        return {"cmd": c}
    num = lambda v: isinstance(v, (int, float)) and not isinstance(v, bool) and v == v
    if c == "volume" and num(m.get("set")):
        return {"cmd": "volume", "set": max(0, min(100, int(m["set"])))}
    if c == "seek" and num(m.get("to")):
        return {"cmd": "seek", "to": max(0.0, min(86400.0, float(m["to"])))}
    if c == "seek" and num(m.get("by")):
        return {"cmd": "seek", "by": max(-600, min(600, float(m["by"])))}
    if c == "wheel" and num(m.get("dy")):
        return {"cmd": "wheel", "dy": max(-10, min(10, int(m["dy"])))}
    if c == "pointer" and num(m.get("dx")) and num(m.get("dy")):
        return {"cmd": "pointer", "dx": max(-400.0, min(400.0, float(m["dx"]))),
                "dy": max(-400.0, min(400.0, float(m["dy"])))}
    if c == "click" and m.get("button") in Pointer.BUTTONS:
        return {"cmd": "click", "button": m["button"]}
    if c == "text" and isinstance(m.get("text"), str):
        return {"cmd": "text", "text": m["text"][:200]}
    return None


class Remote:
    def __init__(self):
        self.store = Store()
        self.ip = lan_ip()
        self.port = PORT
        self.pair = None  # {secret, expires, tries}
        self.code_asked = 0.0
        self.clients = {}  # ws -> device
        self.state = {}
        self.art = None  # the one local file /art may serve
        self.pointer = Pointer()

    # ---- TV's side ----
    def tv_line(self, line):
        try:
            m = json.loads(line)
        except ValueError:
            return
        if not isinstance(m, dict):
            return
        op, rid = m.get("op"), m.get("id")
        if op == "state":
            self.set_state(m.get("state") or {})
        elif op == "pair":
            out(dict(self.new_pair(), id=rid, ok=True))
        elif op == "devices":
            out({"id": rid, "ok": True,
                 "devices": [{k: d[k] for k in ("label", "added", "seen")} for d in self.store.devices]})
        elif op == "forget":
            self.store.clear()
            self.pair = None
            for ws in list(self.clients):
                asyncio.ensure_future(ws.close(code=4001, message=b"forgotten"))
            out({"id": rid, "ok": True})
        elif rid is not None:
            out({"id": rid, "ok": False, "error": "unknown op"})

    def new_pair(self):
        secret = secrets.token_urlsafe(12)
        self.pair = {"secret": secret, "expires": time.time() + PAIR_SEC, "tries": 0}
        url = f"http://{self.ip}:{self.port}/#pair={secret}"
        try:
            svg = subprocess.run(["qrencode", "-t", "SVG", "-m", "1", "-o", "-", url],
                                 capture_output=True, text=True, timeout=5).stdout
        except (OSError, subprocess.TimeoutExpired):
            svg = ""
        return {"url": url, "svg": svg, "expires": int(self.pair["expires"])}

    def set_state(self, st):
        st = dict(st)
        art = st.get("art") or ""
        if art.startswith("file://"):
            art = urllib.parse.unquote(urllib.parse.urlparse(art).path)
        if art.startswith("/"):
            self.art = art
            st["art"] = "/art?v=" + hashlib.sha1(art.encode()).hexdigest()[:12]
        elif not art.startswith(("http://", "https://")):
            st["art"] = ""
        self.state = st
        self.broadcast({"state": st})

    def broadcast(self, obj):
        data = json.dumps(obj, ensure_ascii=False)
        for ws in list(self.clients):
            if not ws.closed:
                asyncio.ensure_future(ws.send_str(data))

    def count(self):
        out({"clients": len(self.clients)})

    # ---- the phone's side ----
    async def page(self, req):
        try:
            with open(PAGE, encoding="utf-8") as f:
                body = fill_icons(f.read()).encode()
        except OSError:
            body = b"<!doctype html><title>TV remote</title><p>The remote page is missing.</p>"
        return web.Response(body=body, content_type="text/html", charset="utf-8",
                            headers={"Cache-Control": "no-store"})

    async def font(self, req):
        # the shell's own type on the phone (fontconfig's file for Google Sans Flex; no token, it is only a font)
        try:
            path = subprocess.run(["fc-match", "-f", "%{file}", "Google Sans Flex"],
                                  capture_output=True, text=True, timeout=5).stdout
        except (OSError, subprocess.TimeoutExpired):
            path = ""
        if "GoogleSansFlex" not in path or not os.path.isfile(path):
            raise web.HTTPNotFound()
        return web.FileResponse(path, headers={"Cache-Control": "max-age=2592000", "Content-Type": "font/ttf"})

    async def do_pair(self, req):
        try:
            m = await req.json()
        except ValueError:
            raise web.HTTPBadRequest()
        p = self.pair
        if not p or time.time() > p["expires"]:
            raise web.HTTPGone(text="This code has expired. Show a new one on the TV.")
        if not isinstance(m.get("secret"), str) or not hmac.compare_digest(m["secret"], p["secret"]):
            p["tries"] += 1
            if p["tries"] >= PAIR_TRIES:
                self.pair = None
            raise web.HTTPForbidden(text="Wrong code.")
        self.pair = None
        label = str(m.get("label") or "Phone")[:40]
        token = self.store.add(label)
        out({"paired": label})
        return web.json_response({"token": token})

    async def show_code(self, req):
        # an unpaired phone found the TV and asks it to show its pairing code (the code itself never leaves the TV)
        origin = req.headers.get("Origin")
        if origin and urllib.parse.urlparse(origin).netloc != req.host:
            raise web.HTTPForbidden()
        now = time.monotonic()
        if now - self.code_asked < SHOW_CODE_GAP:
            raise web.HTTPTooManyRequests()
        self.code_asked = now
        out({"showCode": True})
        return web.json_response({"ok": True})

    async def get_art(self, req):
        d = self.store.find(req.query.get("t"))
        if not d or not self.art or not os.path.isfile(self.art):
            raise web.HTTPNotFound()
        ctype = mimetypes.guess_type(self.art)[0] or "application/octet-stream"
        if not ctype.startswith("image/"):
            raise web.HTTPNotFound()
        return web.FileResponse(self.art, headers={"Cache-Control": "max-age=3600", "Content-Type": ctype})

    async def ws(self, req):
        origin = req.headers.get("Origin")
        if origin and urllib.parse.urlparse(origin).netloc != req.host:
            raise web.HTTPForbidden()
        ws = web.WebSocketResponse(heartbeat=20)
        await ws.prepare(req)
        dev = None
        try:
            first = await ws.receive(timeout=10)
            if first.type == WSMsgType.TEXT:
                try:
                    dev = self.store.find(json.loads(first.data).get("auth"))
                except (ValueError, AttributeError):
                    dev = None
            if not dev:
                if first.type == WSMsgType.TEXT:  # a real try with a bad token (not a socket that went away)
                    await ws.send_str(json.dumps({"error": "unpaired"}))
                    await ws.close(code=4003, message=b"unpaired")
                return ws
            self.store.touch(dev)
            self.clients[ws] = dev
            self.count()
            await ws.send_str(json.dumps({"hello": dev["label"], "state": self.state}, ensure_ascii=False))
            async for msg in ws:
                if msg.type != WSMsgType.TEXT:
                    continue
                try:
                    cmd = clean_cmd(json.loads(msg.data))
                except ValueError:
                    cmd = None
                if not cmd:
                    continue
                if cmd["cmd"] in ("pointer", "click"):
                    # the real pointer moves only over TV (a hidden TV leaves the desktop alone)
                    if self.state.get("shown"):
                        if cmd["cmd"] == "pointer":
                            self.pointer.move(cmd["dx"], cmd["dy"])
                        else:
                            self.pointer.click(cmd["button"])
                else:
                    out(cmd)
        except asyncio.TimeoutError:
            pass
        finally:
            if self.clients.pop(ws, None) is not None:
                self.count()
        return ws


MDNS_TYPE = "_qstvremote._tcp.local."
PROTO_V = 1
# the mDNS instance name phones follow the TV by: the hostname, unless a clash made zeroconf rename it ("host-2")
advertised = {"name": socket.gethostname(), "id": ""}


async def info(_req):
    return web.json_response({"app": "qs-tv-remote", "v": PROTO_V, "name": advertised["name"],
                              "id": advertised["id"]})


async def advertise(ip, port):
    if os.environ.get("QS_TV_REMOTE_MDNS") == "off":  # scratch/test runs stay off the LAN
        return None
    try:
        from zeroconf import IPVersion
        from zeroconf.asyncio import AsyncServiceInfo, AsyncZeroconf
    except ImportError:
        print("remote: python-zeroconf missing, no mDNS advert", file=sys.stderr)
        return None
    host = socket.gethostname()
    si = AsyncServiceInfo(MDNS_TYPE, f"{host}.{MDNS_TYPE}", port=port, properties={"v": str(PROTO_V), "id": advertised["id"]},
                          server=f"{host}.local.", parsed_addresses=[ip])
    zc = AsyncZeroconf(ip_version=IPVersion.V4Only)
    try:
        await zc.async_register_service(si, allow_name_change=True)
    except Exception as e:  # a broken network must not take the remote down
        print(f"remote: mDNS advert failed: {e}", file=sys.stderr)
        await zc.async_close()
        return None
    advertised["name"] = si.name.removesuffix("." + MDNS_TYPE)
    return zc


async def main():
    r = Remote()
    advertised["id"] = r.store.id
    app = web.Application(client_max_size=64 * 1024)
    app.router.add_get("/", r.page)
    app.router.add_get("/font", r.font)
    app.router.add_post("/pair", r.do_pair)
    app.router.add_post("/show-code", r.show_code)
    app.router.add_get("/art", r.get_art)
    app.router.add_get("/ws", r.ws)
    app.router.add_get("/info", info)
    runner = web.AppRunner(app, access_log=None)
    await runner.setup()
    for port in range(PORT, PORT + 10):
        try:
            await web.TCPSite(runner, "0.0.0.0", port).start()
            r.port = port
            break
        except OSError:
            continue
    else:
        out({"ready": False, "error": "no free port"})
        return
    loop = asyncio.get_running_loop()
    done = asyncio.Event()

    def reader():
        for line in sys.stdin:
            loop.call_soon_threadsafe(r.tv_line, line)
        loop.call_soon_threadsafe(done.set)

    threading.Thread(target=reader, daemon=True).start()
    zc = await advertise(r.ip, r.port)
    out({"ready": True, "ip": r.ip, "port": r.port})
    await done.wait()
    if zc:
        await zc.async_close()
    for ws in list(r.clients):
        await ws.close()
    await runner.cleanup()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
