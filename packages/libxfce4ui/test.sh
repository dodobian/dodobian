# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
# shellcheck shell=sh
#
# Package test, run by packages/build.sh after install (as root, in a clean debian:forky container).
# Patch programs-start-in-a-scope-of-their-own: xfce_spawn, called from Python through the
# package's own GObject introspection data, starts a program inside a headless labwc session (Debian's,
# software rendering) with a session bus of its own, where a stand-in for the systemd user manager
# records StartTransientUnit calls. The checks are in scope-test.py; that systemd really moves the
# program and keeps it alive when the panel restarts is checked by hand on hardware.
# Exit status 0 when every check passes.
export DEBIAN_FRONTEND=noninteractive
apt-get install -y -qq --no-install-recommends labwc dbus-daemon python3-gi gir1.2-gtk-3.0 >/dev/null

here=$(dirname "$0")
run=$(mktemp -d)
mkdir -p "$run/config" "$run/xdg" "$run/home"
chmod 700 "$run/xdg"
printf '%s\n' "python3 -I $here/scope-test.py > $run/out 2>&1" "labwc --exit" > "$run/scenario.sh"

export XDG_RUNTIME_DIR="$run/xdg" HOME="$run/home" \
	WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_RENDERER=pixman LANG=C.UTF-8
rc=0
timeout 120 dbus-run-session -- labwc -C "$run/config" -s "sh $run/scenario.sh" > "$run/log" 2>&1 || rc=$?
[ "$rc" != 124 ] || echo "programs in a scope: no end within 120 s"
echo "--- programs in a scope"
cat "$run/out"
if [ "$rc" != 0 ] || ! grep -q '^DONE' "$run/out" || grep -q '^FAIL' "$run/out"; then
	echo "programs in a scope failed (labwc exit $rc); last lines of the labwc log:"
	grep -v -e '^ ' -e '^$' "$run/log" | tail -n 20
	exit 1
fi
