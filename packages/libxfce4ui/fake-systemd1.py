# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
"""A stand-in for the systemd user manager on the session bus, for test.sh.

Owns org.freedesktop.systemd1 and answers Manager.StartTransientUnit, writing each call as one
JSON line to the record file. With mode "fail" it answers every call with a D-Bus error instead.
Usage: fake-systemd1.py RECORD MODE   (MODE: ok | fail)
"""
import json
import sys

from gi.repository import Gio, GLib

XML = """
<node>
  <interface name="org.freedesktop.systemd1.Manager">
    <method name="StartTransientUnit">
      <arg type="s" name="name" direction="in"/>
      <arg type="s" name="mode" direction="in"/>
      <arg type="a(sv)" name="properties" direction="in"/>
      <arg type="a(sa(sv))" name="aux" direction="in"/>
      <arg type="o" name="job" direction="out"/>
    </method>
  </interface>
</node>
"""

record, mode = sys.argv[1], sys.argv[2]


def call(conn, sender, path, iface, method, params, invocation):
    name, unit_mode, props, aux = params.unpack()
    with open(record, "a", encoding="utf-8") as f:
        f.write(json.dumps({"name": name, "mode": unit_mode, "props": dict(props), "aux": aux}) + "\n")
    if mode == "fail":
        invocation.return_dbus_error("org.freedesktop.systemd1.UnitExists", "refused by the test")
    else:
        invocation.return_value(GLib.Variant("(o)", ("/org/freedesktop/systemd1/job/1",)))


def acquired(conn, name):
    conn.register_object("/org/freedesktop/systemd1", Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0],
                         call, None, None)
    print("ready", flush=True)


Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.systemd1", Gio.BusNameOwnerFlags.NONE,
                 None, acquired, lambda *a: sys.exit("lost the name"))
GLib.MainLoop().run()
