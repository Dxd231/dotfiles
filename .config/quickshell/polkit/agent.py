#!/usr/bin/env python3
"""The shell's polkit authentication agent backend (replaces Quickshell's PolkitAgent, whose 0.3.2 queue drops
and hangs overlapping requests, upstream #1312 / #1016).

Registers itself with polkitd over D-Bus (org.freedesktop.PolicyKit1.Authority.RegisterAuthenticationAgent) for
this login session and serves org.freedesktop.PolicyKit1.AuthenticationAgent: BeginAuthentication requests are
queued and shown one at a time, CancelAuthentication drops one. The password step runs through polkit's own
PolkitAgent.Session (the setuid polkit-agent-helper-1 + PAM), so polkitd hears the outcome from the helper; the
D-Bus reply only says we are done. This is the route cinnamon-polkit-agent takes (no PolkitAgent.Listener
subclass: PyGObject's async vfunc wrapper is reported to crash).

Talks to polkit/shell.qml over JSON lines. Out (stdout):
  {"ev":"ready"}                                    registered
  {"ev":"fatal","text"}                             could not register (another agent?); exits 2
  {"ev":"begin","cookie","action","message","icon","details","identities":[{key,name,display,group}],"selected"}
  {"ev":"request","cookie","prompt","echo"}         the helper wants an answer
  {"ev":"info"|"error","cookie","text"}             PAM's own lines
  {"ev":"failed","cookie"}                          wrong answer; a fresh session is already starting
  {"ev":"done","cookie","ok"}                       the request is over (granted, cancelled or dropped)
In (stdin):
  {"op":"respond","cookie","text"}  {"op":"cancel","cookie"}  {"op":"identity","cookie","key"}
Ends when stdin closes (the dialog instance went away); polkitd forgets the agent with the bus connection.
"""
import grp
import json
import os
import pwd
import sys

import gi

gi.require_version("Polkit", "1.0")
gi.require_version("PolkitAgent", "1.0")
from gi.repository import Gio, GLib, Polkit, PolkitAgent  # noqa: E402

OBJECT_PATH = "/org/quickshell/PolkitAgent"
CANCELLED = "org.freedesktop.PolicyKit1.Error.Cancelled"
IFACE_XML = """
<node>
  <interface name="org.freedesktop.PolicyKit1.AuthenticationAgent">
    <method name="BeginAuthentication">
      <arg type="s" name="action_id" direction="in"/>
      <arg type="s" name="message" direction="in"/>
      <arg type="s" name="icon_name" direction="in"/>
      <arg type="a{ss}" name="details" direction="in"/>
      <arg type="s" name="cookie" direction="in"/>
      <arg type="a(sa{sv})" name="identities" direction="in"/>
    </method>
    <method name="CancelAuthentication">
      <arg type="s" name="cookie" direction="in"/>
    </method>
  </interface>
</node>
"""


def emit(**msg):
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()


def user_entry(uid):
    try:
        p = pwd.getpwuid(uid)
        gecos = (p.pw_gecos or "").split(",")[0].strip()
        return {"key": "unix-user:%d" % uid, "name": p.pw_name, "display": gecos or p.pw_name, "group": False}
    except KeyError:
        return {"key": "unix-user:%d" % uid, "name": str(uid), "display": str(uid), "group": False}


def expand_identities(raw):
    """polkitd's (kind, {uid|gid}) list -> users we can authenticate as (groups expanded to their members)."""
    out, seen = [], set()

    def add(uid):
        if uid not in seen:
            seen.add(uid)
            out.append(user_entry(uid))

    for kind, props in raw:
        try:
            if kind == "unix-user":
                add(int(props["uid"]))
            elif kind == "unix-group":
                g = grp.getgrgid(int(props["gid"]))
                for name in g.gr_mem:
                    try:
                        add(pwd.getpwnam(name).pw_uid)
                    except KeyError:
                        pass
                for p in pwd.getpwall():
                    if p.pw_gid == g.gr_gid:
                        add(p.pw_uid)
        except (KeyError, ValueError, TypeError):
            continue
    return out


class Request:
    def __init__(self, invocation, action, message, icon, details, cookie, identities):
        self.invocation = invocation
        self.action = action
        self.message = message
        self.icon = icon
        self.details = details
        self.cookie = cookie
        self.identities = identities
        me = os.getuid()
        mine = [i for i in identities if i["key"] == "unix-user:%d" % me]
        self.selected = (mine or identities)[0]["key"] if identities else ""
        self.session = None
        self.handlers = []


class Agent:
    def __init__(self):
        self.queue = []
        self.active = None
        self.bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)

    # ---- D-Bus side ----
    def register(self):
        info = Gio.DBusNodeInfo.new_for_xml(IFACE_XML).interfaces[0]
        self.bus.register_object(OBJECT_PATH, info, self.on_call, None, None)
        session = Polkit.UnixSession.new_for_process_sync(os.getpid(), None)
        sid = session.get_session_id() if session else os.environ.get("XDG_SESSION_ID", "")
        if not sid:
            raise RuntimeError("no login session for this process")
        subject = ("unix-session", {"session-id": GLib.Variant("s", sid)})
        locale = os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG") or "en_US.UTF-8"
        self.bus.call_sync(
            "org.freedesktop.PolicyKit1", "/org/freedesktop/PolicyKit1/Authority",
            "org.freedesktop.PolicyKit1.Authority", "RegisterAuthenticationAgent",
            GLib.Variant("((sa{sv})ss)", (subject, locale, OBJECT_PATH)),
            None, Gio.DBusCallFlags.NONE, -1, None)

    def on_call(self, _conn, _sender, _path, _iface, method, params, invocation):
        if method == "BeginAuthentication":
            action, message, icon, details, cookie, raw = params.unpack()
            ids = expand_identities(raw)
            if not ids:
                invocation.return_dbus_error(CANCELLED, "No identity this agent can authenticate as")
                return
            self.queue.append(Request(invocation, action, message, icon, dict(details), cookie, ids))
            self.pump()
        elif method == "CancelAuthentication":
            (cookie,) = params.unpack()
            invocation.return_value(None)
            self.cancel(cookie, "Cancelled by polkit")
        else:
            invocation.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)

    # ---- the queue: one request on screen at a time ----
    def pump(self):
        if self.active or not self.queue:
            return
        r = self.active = self.queue.pop(0)
        emit(ev="begin", cookie=r.cookie, action=r.action, message=r.message, icon=r.icon, details=r.details,
             identities=r.identities, selected=r.selected)
        self.start_session(r)

    def start_session(self, r):
        self.drop_session(r)
        uid = int(r.selected.split(":", 1)[1])
        s = PolkitAgent.Session.new(Polkit.UnixUser.new(uid), r.cookie)
        r.session = s
        r.handlers = [
            s.connect("request", lambda _s, prompt, echo: emit(ev="request", cookie=r.cookie, prompt=prompt, echo=bool(echo))),
            s.connect("show-info", lambda _s, text: emit(ev="info", cookie=r.cookie, text=text)),
            s.connect("show-error", lambda _s, text: emit(ev="error", cookie=r.cookie, text=text)),
            s.connect("completed", lambda _s, ok: GLib.idle_add(self.on_completed, r, s, bool(ok))),
        ]
        s.initiate()

    def drop_session(self, r, cancel=False):
        s = r.session
        if not s:
            return
        for h in r.handlers:
            s.disconnect(h)
        r.handlers = []
        r.session = None
        if cancel:
            s.cancel()

    def on_completed(self, r, s, ok):
        if r is not self.active or r.session is not s:
            return False
        if ok:
            self.drop_session(r)
            self.finish(r, True)
        else:
            emit(ev="failed", cookie=r.cookie)
            self.start_session(r)
        return False

    def finish(self, r, ok, why="Authentication dialog was dismissed"):
        if ok:
            r.invocation.return_value(None)
        else:
            r.invocation.return_dbus_error(CANCELLED, why)
        emit(ev="done", cookie=r.cookie, ok=ok)
        if r is self.active:
            self.active = None
            GLib.idle_add(lambda: self.pump() and False)

    def cancel(self, cookie, why):
        if self.active and self.active.cookie == cookie:
            r = self.active
            self.drop_session(r, cancel=True)
            self.finish(r, False, why)
            return
        for r in list(self.queue):
            if r.cookie == cookie:
                self.queue.remove(r)
                r.invocation.return_dbus_error(CANCELLED, why)

    # ---- the dialog's side ----
    def on_line(self, line):
        try:
            m = json.loads(line)
        except ValueError:
            return
        r = self.active
        if not r or m.get("cookie") != r.cookie:
            return
        op = m.get("op")
        if op == "respond" and r.session:
            r.session.response(m.get("text", ""))
        elif op == "cancel":
            self.cancel(r.cookie, "Authentication dialog was dismissed by the user")
        elif op == "identity" and any(i["key"] == m.get("key") for i in r.identities):
            r.selected = m["key"]
            self.start_session(r)

    def shutdown(self):
        for r in ([self.active] if self.active else []) + self.queue:
            self.drop_session(r, cancel=True)
            r.invocation.return_dbus_error(CANCELLED, "Agent is going away")
        self.queue, self.active = [], None


def main():
    agent = Agent()
    try:
        agent.register()
    except (GLib.Error, RuntimeError) as e:
        emit(ev="fatal", text=str(e))
        sys.exit(2)
    emit(ev="ready")
    loop = GLib.MainLoop()

    def on_stdin(chan, cond):
        if cond & (GLib.IOCondition.HUP | GLib.IOCondition.ERR):
            loop.quit()
            return False
        status, line, _len, _term = chan.read_line()
        if status == GLib.IOStatus.EOF:
            loop.quit()
            return False
        if line:
            agent.on_line(line.strip())
        return True

    chan = GLib.IOChannel.unix_new(sys.stdin.fileno())
    GLib.io_add_watch(chan, GLib.PRIORITY_DEFAULT, GLib.IOCondition.IN | GLib.IOCondition.HUP | GLib.IOCondition.ERR, on_stdin)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, 15, lambda: loop.quit() or False)
    loop.run()
    agent.shutdown()


if __name__ == "__main__":
    main()
