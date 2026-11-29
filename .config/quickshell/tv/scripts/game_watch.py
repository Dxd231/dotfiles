#!/usr/bin/env python3
"""Starts or follows one TV game run (tv/Services/TvGames.qml) and says when its window is up.

The game runs in a systemd user unit `tv-game-<gid>.service` (Description `tv-game:<gid>`) so it outlives this
watcher, a TV hot reload and a TV quit; the watcher can be killed and started again with `attach`.

    game_watch.py start <unit> <gid>    run tv/scripts/game_run.sh in the unit (GR_* settings from our environment)
    game_watch.py attach <unit>         follow a unit that is already running
    game_watch.py find                  print the running tv-game units, one JSON line each: {unit, gid, started}
    game_watch.py focus <unit>          give the keys to the unit's window (TV hands over to the game: see below)
    game_watch.py back <workspace>      leave the game's workspace for <workspace> (only if it is still the active one)

Events, one JSON object per line on stdout:
    {"ev": "started", "unit", "gid", "started": unix s, "gamescope": bool, "from": workspace name | ""}
    {"ev": "phase", "phase": "gamescope" | "runtime" | "download" | "prefix" | "starting"}   from the run's log
    {"ev": "window", "from": name}    a game window has been up for 0.4 s (again after a "closed": a launcher handed
                        over); the active workspace was `from` and is now the game's (below)
    {"ev": "closed"}    no game window for 1.5 s (the game's window went; Wine may still be shutting down), or the game
                        ended (its code in <GR_LOG>.exit, written inside gamescope before it closes)
    {"ev": "exit", "code": int}    the unit is gone; code -1 = stopped from outside (cancel / Quit game)

Window signals:
  - gamescope: its Xwayland root property GAMESCOPE_FOCUSED_WINDOW (empty until an app window maps, empty again when
    it goes), or any mapped top-level window of 200x150 or more (the property stayed empty for Touhou 16), watched
    with python-Xlib (PropertyNotify + a 1 s re-read); each change goes to <GR_LOG>.watch. The display comes from the log line "Starting Xwayland on :N". Verified
    with gamescope 3.17 (--backend headless + a zenity window, 2026-11-16).
  - bare runs: Hyprland's event socket (.socket2.sock: openwindow / closewindow) → `j/clients` on .socket.sock,
    windows whose pid is in the unit's cgroup.

The game's workspace: every window of the unit (gamescope's own, or a bare game's) is moved, as it opens, to the named
workspace `tvgame` (never on a key: the `tv` submap holds the keys while TV mode lasts) and made fullscreen. The
watcher switches to that workspace as the run starts, under TV's loading screen (the one left is kept in <GR_LOG>.ws
for an attach), so TV fades out onto the game; TV runs `back` once it covers the screen again. Not later: gamescope's
window parked on a workspace not shown gets no frames while Proton starts, and gamescope drops it for good (seen
with Touhou 16, 2026-11-16).
The keys: while TV's layer holds the keyboard (Exclusive) Hyprland refuses to focus any window, so the active window
stays the one on the workspace left, and TV letting go of the keyboard refocuses it, switching back there. So TV
lets go first while it still covers the screen, then `focus` gives the game the keys (which switches to `tvgame`),
then TV fades (TvState._stepAside).
GR_WS=0 (scratch tests, headless gamescope) leaves the workspaces alone.
Dispatchers: Hyprland 0.57 Lua (wiki "Dispatchers": move({ window, workspace, follow }), fullscreen({ window, action,
mode }), focus({ workspace }); window selector address:0x...).
"""
import json
import os
import re
import select
import socket
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
PASS_ENV = ("WAYLAND_DISPLAY", "DISPLAY", "XDG_RUNTIME_DIR", "HYPRLAND_INSTANCE_SIGNATURE", "PATH", "HOME",
            "XDG_STATE_HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "LANG")
GAME_WS = "tvgame"
UP_AFTER = 0.4
GONE_AFTER = 1.5

_out = threading.Lock()


def emit(**obj):
    with _out:
        sys.stdout.write(json.dumps(obj) + "\n")
        sys.stdout.flush()


def systemctl(*args):
    r = subprocess.run(["systemctl", "--user", *args], capture_output=True, text=True)
    return r.stdout.strip()


def hypr_dispatch(lua):
    subprocess.run(["hyprctl", "dispatch", lua], capture_output=True)


def hypr_json(what):
    try:
        return json.loads(subprocess.run(["hyprctl", "-j", what], capture_output=True, text=True).stdout or "null")
    except ValueError:
        return None


def active_ws():
    w = hypr_json("activeworkspace") or {}
    return w.get("name", "") if isinstance(w, dict) else ""


def back(ws):
    if ws and active_ws() == GAME_WS:
        hypr_dispatch("hl.dsp.focus({ workspace = %s })" % json.dumps(ws))


def focus(unit):
    run = Run(unit, {})
    pids = run.pids()
    wins = [c for c in (hypr_json("clients") or []) if c.get("pid") in pids]
    wins.sort(key=lambda c: (c.get("workspace") or {}).get("name", "") != GAME_WS)
    if wins:
        hypr_dispatch("hl.dsp.focus({ window = %s })" % json.dumps("address:" + wins[0]["address"]))
    else:
        hypr_dispatch("hl.dsp.focus({ workspace = %s })" % json.dumps(GAME_WS))


def unit_props(unit, *names):
    out = systemctl("show", "--timestamp=unix", *[f"-p{n}" for n in names], unit)
    props = {}
    for line in out.splitlines():
        k, _, v = line.partition("=")
        props[k] = v
    return props


def find():
    out = systemctl("list-units", "--plain", "--no-legend", "--type=service", "--state=active,activating",
                    "tv-game-*")
    for line in out.splitlines():
        unit = line.split()[0] if line.split() else ""
        if not unit.startswith("tv-game-"):
            continue
        p = unit_props(unit, "Description", "ExecMainStartTimestamp")
        gid = p.get("Description", "")
        if not gid.startswith("tv-game:"):
            continue
        ts = p.get("ExecMainStartTimestamp", "").lstrip("@")
        print(json.dumps({"unit": unit, "gid": gid[len("tv-game:"):], "started": int(ts) if ts.isdigit() else 0}))


class Run:
    def __init__(self, unit, env):
        self.unit = unit
        self.env = env                      # the run's GR_* settings (ours on start, the unit's on attach)
        self.gamescope = env.get("GR_GAMESCOPE", "1") == "1"
        self.log = env.get("GR_LOG", "")
        self.status = self.log + ".exit" if self.log else ""
        self.cgroup = ""
        self.has_window = False             # what the window source last saw
        self.display = ""
        self.wlog = self.log + ".watch" if self.log else ""
        self.ws_file = self.log + ".ws" if self.log else ""
        self.use_ws = env.get("GR_WS", "1") == "1"
        self.attached = False               # attach: the window already up is where it is; no switch for it

    # ---- the game's workspace ----
    # Checked on every window event and each second, from what each window is now, not from what was done: Hyprland
    # reuses addresses, and gamescope may make its toplevel again (a launcher handing over), which a "done" set missed
    def place(self, clients):
        if not self.use_ws:
            return
        pids = None
        for c in clients:
            addr = c.get("address", "")
            ws = (c.get("workspace") or {}).get("name", "")
            if not addr or (ws == GAME_WS and c.get("fullscreen")):
                continue
            if pids is None:
                pids = self.pids()
            if c.get("pid") not in pids:
                continue
            sel = json.dumps("address:" + addr)
            if ws != GAME_WS:
                hypr_dispatch("hl.dsp.window.move({ window = %s, workspace = %s, follow = false })"
                              % (sel, json.dumps(GAME_WS)))
            if not c.get("fullscreen"):
                hypr_dispatch('hl.dsp.window.fullscreen({ window = %s, action = "set", mode = "fullscreen" })' % sel)
            self.note("placed %s (%s) from %s, fullscreen %s" % (addr, c.get("class", ""), ws, c.get("fullscreen")))

    def note(self, what):
        # what the watcher did to the workspaces, for a run that went wrong (<GR_LOG>.watch)
        if not self.wlog:
            return
        try:
            with open(self.wlog, "a") as f:
                f.write(time.strftime("%H:%M:%S ") + what + "\n")
        except OSError:
            pass

    def go_in(self):
        if self.attached or not self.use_ws:
            self.attached = False
            return self.came_from()
        ws = active_ws()
        if ws and ws != GAME_WS and self.ws_file:
            try:
                with open(self.ws_file, "w") as f:
                    f.write(ws)
            except OSError:
                pass
        if ws != GAME_WS:
            hypr_dispatch("hl.dsp.focus({ workspace = %s })" % json.dumps(GAME_WS))
        self.note("switched in from %s" % ws)
        return self.came_from()

    def came_from(self):
        try:
            with open(self.ws_file) as f:
                return f.read().strip()
        except OSError:
            return ""

    # ---- the unit ----
    def pids(self):
        if not self.cgroup:
            cg = unit_props(self.unit, "ControlGroup").get("ControlGroup", "")
            if not cg:
                return set()
            self.cgroup = "/sys/fs/cgroup" + cg
        pids = set()
        for root, _dirs, files in os.walk(self.cgroup):
            if "cgroup.procs" in files:
                try:
                    with open(os.path.join(root, "cgroup.procs")) as f:
                        pids.update(int(x) for x in f.read().split())
                except OSError:
                    pass
        return pids

    def alive(self):
        state = unit_props(self.unit, "ActiveState").get("ActiveState", "")
        return state in ("active", "activating", "reloading")

    # ---- the log: phases + the gamescope display ----
    PHASES = [
        (re.compile(r"Downloading|download", re.I), "download"),
        (re.compile(r"Upgrading prefix|created the configuration directory|wineboot", re.I), "prefix"),
        (re.compile(r"^Proton: /|^Proton: Executable|^ntsync:|Gamescope WSI\] Executable"), "starting"),
        (re.compile(r"^INFO: umu-launcher"), "runtime"),
    ]
    ORDER = ["gamescope", "runtime", "download", "prefix", "starting"]

    def follow_log(self, stop):
        phase = "gamescope" if self.gamescope else ("runtime" if self.env.get("GR_KIND") == "wine" else "starting")
        emit(ev="phase", phase=phase)
        pos = 0
        buf = ""
        while not stop.is_set():
            try:
                with open(self.log, errors="replace") as f:
                    f.seek(pos)
                    chunk = f.read()
                    pos = f.tell()
            except OSError:
                chunk = ""
            if chunk:
                buf += chunk
                *lines, buf = buf.split("\n")
                for line in lines:
                    m = re.search(r"Starting Xwayland on (:\d+)", line)
                    if m and not self.display:
                        self.display = m.group(1)
                    for rx, ph in self.PHASES:
                        # phases only move forward, except a download (umu's runtime update) after the runtime line
                        if rx.search(line) and self.ORDER.index(ph) > self.ORDER.index(phase):
                            phase = ph
                            emit(ev="phase", phase=ph)
                            break
            stop.wait(0.25)

    # ---- window sources ----
    def watch_gamescope(self, stop):
        # python-Xlib, not `xprop -spy`: xprop looks the atom up only if it exists, so connecting before gamescope
        # created it missed every later change. Here the atom is interned (made if missing), PropertyNotify on the
        # root wakes us, and a 1 s re-read covers anything missed.
        from Xlib import X, display as xdisplay
        while not stop.is_set():
            if not self.display:
                stop.wait(0.25)
                continue
            try:
                d = xdisplay.Display(self.display)
            except Exception:
                stop.wait(0.5)      # Xwayland not up yet
                continue
            try:
                root = d.screen().root
                atom = d.intern_atom("GAMESCOPE_FOCUSED_WINDOW")
                root.change_attributes(event_mask=X.PropertyChangeMask)

                last = [None]

                def read():
                    p = root.get_full_property(atom, X.AnyPropertyType)
                    focused = bool(p and len(p.value) and p.value[0])
                    # also any mapped top-level window of a real size: gamescope left the property empty for
                    # Touhou 16 while its window was up and showing (2026-11-16)
                    shown = []
                    for c in root.query_tree().children:
                        try:
                            if c.get_attributes().map_state != X.IsViewable:
                                continue
                            g = c.get_geometry()
                            if g.width >= 200 and g.height >= 150:
                                shown.append("%s %dx%d" % (hex(c.id), g.width, g.height))
                        except Exception:
                            pass
                    self.has_window = focused or bool(shown)
                    state = (focused, tuple(shown))
                    if state != last[0]:
                        last[0] = state
                        self.note("gamescope %s: focused %s, windows %s" % (self.display, focused, shown or "none"))

                read()
                fd = d.fileno()
                while not stop.is_set():
                    select.select([fd], [], [], 1.0)
                    while d.pending_events():
                        d.next_event()
                    read()
            except Exception:
                pass                # the connection went (gamescope quit)
            finally:
                try:
                    d.close()
                except Exception:
                    pass
            self.has_window = False
            stop.wait(0.5)          # gone with gamescope

    def _hypr(self, name):
        rt = os.environ.get("XDG_RUNTIME_DIR", "")
        sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
        return os.path.join(rt, "hypr", sig, name)

    def _hypr_windows(self, track):
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.settimeout(2)
            s.connect(self._hypr(".socket.sock"))
            s.sendall(b"j/clients")
            data = b""
            while True:
                part = s.recv(65536)
                if not part:
                    break
                data += part
            s.close()
            clients = json.loads(data or b"[]")
        except (OSError, ValueError):
            return None
        self.place(clients)
        if not track:
            return None
        pids = self.pids()
        return any(c.get("pid") in pids and c.get("mapped", True) for c in clients)

    def watch_hyprland(self, stop, track):
        # places the unit's windows always; says whether one is up only for bare runs (track)
        while not stop.is_set():
            seen = self._hypr_windows(track)
            if seen is not None:
                self.has_window = seen
            try:
                s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                s.connect(self._hypr(".socket2.sock"))
                s.settimeout(1.0)
            except OSError:
                stop.wait(1.0)
                continue
            buf = b""
            while not stop.is_set():
                try:
                    part = s.recv(4096)
                except socket.timeout:
                    # a pid can join the cgroup after its window opened (wrapper scripts): look again now and then
                    seen = self._hypr_windows(track)
                    if seen is not None:
                        self.has_window = seen
                    continue
                except OSError:
                    break
                if not part:
                    break
                buf += part
                *lines, buf = buf.split(b"\n")
                if any(l.startswith((b"openwindow>>", b"closewindow>>")) for l in lines):
                    seen = self._hypr_windows(track)
                    if seen is not None:
                        self.has_window = seen
            s.close()

    # ---- the loop ----
    def watch(self):
        stop = threading.Event()
        threading.Thread(target=self.follow_log, args=(stop,), daemon=True).start()
        threading.Thread(target=self.watch_hyprland, args=(stop, not self.gamescope), daemon=True).start()
        if self.gamescope:
            threading.Thread(target=self.watch_gamescope, args=(stop,), daemon=True).start()
        up = False
        since = time.monotonic()
        last = False
        dead_checks = 0
        over = False
        while True:
            now = time.monotonic()
            # the game's own exit code is written (gamescope runs, game_run.sh): over now, whatever the windows say
            if not over and self.status and os.path.exists(self.status):
                over = True
                if up:
                    up = False
                    emit(ev="closed")
            if self.has_window != last:
                last = self.has_window
                since = now
            if over:
                pass
            elif last and not up and now - since >= UP_AFTER:
                up = True
                emit(ev="window", **{"from": self.go_in()})
            elif not last and up and now - since >= GONE_AFTER:
                up = False
                emit(ev="closed")
            if not self.alive():
                dead_checks += 1
                if dead_checks >= 2:
                    break
            else:
                dead_checks = 0
            time.sleep(0.2)
        stop.set()
        if up:
            emit(ev="closed")
        code = -1
        try:
            with open(self.status) as f:
                code = int(f.read().strip() or -1)
        except (OSError, ValueError):
            pass
        emit(ev="exit", code=code)


def start(unit, gid):
    env = {k: v for k, v in os.environ.items() if k.startswith("GR_")}
    run = Run(unit, env)
    for old in (run.status, run.ws_file, run.wlog):
        if not old:
            continue
        try:
            os.remove(old)
        except OSError:
            pass
    systemctl("reset-failed", unit)
    cmd = ["systemd-run", "--user", "--quiet", "--collect", f"--unit={unit}", f"--description=tv-game:{gid}",
           "-p", "KillMode=control-group", "-p", "TimeoutStopSec=8"]
    cmd += [f"--setenv={k}={v}" for k, v in env.items()]
    cmd += [f"--setenv={k}={os.environ[k]}" for k in PASS_ENV if k in os.environ]
    cmd += ["--", "bash", os.path.join(HERE, "game_run.sh")]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        emit(ev="error", error=(r.stderr or r.stdout).strip()[-300:] or "systemd-run failed")
        emit(ev="exit", code=-2)
        return
    emit(ev="started", unit=unit, gid=gid, started=int(time.time()), gamescope=run.gamescope, **{"from": run.go_in()})
    run.watch()


def attach(unit):
    p = unit_props(unit, "Description", "Environment", "ExecMainStartTimestamp", "ActiveState")
    if p.get("ActiveState") not in ("active", "activating"):
        emit(ev="exit", code=-1)
        return
    env = {}
    for part in re.findall(r'(?:"[^"]*"|\S)+', p.get("Environment", "")):
        part = part.strip('"')
        k, _, v = part.partition("=")
        if k.startswith("GR_"):
            env[k] = v.replace('\\x20', ' ')
    run = Run(unit, env)
    run.attached = True
    ts = p.get("ExecMainStartTimestamp", "").lstrip("@")
    gid = p.get("Description", "")[len("tv-game:"):]
    emit(ev="started", unit=unit, gid=gid, started=int(ts) if ts.isdigit() else int(time.time()),
         gamescope=run.gamescope, **{"from": run.came_from()})
    run.watch()


def main():
    args = sys.argv[1:]
    if args[:1] == ["find"]:
        find()
    elif args[:1] == ["start"] and len(args) == 3:
        start(args[1], args[2])
    elif args[:1] == ["attach"] and len(args) == 2:
        attach(args[1])
    elif args[:1] == ["focus"] and len(args) == 2:
        focus(args[1])
    elif args[:1] == ["back"] and len(args) == 2:
        back(args[1])
    else:
        print(__doc__, file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
