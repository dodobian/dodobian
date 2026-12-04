# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
"""Checks of patch programs-start-in-a-scope-of-their-own, run by test.sh inside a headless labwc
session with its own session bus. A stand-in systemd (fake-systemd1.py) records every
StartTransientUnit call; the program started is a script named "my-app" that writes its pid, its
parent, its session and where its stdin points, then exits after a second.
  - With XFCE_SPAWN_SCOPE=1: one StartTransientUnit call, unit app-xfce-my_app-<pid>.scope (the
    "-" of the name turned into "_"), PIDs = the program's pid, mode "fail", CollectMode
    inactive-or-failed; the program is the launcher's child (not daemonized), leads a session of
    its own, has stdin from /dev/null, and is reaped once it exits.
  - Without the variable: no call, and the program is detached as before (not the launcher's
    child).
  - With systemd refusing, or with no session bus: xfce_spawn still succeeds, the program runs,
    and a warning names the failure.
Prints one "ok"/"FAIL" line per check, then DONE.
"""
import json
import os
import subprocess
import sys
import tempfile
import time

here = os.path.dirname(os.path.abspath(__file__))
tmp = tempfile.mkdtemp()
program = os.path.join(tmp, "my-app")
with open(program, "w", encoding="utf-8") as f:
    f.write('#!/bin/sh\nread -r _ _ _ ppid _ sid _ < /proc/$$/stat\n'
            'echo "$$ $ppid $sid $(readlink /proc/$$/fd/0)" > "$1"\nsleep 1\n')
os.chmod(program, 0o755)


def check(what, expected, got):
    # An expected value of None means the program never reported: that is a failure, not a match.
    good = expected is not None and expected == got
    print(f"ok   {what}" if good else f"FAIL {what}: expected {expected!r}, got {got!r}", flush=True)


def fake(mode):
    record = os.path.join(tmp, f"calls-{mode}")
    open(record, "w").close()
    p = subprocess.Popen([sys.executable, "-I", os.path.join(here, "fake-systemd1.py"), record, mode],
                         stdout=subprocess.PIPE, text=True)
    p.stdout.readline()  # "ready"
    return p, record


def calls(record):
    with open(record, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def spawn(env_extra, unset=()):
    info = os.path.join(tmp, f"info-{time.monotonic_ns()}")
    env = {k: v for k, v in os.environ.items() if k not in unset}
    env.update(env_extra)
    with open("/etc/hostname", encoding="utf-8") as stdin:  # not /dev/null: inheriting it shows
        r = subprocess.run([sys.executable, "-I", os.path.join(here, "scope-spawn.py"), program, info],
                           env=env, stdin=stdin, capture_output=True, text=True, timeout=30)
    result = json.loads(r.stdout.strip().splitlines()[-1]) if r.stdout.strip() else {}
    if not result:
        print(f"     the launcher said: {r.stderr.strip()[-600:]}", flush=True)
    try:
        with open(info, encoding="utf-8") as f:
            pid, ppid, sid, stdin_target = f.read().split()
    except (OSError, ValueError):
        pid = ppid = sid = stdin_target = None
    return result, pid, ppid, sid, stdin_target, r.stderr


systemd, record = fake("ok")

res, pid, ppid, sid, stdin_target, _ = spawn({"XFCE_SPAWN_SCOPE": "1"})
got = calls(record)
check("in a scope: one StartTransientUnit call", 1, len(got))
c = got[0] if got else {}
check("in a scope: unit app-xfce-my_app-<pid>.scope", f"app-xfce-my_app-{pid}.scope" if pid else None, c.get("name"))
check("in a scope: PIDs is the program's pid", [int(pid)] if pid else None, c.get("props", {}).get("PIDs"))
check("in a scope: mode fail, CollectMode inactive-or-failed", ("fail", "inactive-or-failed"),
      (c.get("mode"), c.get("props", {}).get("CollectMode")))
check("in a scope: the program is the launcher's child", str(res["me"]) if res else None, ppid)
check("in a scope: the program leads a session of its own", pid, sid)
check("in a scope: stdin from /dev/null", "/dev/null", stdin_target)
check("in a scope: the program is reaped once it exits", "gone", res.get("state"))

before = len(calls(record))
res, pid, ppid, sid, stdin_target, _ = spawn({}, unset=("XFCE_SPAWN_SCOPE",))
check("without the variable: no StartTransientUnit call", before, len(calls(record)))
check("without the variable: the program is detached as before", True,
      ppid is not None and ppid != str(res.get("me")))
systemd.terminate()
systemd.wait()

systemd, record = fake("fail")
res, pid, ppid, sid, stdin_target, err = spawn({"XFCE_SPAWN_SCOPE": "1"})
check("systemd refuses: xfce_spawn succeeds and the program runs", (True, True), (res.get("ok"), pid is not None))
check("systemd refuses: a warning names the unit", True, f"could not move the program into app-xfce-my_app-{pid}.scope" in err)
systemd.terminate()
systemd.wait()

res, pid, ppid, sid, stdin_target, err = spawn({"XFCE_SPAWN_SCOPE": "1",
                                                "DBUS_SESSION_BUS_ADDRESS": f"unix:path={tmp}/no-bus"})
check("no session bus: xfce_spawn succeeds and the program runs", (True, True), (res.get("ok"), pid is not None))
check("no session bus: a warning says so", True, "no session bus to ask systemd for a scope" in err)
print("DONE", flush=True)
