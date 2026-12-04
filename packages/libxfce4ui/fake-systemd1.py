# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
"""A stand-in for the systemd user manager on the session bus, for test.sh.

Owns org.freedesktop.systemd1 and answers Manager.StartTransientUnit and Manager.StopUnit,
writing each call as one JSON line to the record file. Unit names are refused as systemd refuses
them: longer than 255 characters, or with a character outside [A-Za-z0-9:_.\\-]. With mode "fail"
every StartTransientUnit is answered with an error; DELAY seconds pass before each answer, so a
program that exits at once has exited by then.
Usage: fake-systemd1.py RECORD MODE DELAY   (MODE: ok | fail)
"""
import json
import re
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
    <method name="StopUnit">
      <arg type="s" name="name" direction="in"/>
      <arg type="s" name="mode" direction="in"/>
      <arg type="o" name="job" direction="out"/>
    </method>
  </interface>
</node>
"""
JOB = GLib.Variant("(o)", ("/org/freedesktop/systemd1/job/1",))

record, mode, delay = sys.argv[1], sys.argv[2], float(sys.argv[3])


def write(entry):
    with open(record, "a", encoding="utf-8") as f:
        f.write(json.dumps(entry) + "\n")


def answer(invocation, name):
    if len(name) > 255 or not re.fullmatch(r"[A-Za-z0-9:_.\\-]+", name):
        invocation.return_dbus_error("org.freedesktop.DBus.Error.InvalidArgs", f"Invalid unit name {name}")
    elif mode == "fail":
        invocation.return_dbus_error("org.freedesktop.systemd1.UnitExists", "refused by the test")
    else:
        invocation.return_value(JOB)
    return GLib.SOURCE_REMOVE


def call(conn, sender, path, iface, method, params, invocation):
    if method == "StopUnit":
        name, unit_mode = params.unpack()
        write({"stop": name, "mode": unit_mode})
        invocation.return_value(JOB)
        return
    name, unit_mode, props, aux = params.unpack()
    write({"name": name, "mode": unit_mode, "props": dict(props), "aux": aux})
    GLib.timeout_add(int(delay * 1000), answer, invocation, name)


def acquired(conn, name):
    conn.register_object("/org/freedesktop/systemd1", Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0],
                         call, None, None)
    print("ready", flush=True)


Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.systemd1", Gio.BusNameOwnerFlags.NONE,
                 None, acquired, lambda *a: sys.exit("lost the name"))
GLib.MainLoop().run()
