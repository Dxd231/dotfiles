#!/usr/bin/env python3
"""org.freedesktop.FileManager1 for Material Finder: a browser's "Show in folder" lands here and opens run.sh.

D-Bus activation starts this script (files/install.sh writes the user service file). It owns the name,
hands every request to run.sh (which opens the running Files or starts one) and quits after IDLE_SEC
without a call; the next call activates it again. Only absolute file:// URIs are accepted.
"""
import os
import subprocess
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

IDLE_SEC = 600
RUN = os.environ.get("FM1_RUN") or os.path.join(os.path.dirname(os.path.realpath(__file__)), "run.sh")
XML = """
<node>
  <interface name="org.freedesktop.FileManager1">
    <method name="ShowFolders"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
    <method name="ShowItems"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
    <method name="ShowItemProperties"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
  </interface>
</node>
"""

loop = GLib.MainLoop()
idle = [0]


def arm():
    if idle[0]:
        GLib.source_remove(idle[0])
    idle[0] = GLib.timeout_add_seconds(IDLE_SEC, lambda: loop.quit() or False)


def on_call(conn, sender, path, iface, method, params, inv):
    arm()
    uris = [u for u in params.unpack()[0] if u.startswith("file:///")]
    if uris:
        # ShowFolders and ShowItems both go to run.sh: a folder opens, a file opens its folder selected
        subprocess.Popen([RUN, *uris], stdin=subprocess.DEVNULL, start_new_session=True)
    inv.return_value(None)


def on_bus(conn, name):
    node = Gio.DBusNodeInfo.new_for_xml(XML)
    conn.register_object("/org/freedesktop/FileManager1", node.interfaces[0], on_call, None, None)


Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.FileManager1", Gio.BusNameOwnerFlags.NONE,
                 on_bus, None, lambda *_: loop.quit())
arm()
loop.run()
