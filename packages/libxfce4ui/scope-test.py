# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
"""Checks of patch programs-start-in-a-scope-of-their-own, run by test.sh inside a headless labwc
session with its own session bus. A stand-in systemd (fake-systemd1.py) records every
StartTransientUnit and StopUnit call, refuses unit names systemd refuses, and answers after half a
second. The programs started are scripts that write their pid, parent, session and where fd 0, 1
and 2 point: "my-app" then lives a second, "quick-app" exits at once, and one with a 240-character
name lives a second.
  - With XFCE_SPAWN_SCOPE=1 and child_process TRUE (the panel launchers, the applications menu,
    Whisker): one StartTransientUnit call, unit app-xfce-my\\x2dapp-<pid>.scope (the systemd
    convention: "-" escaped), PIDs = the program's pid, mode "fail", CollectMode
    inactive-or-failed; the program is the launcher's child, leads a session of its own, is reaped.
  - The same with child_process FALSE (the Places menu): also stdin, stdout and stderr on
    /dev/null, as daemon() gave them; a program still running gets no StopUnit.
  - A program that exited before systemd answered: its scope is stopped (StopUnit).
  - A program with a very long name: the unit name is cut so that systemd accepts it.
  - Without the variable: no call; with TRUE the program stays the launcher's child in its
    session, with FALSE it is detached, as before.
  - With systemd refusing, or with no session bus: xfce_spawn still succeeds, the program runs,
    and a message names the failure.
Prints one "ok"/"FAIL" line per check, then DONE.
"""
import json
import os
import select
import shutil
import subprocess
import sys
import tempfile
import time

here = os.path.dirname(os.path.abspath(__file__))
tmp = tempfile.mkdtemp()
LONG = "a" * 240
REPORT = 'read -r _ _ _ ppid _ sid _ < /proc/$$/stat\n' \
         'echo "$$ $ppid $sid $(readlink /proc/$$/fd/0) $(readlink /proc/$$/fd/1) $(readlink /proc/$$/fd/2)" > "$1"\n'
for name, tail in (("my-app", "sleep 1\n"), ("quick-app", ""), (LONG, "sleep 1\n")):
    with open(os.path.join(tmp, name), "w", encoding="utf-8") as f:
        f.write("#!/bin/sh\n" + REPORT + tail)
    os.chmod(os.path.join(tmp, name), 0o755)
fakes = []


def check(what, expected, got):
    # An expected value of None means the program never reported: that is a failure, not a match.
    good = expected is not None and expected == got
    print(f"ok   {what}" if good else f"FAIL {what}: expected {expected!r}, got {got!r}", flush=True)


def fake(mode):
    record = os.path.join(tmp, f"calls-{mode}")
    open(record, "w").close()
    p = subprocess.Popen([sys.executable, "-I", os.path.join(here, "fake-systemd1.py"), record, mode, "0.5"],
                         stdout=subprocess.PIPE, text=True)
    fakes.append(p)
    ready, _, _ = select.select([p.stdout], [], [], 10)
    line = p.stdout.readline().strip() if ready else ""
    if line != "ready":
        sys.exit(f"the stand-in systemd did not start ({line!r})")
    return p, record


def entries(record):
    with open(record, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def spawn(child, program, env_extra, unset=()):
    """Start PROGRAM through xfce_spawn; returns the launcher's report, the program's report
    (pid, ppid, sid, fd0, fd1, fd2) and the launcher's stderr."""
    info = os.path.join(tmp, f"info-{time.monotonic_ns()}")
    env = {k: v for k, v in os.environ.items() if k not in unset}
    env.update(env_extra)
    with open("/etc/hostname", encoding="utf-8") as stdin:  # not /dev/null: inheriting it shows
        r = subprocess.run([sys.executable, "-I", os.path.join(here, "scope-spawn.py"),
                            "true" if child else "false", os.path.join(tmp, program), info],
                           env=env, stdin=stdin, capture_output=True, text=True, timeout=30)
    result = json.loads(r.stdout.strip().splitlines()[-1]) if r.stdout.strip() else {}
    if not result:
        print(f"     the launcher said: {r.stderr.strip()[-600:]}", flush=True)
    try:
        with open(info, encoding="utf-8") as f:
            report = dict(zip(("pid", "ppid", "sid", "fd0", "fd1", "fd2"), f.read().split()))
    except OSError:
        report = {}
    return result, report, r.stderr


def new_since(record, before):
    got = entries(record)[before:]
    return [e for e in got if "name" in e], [e for e in got if "stop" in e]


def unit(program, pid):
    return f"app-xfce-{program.replace('-', chr(92) + 'x2d')}-{pid}.scope" if pid else None


try:
    systemd, record = fake("ok")
    for child, label in ((True, "TRUE (launchers)"), (False, "FALSE (Places)")):
        before = len(entries(record))
        res, rep, _ = spawn(child, "my-app", {"XFCE_SPAWN_SCOPE": "1"})
        starts, stops = new_since(record, before)
        pid = rep.get("pid")
        c = starts[0] if starts else {}
        check(f"{label}, in a scope: one StartTransientUnit call", 1, len(starts))
        check(f"{label}, in a scope: unit app-xfce-my\\x2dapp-<pid>.scope", unit("my-app", pid), c.get("name"))
        check(f"{label}, in a scope: PIDs is the program's pid", [int(pid)] if pid else None,
              c.get("props", {}).get("PIDs"))
        check(f"{label}, in a scope: mode fail, CollectMode inactive-or-failed", ("fail", "inactive-or-failed"),
              (c.get("mode"), c.get("props", {}).get("CollectMode")))
        check(f"{label}, in a scope: the program is the launcher's child", str(res["me"]) if res else None,
              rep.get("ppid"))
        check(f"{label}, in a scope: the program leads a session of its own", pid, rep.get("sid"))
        check(f"{label}, in a scope: the program is reaped once it exits", "gone", res.get("state"))
        check(f"{label}, in a scope: a program still running gets no StopUnit", 0, len(stops))
        if not child:
            check(f"{label}, in a scope: stdin, stdout, stderr on /dev/null", ("/dev/null",) * 3,
                  (rep.get("fd0"), rep.get("fd1"), rep.get("fd2")))

    before = len(entries(record))
    res, rep, _ = spawn(True, "quick-app", {"XFCE_SPAWN_SCOPE": "1"})
    starts, stops = new_since(record, before)
    check("a program that exited before systemd answered: its scope is stopped",
          [unit("quick-app", rep.get("pid"))] if rep.get("pid") else None, [s["stop"] for s in stops])

    before = len(entries(record))
    res, rep, err = spawn(True, LONG, {"XFCE_SPAWN_SCOPE": "1"})
    starts, stops = new_since(record, before)
    name = starts[0]["name"] if starts else ""
    check("a 240-character program name: systemd accepts the unit name", (True, True, False),
          (len(name) <= 255, name.startswith("app-xfce-" + "a" * 64 + "-"), "could not move" in err))

    for child, label, detached in ((True, "TRUE", False), (False, "FALSE", True)):
        before = len(entries(record))
        res, rep, _ = spawn(child, "my-app", {}, unset=("XFCE_SPAWN_SCOPE",))
        starts, stops = new_since(record, before)
        check(f"without the variable, {label}: no StartTransientUnit call", 0, len(starts))
        me = str(res["me"]) if res else None
        if detached:
            check("without the variable, FALSE: the program is detached as before", True,
                  rep.get("ppid") is not None and me is not None and rep.get("ppid") != me)
        else:
            check("without the variable, TRUE: the program stays the launcher's child, in its session",
                  (me, False), (rep.get("ppid"), rep.get("sid") == rep.get("pid")))
    systemd.terminate()
    systemd.wait()

    systemd, record = fake("fail")
    res, rep, err = spawn(True, "my-app", {"XFCE_SPAWN_SCOPE": "1"})
    check("systemd refuses: xfce_spawn succeeds and the program runs", (True, True), (res.get("ok"), "pid" in rep))
    check("systemd refuses: a message names the unit", True,
          bool(rep) and f"could not move the program into {unit('my-app', rep['pid'])}" in err)
    systemd.terminate()
    systemd.wait()

    res, rep, err = spawn(True, "my-app", {"XFCE_SPAWN_SCOPE": "1",
                                           "DBUS_SESSION_BUS_ADDRESS": f"unix:path={tmp}/no-bus"})
    check("no session bus: xfce_spawn succeeds and the program runs", (True, True), (res.get("ok"), "pid" in rep))
    check("no session bus: a message says so", True, "no session bus to ask systemd for a scope" in err)
    print("DONE", flush=True)
finally:
    for p in fakes:
        if p.poll() is None:
            p.terminate()
    shutil.rmtree(tmp, ignore_errors=True)
