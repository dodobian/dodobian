# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
"""Starts one program through xfce_spawn, as the panel does, for test.sh.

The program is started detached (child_process FALSE, as the panel launchers and the applications
menu start programs). The main loop then runs long enough for the scope request and for the program,
which exits after a second, to end; then it prints one JSON line: whether xfce_spawn succeeded,
its own pid, and the state of the program's pid, read from /proc ("gone", or the state letter:
"Z" for a zombie nobody reaped).
Usage: scope-spawn.py PROGRAM INFO
"""
import json
import os
import shlex
import sys
import time

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Libxfce4ui", "2.0")
from gi.repository import GLib, Gtk, Libxfce4ui  # noqa: E402

program, info = sys.argv[1], sys.argv[2]
Gtk.init([])
# xfce_spawn_command_line, not xfce_spawn: the introspection data gives xfce_spawn's argv as one
# string. Both go through the same xfce_spawn_process, here with child_process FALSE.
ok = Libxfce4ui.spawn_command_line(None, f"{shlex.quote(program)} {shlex.quote(info)}", False, False, False)

loop = GLib.MainLoop()
GLib.timeout_add(3000, loop.quit)
loop.run()

state = "no-info"
for _ in range(20):
    try:
        with open(info, encoding="utf-8") as f:
            pid = int(f.read().split()[0])
        break
    except (OSError, ValueError, IndexError):
        time.sleep(0.1)
else:
    pid = 0
if pid:
    try:
        with open(f"/proc/{pid}/stat", encoding="utf-8") as f:
            state = f.read().rsplit(")", 1)[1].split()[0]
    except OSError:
        state = "gone"
print(json.dumps({"ok": ok, "me": os.getpid(), "state": state}), flush=True)
