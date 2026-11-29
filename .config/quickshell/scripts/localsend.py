#!/usr/bin/env python3
"""LocalSend (protocol v2) for the shell: receive into ~/Downloads and send to nearby devices, in place
of the LocalSend app. Protocol: https://github.com/localsend/protocol

  localsend.py --state DIR [--port 53317] [--mport 53317] [--dest DIR] [--socket PATH] [--alias NAME]

The main shell owns it (Services/LocalSend.qml): commands arrive as JSON lines on stdin, events leave as
JSON lines on stdout. Finder talks to the same worker over the Unix socket (default
$XDG_RUNTIME_DIR/qs-localsend.sock): the same commands, and every event goes to every listener.

Identity: the first run copies the LocalSend app's alias, certificate and key (so phones that know this
PC keep knowing it), else makes its own with openssl. Kept in DIR/identity.json, DIR/cert.pem, DIR/key.pem.
Devices whose transfers were accepted with `remember`, or that took a send of ours, are known (DIR/known.json)
and go through unasked. Every finished receive is noted in DIR/history.jsonl ({fingerprint, alias, at, paths}),
which Finder's helper reads for a device's received files.

Commands: {cmd: scan, quiet} (quiet: announce only, no sweep) · {cmd: hello} (resend ready + devices + known)
  · {cmd: accept, session, remember} · {cmd: decline, session} · {cmd: cancel, session} (a receive)
  · {cmd: send, sid, to, paths} · {cmd: stop, sid} (a send) · {cmd: forget, fingerprint}
  · {cmd: restore, fingerprint, entry} (undo a forget)
  · {cmd: visibility, mode} (who may find us and send: everyone | known | off; kept in DIR/visibility)
Events: ready {…, visibility} · visibility {mode} · status {listening, error} · devices {list} · known {list: [{fingerprint, alias, deviceType, last}]}
  · forgot {fingerprint, entry} · recv {session, state, from, files, done, total, dir, paths}
  · message {from, text} · send {sid, to, state, done, total, count, error}
recv states: asking → receiving → done | declined | cancelled | failed
send states: preparing → waiting → sending → done | declined | busy | failed | stopped
"""
import argparse
import datetime
import fcntl
import hashlib
import http.client
import http.server
import ipaddress
import json
import mimetypes
import os
import secrets
import select
import socket
import ssl
import struct
import subprocess
import sys
import threading
import time
import urllib.parse
from concurrent.futures import ThreadPoolExecutor

GROUP = "224.0.0.167"
API = "/api/localsend/v2/"
VERSION = "2.1"
ASK_SEC = 120          # an unanswered request is declined after this
IDLE_SEC = 90          # an accepted session with no upload for this long is dropped
CHUNK = 1 << 16

A = None               # parsed args
me = {}                # our info (alias, fingerprint, ...)
out_lock = threading.Lock()
clients = set()        # socket client files
devices = {}           # fingerprint -> device
dev_lock = threading.Lock()
known = {}             # fingerprint -> {alias, deviceType, last}
sessions = {}          # receive sessions by id
sess_lock = threading.Lock()
sends = {}             # sid -> {"stop": Event, "conn": HTTPSConnection|None, "session": str|None, "dev": dict}
listening = False
last_sweep = 0.0
VIS_MODES = ("everyone", "known", "off")
visibility = "everyone"   # who may find us (answered announcements, register) and send to us


# ---- io ----
def emit(o):
    line = json.dumps(o, ensure_ascii=False) + "\n"
    with out_lock:
        try:
            sys.stdout.write(line)
            sys.stdout.flush()
        except (BrokenPipeError, ValueError):
            os._exit(0)
        for c in list(clients):
            try:
                c.write(line.encode())
                c.flush()
            except OSError:
                clients.discard(c)


def log(*a):
    print("localsend:", *a, file=sys.stderr, flush=True)


def save_json(path, data):
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
    os.replace(tmp, path)


# ---- identity ----
def load_identity():
    st = A.state
    os.makedirs(st, exist_ok=True)
    idp, cert, key = (os.path.join(st, n) for n in ("identity.json", "cert.pem", "key.pem"))
    if not (os.path.exists(idp) and os.path.exists(cert) and os.path.exists(key)):
        ident = None
        prefs = os.path.expanduser("~/.local/share/org.localsend.localsend_app/shared_preferences.json")
        try:
            with open(prefs) as f:
                p = json.load(f)
            ctx = json.loads(p["flutter.ls_security_context"])
            with open(cert, "w") as f:
                f.write(ctx["certificate"])
            fd = os.open(key, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "w") as f:
                f.write(ctx["privateKey"])
            ident = {"alias": p.get("flutter.ls_alias") or socket.gethostname(), "from": "app"}
        except (OSError, KeyError, ValueError):
            subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", cert,
                            "-days", "3650", "-subj", "/CN=LocalSend User"], check=True, capture_output=True)
            os.chmod(key, 0o600)
            ident = {"alias": socket.gethostname(), "from": "new"}
        save_json(idp, ident)
    with open(idp) as f:
        ident = json.load(f)
    with open(cert) as f:
        der = ssl.PEM_cert_to_DER_cert(f.read())
    me.update({
        "alias": A.alias or ident["alias"], "version": VERSION, "deviceModel": "Linux", "deviceType": "desktop",
        "fingerprint": hashlib.sha256(der).hexdigest().upper(), "port": A.port, "protocol": "https",
        "download": False,
    })
    return cert, key


def load_known():
    try:
        with open(os.path.join(A.state, "known.json")) as f:
            known.update(json.load(f))
    except (OSError, ValueError):
        pass


def load_visibility():
    global visibility
    try:
        with open(os.path.join(A.state, "visibility")) as f:
            v = f.read().strip()
        if v in VIS_MODES:
            visibility = v
    except OSError:
        pass


def set_visibility(mode):
    global visibility
    if mode not in VIS_MODES:
        return
    visibility = mode
    os.makedirs(A.state, exist_ok=True)
    with open(os.path.join(A.state, "visibility"), "w") as f:
        f.write(mode)
    emit({"event": "visibility", "mode": mode})


def allowed(fp):
    """May this device see us / send to us? Our own sends and scans work in every mode."""
    return visibility == "everyone" or (visibility == "known" and fp in known)


def emit_known():
    emit({"event": "known", "list": [dict(v, fingerprint=fp) for fp, v in known.items()]})


def known_changed():
    save_json(os.path.join(A.state, "known.json"), known)
    emit_known()
    emit_devices()


def remember(info):
    known[info["fingerprint"]] = {"alias": info.get("alias", ""), "deviceType": info.get("deviceType") or "desktop",
                                  "last": int(time.time())}
    known_changed()


def note_received(s, paths):
    """One line per finished receive, for the device's received files in Finder."""
    if not s["from"].get("fingerprint") or not paths:
        return
    line = json.dumps({"fingerprint": s["from"]["fingerprint"], "alias": s["from"].get("alias", ""),
                       "at": int(time.time()), "paths": paths}, ensure_ascii=False)
    try:
        with open(os.path.join(A.state, "history.jsonl"), "a") as f:
            f.write(line + "\n")
    except OSError as e:
        log("history:", e)


# ---- devices ----
def dev_public(d):
    return {k: d.get(k) for k in ("fingerprint", "alias", "deviceModel", "deviceType", "ip", "port", "protocol")} | {
        "known": d["fingerprint"] in known}


def emit_devices():
    with dev_lock:
        lst = sorted((dev_public(d) for d in devices.values()), key=lambda d: d["alias"].lower())
    emit({"event": "devices", "list": lst})


def add_device(info, ip):
    fp = info.get("fingerprint")
    if not fp or fp == me["fingerprint"] or not info.get("alias"):
        return
    d = {"fingerprint": fp, "alias": info["alias"], "deviceModel": info.get("deviceModel"),
         "deviceType": info.get("deviceType") or "desktop", "ip": ip, "port": int(info.get("port") or 53317),
         "protocol": info.get("protocol") or "https", "seen": time.time()}
    with dev_lock:
        old = devices.get(fp)
        devices[fp] = d
        changed = not old or any(old.get(k) != d[k] for k in ("alias", "ip", "port", "protocol", "deviceType"))
    if changed:
        emit_devices()


def iface_addrs():
    """IPv4 addresses of the up, non-loopback interfaces."""
    res = []
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        for _, name in socket.if_nameindex():
            if name == "lo":
                continue
            try:
                r = fcntl.ioctl(s.fileno(), 0x8915, struct.pack("256s", name.encode()[:15]))  # SIOCGIFADDR
                res.append((name, socket.inet_ntoa(r[20:24])))
            except OSError:
                pass
    finally:
        s.close()
    return res


def announce(is_announce=True):
    msg = json.dumps(dict(me, announce=is_announce)).encode()
    for name, addr in iface_addrs() or [("", "0.0.0.0")]:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        try:
            s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 2)
            s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(addr))
            s.sendto(msg, (GROUP, A.mport))
        except OSError:
            pass
        finally:
            s.close()


CERT = ()  # (cert, key): also shown as our client certificate, LocalSend 1.18 asks senders for one


def https(dev, timeout=5):
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    if CERT:
        ctx.load_cert_chain(*CERT)
    if dev.get("protocol") == "http":
        return http.client.HTTPConnection(dev["ip"], dev["port"], timeout=timeout)
    return http.client.HTTPSConnection(dev["ip"], dev["port"], timeout=timeout, context=ctx)


def post_json(dev, path, body, timeout=5, conn_box=None):
    c = https(dev, timeout)
    if conn_box is not None:
        conn_box["conn"] = c
    try:
        data = json.dumps(body).encode() if body is not None else b""
        c.request("POST", API + path, body=data, headers={"Content-Type": "application/json"})
        r = c.getresponse()
        raw = r.read()
        try:
            return r.status, json.loads(raw) if raw else None
        except ValueError:
            return r.status, None
    finally:
        c.close()


def register_with(info, ip):
    """Answer an announcement: POST our info to them, else a multicast reply."""
    dev = {"ip": ip, "port": int(info.get("port") or 53317), "protocol": info.get("protocol") or "https"}
    try:
        st, body = post_json(dev, "register", me, timeout=3)
        if st == 200 and body:
            add_device(dict(body, port=dev["port"], protocol=dev["protocol"]), ip)
            return
    except (OSError, http.client.HTTPException):
        pass
    announce(False)


def multicast_loop():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    if hasattr(socket, "SO_REUSEPORT"):
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
    s.bind(("", A.mport))
    joined = set()

    def join():
        for _, addr in iface_addrs() + [("", "0.0.0.0")]:
            if addr in joined:
                continue
            try:
                s.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP,
                             socket.inet_aton(GROUP) + socket.inet_aton(addr))
                joined.add(addr)
            except OSError:
                pass
    join()
    s.settimeout(30)
    while True:
        try:
            data, (ip, _) = s.recvfrom(65535)
        except socket.timeout:
            join()   # an interface that came up later (Wi-Fi after resume)
            continue
        try:
            info = json.loads(data)
        except ValueError:
            continue
        if not isinstance(info, dict) or info.get("fingerprint") == me["fingerprint"]:
            continue
        add_device(info, ip)
        if (info.get("announce") or info.get("announcement")) and allowed(info.get("fingerprint", "")):
            threading.Thread(target=register_with, args=(info, ip), daemon=True).start()


def sweep():
    """HTTP discovery fallback for networks that drop multicast: register with every host of our /24s."""
    hosts = []
    for _, addr in iface_addrs():
        ip = ipaddress.ip_address(addr)
        if not ip.is_private or str(ip).startswith("100."):
            continue
        net = ipaddress.ip_network(addr + "/24", strict=False)
        hosts += [str(h) for h in net.hosts() if str(h) != addr]

    def one(h):
        dev = {"ip": h, "port": 53317, "protocol": "https"}
        try:
            st, body = post_json(dev, "register", me, timeout=1.2)
            if st == 200 and body:
                add_device(dict(body, port=53317, protocol="https"), h)
        except (OSError, http.client.HTTPException):
            pass
    with ThreadPoolExecutor(48) as ex:
        list(ex.map(one, hosts))


def scan(quiet=False):
    # devices answer every announcement while their LocalSend is open; one silent for 2 min is gone
    # (Finder announces every 30 s while it runs, so that is four missed answers)
    with dev_lock:
        old = [fp for fp, d in devices.items() if time.time() - d["seen"] > 120]
        for fp in old:
            del devices[fp]
    if old:
        emit_devices()
    announce(True)
    if quiet:
        return

    def later():
        global last_sweep
        time.sleep(2)
        with dev_lock:
            empty = not devices
        # the sweep knocks on 254 addresses: at most once a minute (Finder's card scans every 6 s)
        if empty and time.time() - last_sweep > 60:
            last_sweep = time.time()
            sweep()
    threading.Thread(target=later, daemon=True).start()


# ---- receiving ----
def free_name(p):
    """"name 2.ext", "name 3.ext"... like Finder (files/helper/src/trash.rs free_name)."""
    if not os.path.lexists(p):
        return p
    parent, name = os.path.split(p)
    cut = name.find(".", 1) if not os.path.isdir(p) else -1
    stem, ext = (name[:cut], name[cut:]) if cut > 0 else (name, "")
    n = 1
    head, _, tail = stem.rpartition(" ")
    if head and tail.isdigit() and int(tail) >= 2:
        stem, n = head, int(tail)
    while True:
        n += 1
        c = os.path.join(parent, f"{stem} {n}{ext}")
        if not os.path.lexists(c):
            return c


def safe_parts(name):
    parts = [x for x in name.replace("\\", "/").split("/") if x not in ("", ".", "..")]
    return [x.replace("\0", "") for x in parts] or ["file"]


def recv_event(s, state, **kw):
    emit(dict({"event": "recv", "session": s["id"], "state": state, "from": s["from"],
               "files": s["list"], "done": s["done"], "total": s["total"], "dir": A.dest}, **kw))


def end_session(s, state, **kw):
    with sess_lock:
        if sessions.get(s["id"]) is not s:
            return
        del sessions[s["id"]]
    s["state"] = state
    if state == "done":
        note_received(s, kw.get("paths") or [])
    else:
        for f in s["files"].values():
            if f.get("part") and os.path.exists(f["part"]):
                os.unlink(f["part"])
    recv_event(s, state, **kw)


def idle_watch(s):
    while s["id"] in sessions:
        time.sleep(5)
        if s["state"] == "receiving" and time.time() - s["touched"] > IDLE_SEC:
            end_session(s, "failed", error="The sender stopped")


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def reply(self, code, body=None):
        data = json.dumps(body).encode() if body is not None else b""
        try:
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        except OSError:   # the peer already hung up
            self.close_connection = True

    def body(self):
        n = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(n) if n else b""
        try:
            return json.loads(raw) if raw else {}
        except ValueError:
            return None

    def do_GET(self):
        u = urllib.parse.urlparse(self.path)
        if u.path in (API + "info", "/api/localsend/v1/info"):
            return self.reply(200, me)
        self.reply(404)

    def do_POST(self):
        u = urllib.parse.urlparse(self.path)
        q = {k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()}
        ip = self.client_address[0]
        if u.path == API + "register":
            info = self.body()
            if info:
                add_device(info, ip)
            if not allowed((info or {}).get("fingerprint", "")):
                return self.reply(403)
            return self.reply(200, me)
        if u.path == API + "prepare-upload":
            return self.prepare(self.body(), ip)
        if u.path == API + "upload":
            return self.upload(q, ip)
        if u.path == API + "cancel":
            with sess_lock:
                s = sessions.get(q.get("sessionId", ""))
            if s and s["ip"] == ip:
                if s["state"] == "asking":
                    s["decision"] = "cancelled"
                    s["ev"].set()
                else:
                    end_session(s, "cancelled")
            return self.reply(200)
        self.reply(404)

    def body_chunks(self, chunked, n):
        """The request body in pieces: Content-Length bytes, or chunked transfer encoding (the official
        LocalSend client streams uploads that way)."""
        if not chunked:
            got = 0
            while got < n:
                c = self.rfile.read(min(CHUNK, n - got))
                if not c:
                    return
                got += len(c)
                yield c
            return
        while True:
            size = int(self.rfile.readline(1024).split(b";")[0].strip() or b"0", 16)
            if size == 0:
                while self.rfile.readline(1024) not in (b"\r\n", b"\n", b""):
                    pass   # trailers
                return
            while size:
                c = self.rfile.read(min(CHUNK, size))
                if not c:
                    raise ValueError("The transfer broke off")
                size -= len(c)
                yield c
            self.rfile.readline(16)   # the CRLF after each chunk

    def peer_gone(self):
        """The sender dropped its waiting request (it stopped before we answered)."""
        sock = self.connection
        r, _, _ = select.select([sock], [], [], 0)
        if not r:
            return False
        try:
            sock.setblocking(False)
            return sock.recv(1) == b""
        except (ssl.SSLWantReadError, BlockingIOError):
            return False
        except OSError:
            return True
        finally:
            try:
                sock.setblocking(True)
            except OSError:
                pass

    def prepare(self, b, ip):
        if not b or not isinstance(b.get("files"), dict) or not isinstance(b.get("info"), dict):
            return self.reply(400)
        info = b["info"]
        if not allowed(info.get("fingerprint", "")):
            return self.reply(403)
        frm = {"fingerprint": info.get("fingerprint", ""), "alias": info.get("alias", "?"),
               "deviceType": info.get("deviceType") or "desktop", "deviceModel": info.get("deviceModel"), "ip": ip,
               "known": info.get("fingerprint", "") in known}
        add_device(dict(info, port=info.get("port") or 53317), ip)
        files = {}
        for fid, f in b["files"].items():
            if isinstance(f, dict):
                files[str(fid)] = {"id": str(fid), "name": str(f.get("fileName") or "file"),
                                   "size": int(f.get("size") or 0), "type": str(f.get("fileType") or ""),
                                   "preview": f.get("preview")}
        if not files:
            return self.reply(204)
        # a text message: shown, not saved
        if all(f["type"].startswith("text/plain") and isinstance(f["preview"], str) for f in files.values()):
            for f in files.values():
                emit({"event": "message", "from": frm, "text": f["preview"]})
            return self.reply(204)
        with sess_lock:
            if any(s["state"] in ("asking", "receiving") for s in sessions.values()):
                return self.reply(409)
            s = {"id": secrets.token_hex(8), "ip": ip, "from": frm, "files": files, "state": "asking",
                 "ev": threading.Event(), "decision": None, "done": 0, "touched": time.time(),
                 "total": sum(f["size"] for f in files.values()),
                 "list": [{"id": f["id"], "name": f["name"], "size": f["size"], "type": f["type"]} for f in files.values()],
                 "tops": {}, "paths": []}
            sessions[s["id"]] = s
        if frm["known"]:
            s["decision"] = "accept"
        else:
            recv_event(s, "asking")
            end = time.time() + ASK_SEC
            while not s["ev"].wait(0.5) and time.time() < end:
                if self.peer_gone():
                    s["decision"] = "cancelled"
                    break
        if s["decision"] != "accept":
            end_session(s, "declined" if s["decision"] in (None, "decline") else "cancelled")
            return self.reply(403)
        if s.get("remember") and frm["fingerprint"]:
            remember(info)
        for f in files.values():
            f["token"] = secrets.token_hex(12)
        s["state"] = "receiving"
        s["touched"] = time.time()
        recv_event(s, "receiving")
        threading.Thread(target=idle_watch, args=(s,), daemon=True).start()
        self.reply(200, {"sessionId": s["id"], "files": {fid: f["token"] for fid, f in files.items()}})

    def upload(self, q, ip):
        with sess_lock:
            s = sessions.get(q.get("sessionId", ""))
        f = s["files"].get(q.get("fileId", "")) if s else None
        if not s or s["state"] != "receiving":
            self.close_connection = True
            return self.reply(409 if s else 400)
        if s["ip"] != ip or not f or f.get("token") != q.get("token") or f.get("final"):
            self.close_connection = True
            return self.reply(403)
        parts = safe_parts(f["name"])
        # a top-level name already in Downloads (a file, or the folder a sent folder starts with) gets a
        # free name once per session, so all of a folder's files land in the same new folder
        with sess_lock:
            top = s["tops"].get(parts[0])
            if top is None:
                top = os.path.basename(free_name(os.path.join(A.dest, parts[0])))
                s["tops"][parts[0]] = top
                if len(parts) > 1:
                    os.makedirs(os.path.join(A.dest, top), exist_ok=True)
        final = os.path.join(A.dest, top, *parts[1:])
        os.makedirs(os.path.dirname(final), exist_ok=True)
        part = os.path.join(os.path.dirname(final), "." + os.path.basename(final) + ".part")
        f["part"] = part
        chunked = "chunked" in (self.headers.get("Transfer-Encoding") or "").lower()
        n = f["size"] if chunked else int(self.headers.get("Content-Length") or 0)
        got = 0
        last = 0
        complete = False
        try:
            with open(part, "wb") as w:
                for chunk in self.body_chunks(chunked, n):
                    w.write(chunk)
                    got += len(chunk)
                    s["done"] += len(chunk)
                    s["touched"] = time.time()
                    if s["state"] != "receiving":
                        break
                    now = time.monotonic()
                    if now - last > 0.1:
                        last = now
                        recv_event(s, "receiving")
                else:
                    complete = chunked or got >= n
        except (OSError, ValueError) as e:
            self.close_connection = True
            if os.path.exists(part):
                os.unlink(part)
            end_session(s, "failed", error=str(e))
            return self.reply(500)
        if s["state"] != "receiving" or not complete:
            self.close_connection = True
            if os.path.exists(part):
                os.unlink(part)
            if s["state"] == "receiving":
                end_session(s, "failed", error="The transfer broke off")
            return self.reply(500)
        if os.path.lexists(final):
            final = free_name(final)
        os.replace(part, final)
        f["part"] = None
        f["final"] = final
        s["paths"].append(final)
        self.reply(200)
        if all(x.get("final") for x in s["files"].values()):
            tops = sorted({os.path.join(A.dest, t) for t in s["tops"].values()})
            end_session(s, "done", paths=tops)
        else:
            recv_event(s, "receiving")


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def server_bind(self):
        # HTTPServer's own server_bind asks getfqdn(), a reverse DNS lookup that can stall for seconds
        http.server.socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = "localhost", self.server_address[1]


def serve(cert, key):
    global listening
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    warned = False
    while True:
        try:
            srv = Server(("0.0.0.0", A.port), Handler)
            break
        except OSError as e:
            if not warned:
                emit({"event": "status", "listening": False, "error": "busy" if e.errno == 98 else str(e)})
                warned = True
            time.sleep(10)
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True, do_handshake_on_connect=False)
    listening = True
    emit({"event": "status", "listening": True, "error": ""})
    scan()
    srv.serve_forever()


# ---- sending ----
def send_files(sid, fp, paths):
    st = {"stop": threading.Event(), "conn": None, "session": None}
    sends[sid] = st
    with dev_lock:
        dev = dict(devices.get(fp) or {})
    base = {"event": "send", "sid": sid, "to": fp}
    if not dev:
        emit(dict(base, state="failed", error="Device is gone"))
        return
    st["dev"] = dev
    files = {}
    for p in paths:
        p = os.path.abspath(p)
        root = os.path.dirname(p.rstrip("/"))
        walk = [(p, None)] if not os.path.isdir(p) else [
            (os.path.join(d, n), None) for d, ds, ns in os.walk(p) for n in sorted(ns)]
        for fpth, _ in walk:
            try:
                stt = os.stat(fpth)
            except OSError:
                continue
            fid = secrets.token_hex(8)
            files[fid] = {"path": fpth, "meta": {
                "id": fid, "fileName": os.path.relpath(fpth, root), "size": stt.st_size,
                "fileType": mimetypes.guess_type(fpth)[0] or "application/octet-stream", "sha256": None,
                "preview": None, "metadata": {
                    "modified": datetime.datetime.fromtimestamp(stt.st_mtime).astimezone().isoformat(),
                    "accessed": datetime.datetime.fromtimestamp(stt.st_atime).astimezone().isoformat()}}}
    total = sum(f["meta"]["size"] for f in files.values())
    base.update(total=total, count=len(files), alias=dev.get("alias", ""))
    if not files:
        emit(dict(base, state="failed", done=0, error="Nothing to send"))
        return
    emit(dict(base, state="waiting", done=0))
    try:
        code, body = post_json(dev, "prepare-upload", {"info": me, "files": {k: f["meta"] for k, f in files.items()}},
                               timeout=ASK_SEC + 60, conn_box=st)
    except (OSError, http.client.HTTPException) as e:
        stopped = st["stop"].is_set()
        emit(dict(base, state="stopped" if stopped else "failed", done=0, error="" if stopped else str(e)))
        sends.pop(sid, None)
        return
    if code == 204:
        remember(dev)
        emit(dict(base, state="done", done=total))
        return
    if code != 200 or not body:
        state = {403: "declined", 409: "busy", 401: "failed"}.get(code, "failed")
        emit(dict(base, state=state, done=0, error="PIN required" if code == 401 else f"HTTP {code}"))
        return
    st["session"] = body.get("sessionId")
    tokens = body.get("files") or {}
    total = sum(files[k]["meta"]["size"] for k in tokens if k in files)
    base.update(total=total, count=len(tokens))
    done = 0
    last = 0
    emit(dict(base, state="sending", done=0))
    try:
        for fid, tok in tokens.items():
            if fid not in files:
                continue
            f = files[fid]
            q = urllib.parse.urlencode({"sessionId": st["session"], "fileId": fid, "token": tok})
            c = https(dev, 30)
            st["conn"] = c
            c.putrequest("POST", API + "upload?" + q)
            c.putheader("Content-Type", "application/octet-stream")
            c.putheader("Content-Length", str(f["meta"]["size"]))
            c.endheaders()
            with open(f["path"], "rb") as r:
                while True:
                    if st["stop"].is_set():
                        raise InterruptedError
                    chunk = r.read(CHUNK)
                    if not chunk:
                        break
                    c.send(chunk)
                    done += len(chunk)
                    now = time.monotonic()
                    if now - last > 0.1:
                        last = now
                        emit(dict(base, state="sending", done=done))
            resp = c.getresponse()
            resp.read()
            c.close()
            if resp.status != 200:
                raise OSError(f"HTTP {resp.status}")
        remember(dev)
        emit(dict(base, state="done", done=done))
    except (OSError, http.client.HTTPException, InterruptedError) as e:
        stopped = st["stop"].is_set()
        if st["session"]:
            try:
                post_json(dev, "cancel?" + urllib.parse.urlencode({"sessionId": st["session"]}), None, timeout=3)
            except (OSError, http.client.HTTPException):
                pass
        emit(dict(base, state="stopped" if stopped else "failed", done=done, error="" if stopped else str(e)))
    finally:
        sends.pop(sid, None)


def stop_send(sid):
    st = sends.get(sid)
    if not st:
        return
    st["stop"].set()
    c = st.get("conn")
    if c and not st.get("session"):
        # still waiting for the answer: drop the request (the receiver sees it go)
        try:
            c.sock and c.sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass


# ---- commands ----
def handle(o):
    cmd = o.get("cmd")
    if cmd == "hello":
        emit(dict({"event": "ready", "dest": A.dest, "listening": listening, "visibility": visibility}, **me))
        emit_devices()
        emit_known()
        with sess_lock:
            for s in sessions.values():
                recv_event(s, s["state"])
    elif cmd == "scan":
        scan(bool(o.get("quiet")))
    elif cmd in ("accept", "decline"):
        with sess_lock:
            s = sessions.get(o.get("session", ""))
        if s and s["state"] == "asking":
            s["decision"] = cmd
            s["remember"] = bool(o.get("remember", True))
            s["ev"].set()
    elif cmd == "cancel":
        with sess_lock:
            s = sessions.get(o.get("session", ""))
        if s:
            if s["state"] == "asking":
                s["decision"] = "decline"
                s["ev"].set()
            else:
                end_session(s, "cancelled")
    elif cmd == "send":
        threading.Thread(target=send_files, args=(str(o.get("sid") or secrets.token_hex(4)), o.get("to", ""),
                                                  list(o.get("paths") or [])), daemon=True).start()
    elif cmd == "stop":
        stop_send(str(o.get("sid", "")))
    elif cmd == "visibility":
        set_visibility(str(o.get("mode", "")))
    elif cmd == "forget":
        fp = o.get("fingerprint", "")
        entry = known.pop(fp, None)
        if entry:
            known_changed()
            emit({"event": "forgot", "fingerprint": fp, "entry": entry})
    elif cmd == "restore":
        fp, entry = o.get("fingerprint", ""), o.get("entry")
        if fp and isinstance(entry, dict) and fp not in known:
            known[fp] = {"alias": str(entry.get("alias", "")), "deviceType": str(entry.get("deviceType") or "desktop"),
                         "last": int(entry.get("last") or time.time())}
            known_changed()


def handle_line(line):
    try:
        o = json.loads(line)
    except ValueError:
        return
    if isinstance(o, dict):
        try:
            handle(o)
        except Exception as e:  # one bad command must not take the worker down
            log("command failed:", o.get("cmd"), e)


def socket_server():
    path = A.socket
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(path)
    os.chmod(path, 0o600)
    srv.listen(8)

    def client(conn):
        f = conn.makefile("rwb")
        with out_lock:
            clients.add(f)
        try:
            for line in f:
                handle_line(line.decode(errors="replace"))
        except OSError:
            pass
        finally:
            with out_lock:
                clients.discard(f)
            conn.close()
    while True:
        conn, _ = srv.accept()
        threading.Thread(target=client, args=(conn,), daemon=True).start()


def main():
    global A
    ap = argparse.ArgumentParser()
    ap.add_argument("--state", required=True)
    ap.add_argument("--port", type=int, default=53317)
    ap.add_argument("--mport", type=int, default=53317)
    ap.add_argument("--dest", default=os.path.expanduser("~/Downloads"))
    ap.add_argument("--socket", default=os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "qs-localsend.sock"))
    ap.add_argument("--alias", default="")
    A = ap.parse_args()
    os.makedirs(A.dest, exist_ok=True)
    global CERT
    cert, key = load_identity()
    CERT = (cert, key)
    load_known()
    load_visibility()
    emit(dict({"event": "ready", "dest": A.dest, "listening": False, "visibility": visibility}, **me))
    threading.Thread(target=socket_server, daemon=True).start()
    threading.Thread(target=multicast_loop, daemon=True).start()
    threading.Thread(target=serve, args=(cert, key), daemon=True).start()
    for line in sys.stdin:   # the owner closing stdin ends the worker
        handle_line(line)


if __name__ == "__main__":
    main()
