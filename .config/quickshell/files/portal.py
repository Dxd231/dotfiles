#!/usr/bin/env python3
"""org.freedesktop.impl.portal.FileChooser for Material Finder: a browser's "Save as" / "Open file" dialog.

xdg-desktop-portal activates this script (files/install.sh writes the portal and D-Bus service files) and
calls OpenFile / SaveFile / SaveFiles on it. Each call becomes a JSON request handed to the running Files
instance (`qs ipc … call files pick <request> <result>`, started picker-only when none runs), which shows the
modal card (files/Ui/PickerCard.qml) and writes the answer to <result>. That answer is turned into the portal
reply here. Request.Close (the app gave up) cancels the card. Quits after IDLE_SEC without a call.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from urllib.parse import quote

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

IDLE_SEC = 600
HERE = os.path.dirname(os.path.realpath(__file__))
CFG = os.environ.get("FILES_SHELL") or os.path.join(HERE, "shell.qml")
RUNTIME = os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir()
BUS_NAME = "org.freedesktop.impl.portal.desktop.material-finder"

XML = """
<node>
  <interface name="org.freedesktop.impl.portal.FileChooser">
    <method name="OpenFile">
      <arg type="o" name="handle" direction="in"/><arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/><arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/><arg type="a{sv}" name="results" direction="out"/>
    </method>
    <method name="SaveFile">
      <arg type="o" name="handle" direction="in"/><arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/><arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/><arg type="a{sv}" name="results" direction="out"/>
    </method>
    <method name="SaveFiles">
      <arg type="o" name="handle" direction="in"/><arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/><arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/><arg type="a{sv}" name="results" direction="out"/>
    </method>
  </interface>
</node>
"""
REQUEST_XML = """
<node>
  <interface name="org.freedesktop.impl.portal.Request">
    <method name="Close"/>
  </interface>
</node>
"""

loop = GLib.MainLoop()
idle = [0]
busy = [0]
conn_ref = [None]


def arm():
    if idle[0]:
        GLib.source_remove(idle[0])
        idle[0] = 0
    if not busy[0]:
        idle[0] = GLib.timeout_add_seconds(IDLE_SEC, lambda: loop.quit() or False)


def cstr(b):
    """A null-terminated byte array (ay) as text."""
    if isinstance(b, (list, tuple)):
        b = bytes(b)
    return bytes(b).split(b"\0", 1)[0].decode("utf-8", "replace")


# ---- mime filters become globs, so the card only has to match names (shared-mime-info's globs2)
_globs = None


def mime_globs(mime):
    global _globs
    if _globs is None:
        _globs = {}
        for base in ("/usr/share/mime/globs2", "/usr/local/share/mime/globs2"):
            try:
                with open(base, encoding="utf-8") as f:
                    for line in f:
                        if line.startswith("#"):
                            continue
                        parts = line.rstrip("\n").split(":")
                        if len(parts) >= 3:
                            _globs.setdefault(parts[1], []).append(parts[2])
            except OSError:
                pass
    if mime.endswith("/*"):
        pre = mime[:-1]
        return [g for m, gs in _globs.items() if m.startswith(pre) for g in gs]
    return list(_globs.get(mime, []))


def encode_filters(raw):
    out = []
    for name, rules in raw:
        pats = []
        for kind, val in rules:
            pats.extend([val] if kind == 0 else mime_globs(val))
        out.append({"name": name, "patterns": pats})
    return out


def encode_choices(raw):
    return [{"id": cid, "label": label, "options": [{"id": i, "label": l} for i, l in opts], "initial": init}
            for cid, label, opts, init in raw]


def unique_name(folder, name):
    if not os.path.lexists(os.path.join(folder, name)):
        return name
    stem, ext = os.path.splitext(name)
    n = 1
    while os.path.lexists(os.path.join(folder, "%s (%d)%s" % (stem, n, ext))):
        n += 1
    return "%s (%d)%s" % (stem, n, ext)


def build_request(method, app_id, title, o, filters, current):
    return {"mode": {"OpenFile": "open", "SaveFile": "save", "SaveFiles": "saveFiles"}[method], "app": app_id,
            "title": title, "accept": o.get("accept_label", ""), "multiple": bool(o.get("multiple", False)),
            "directory": bool(o.get("directory", False)), "filters": encode_filters(filters),
            "choices": encode_choices(o.get("choices", [])), "name": o.get("current_name", ""),
            "folder": cstr(o["current_folder"]) if "current_folder" in o else "",
            "file": cstr(o["current_file"]) if "current_file" in o else "",
            "files": [cstr(f) for f in o.get("files", [])], "currentFilter": current}


class Pending:
    def __init__(self, handle, method, opts, filters):
        self.handle, self.method, self.opts, self.filters = handle, method, opts, filters
        self.cancelled = False
        self.dir = None
        self.reg = 0

    def ipc(self, *args):
        return subprocess.run(["qs", "ipc", "-p", CFG, "call", "files", *args], stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL, timeout=10).returncode == 0

    def ensure_running(self):
        if self.ipc("state"):
            return True
        env = dict(os.environ, QS_FILES_PICKER="1")
        subprocess.Popen(["qs", "-n", "-p", CFG], env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
        for _ in range(100):
            time.sleep(0.15)
            if self.ipc("state"):
                return True
        return False

    def run(self, req):
        """Worker thread: hand the request over and wait for the answer. Returns (response, results dict)."""
        self.dir = tempfile.mkdtemp(prefix="qs-pick.", dir=RUNTIME)
        try:
            rf, of = os.path.join(self.dir, "request.json"), os.path.join(self.dir, "result.json")
            with open(rf, "w", encoding="utf-8") as f:
                json.dump(req, f)
            if not self.ensure_running():
                return 2, {}
            # another instance might have been mid-start: a failed hand-over is tried once more
            if not self.ipc("pick", rf, of):
                time.sleep(0.5)
                if not self.ipc("pick", rf, of):
                    return 2, {}
            while not self.cancelled:
                if os.path.exists(of) and os.path.getsize(of) > 0:
                    break
                time.sleep(0.1)
            if self.cancelled:
                self.ipc("pickCancel", of)
                return 1, {}
            with open(of, encoding="utf-8") as f:
                ans = json.load(f)
            return self.convert(req, ans)
        except Exception as e:  # never leave the portal call hanging
            print("portal: %s" % e, file=sys.stderr)
            return 2, {}
        finally:
            shutil.rmtree(self.dir, ignore_errors=True)

    def convert(self, req, ans):
        if ans.get("response", 1) != 0:
            return int(ans.get("response", 1)), {}
        paths = ans.get("paths", [])
        if req["mode"] == "saveFiles":
            folder = paths[0] if paths else ""
            names = req["files"]
            paths = [os.path.join(folder, unique_name(folder, n)) for n in names]
        uris = ["file://" + quote(p, safe="/") for p in paths if p.startswith("/")]
        if not uris:
            return 1, {}
        res = {"uris": GLib.Variant("as", uris)}
        ch = ans.get("choices") or {}
        if req["choices"]:
            res["choices"] = GLib.Variant("a(ss)", [(c["id"], str(ch.get(c["id"], c["initial"]))) for c in req["choices"]])
        fi = ans.get("filter", -1)
        flt = self.filters
        if self.method != "SaveFiles" and isinstance(fi, int) and 0 <= fi < len(flt):
            res["current_filter"] = GLib.Variant("(sa(us))", (flt[fi][0], [tuple(r) for r in flt[fi][1]]))
        return 0, res


def on_call(conn, sender, path, iface, method, params, inv):
    arm()
    handle, app_id, _parent, title, opts = params.unpack()
    filters = list(opts.get("filters", []))
    cur = opts.get("current_filter")
    same = lambda f: f[0] == cur[0] and [list(r) for r in f[1]] == [list(r) for r in cur[1]]
    at = 0 if filters else -1
    if cur:
        hit = [i for i, f in enumerate(filters) if same(f)]
        if hit:
            at = hit[0]
        else:
            # a current filter the app did not list is offered as the first one
            filters.insert(0, cur)
            at = 0
    req = build_request(method, app_id, title, opts, filters, at)
    p = Pending(handle, method, opts, filters)
    node = Gio.DBusNodeInfo.new_for_xml(REQUEST_XML)

    def on_request(c, s, pth, ifc, mth, prm, i):
        p.cancelled = True
        i.return_value(None)

    try:
        p.reg = conn.register_object(handle, node.interfaces[0], on_request, None, None)
    except GLib.Error:
        p.reg = 0
    busy[0] += 1
    arm()

    def work():
        response, results = p.run(req)

        def reply():
            if p.reg:
                conn.unregister_object(p.reg)
            inv.return_value(GLib.Variant("(ua{sv})", (response, results)))
            busy[0] -= 1
            arm()
            return False

        GLib.idle_add(reply)

    threading.Thread(target=work, daemon=True).start()


def on_bus(conn, name):
    conn_ref[0] = conn
    node = Gio.DBusNodeInfo.new_for_xml(XML)
    conn.register_object("/org/freedesktop/portal/desktop", node.interfaces[0], on_call, None, None)


def lost(*_a):
    loop.quit()


# a request Close from the portal cancels the card; the registered Request object does that per call
Gio.bus_own_name(Gio.BusType.SESSION, BUS_NAME, Gio.BusNameOwnerFlags.NONE, on_bus, None, lost)
arm()
loop.run()
