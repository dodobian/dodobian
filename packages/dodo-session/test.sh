# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
# shellcheck shell=sh
#
# Package test, run by packages/build.sh after install (as root, in a clean debian:forky container).
# The whole session runs once, headless, with two outputs and a user session.conf:
#   - every script passes dash -n, and no monitor name ships in the package;
#   - dodo-session starts labwc (the archive's: pixman, no GPU) with our layers, and labwc
#     reports no error from its config, menu or actions, apart from what only our build has
#     (AddDesktop, RemoveDesktop, GoToDesktop add=: patch 0004; ToggleDesktopOverview: 0006), which
#     the archive's labwc drops;
#   - the login-time files are valid: the xfdesktop wallpaper defaults (XML, one entry per output);
#     the panel layout names every output twice (a top and a bottom panel) and is valid XML;
#   - the session log says labwc exited cleanly, warns that this labwc is not our build, and
#     ignores the old pinned= key.
#   - the Whisker menu settings are in its defaults.rc, show only the buttons we run, and none of
#     them is in the panel layout, where Whisker would read past them;
#   - the gschema override compiles, and the GTK theme, icon theme, cursor, labwc theme and menu
#     icon it names, and the icon theme labwc and fuzzel name,
#     are installed;
#   - the lock screen: gtklock locks the headless session with our config (found through
#     XDG_CONFIG_DIRS, as at login) and reports no failed module, style or layout; the files the
#     config names exist, the layout keeps every id gtklock looks up, dodo-idle.service is in the
#     session target, runs the lock script and spares a running gtklock, and Super+L and the Lock
#     button lock the session through power lock;
#   - the lock script: it leaves an existing lock alone, locks over a stale marker, waits for a
#     gtklock that has not locked yet,
#     returns only once gtklock has locked, and
#     gives the password field to the primary monitor.
apt-get install -y -qq --no-install-recommends libxml2-utils libglib2.0-bin >/dev/null

echo "scripts"
for f in /usr/bin/dodo-session /usr/libexec/dodo-session/* /usr/share/dodo-session/common.sh; do dash -n "$f"; done
names=$(dpkg -L dodo-session | while read -r f; do [ -f "$f" ] && grep -lE "Virtual-[0-9]|DP-[0-9]|HDMI-[A-Z]-[0-9]" "$f"; done || true)
[ -z "$names" ] || { echo "monitor names in: $names"; exit 1; }

run=$(mktemp -d)
mkdir -p "$run/xdg" "$run/home/.config/dodo" "$run/home/.config/labwc" "$run/snap"
chmod 700 "$run/xdg"
printf 'primary = HEADLESS-2\npinned = HEADLESS-1\n' > "$run/home/.config/dodo/session.conf"
# The user's autostart (read after ours): keep the login-time layer, leave.
# Then lock the screen as the session does (the lock script, our config through XDG_CONFIG_DIRS):
# once, which returns only when locked, and again, which must leave that lock alone. Keep a picture
# of the lock screen for a human, and leave.
cat > "$run/home/.config/labwc/autostart" <<EOF
sleep 2
cp -r "\$XDG_RUNTIME_DIR/dodo" $run/snap/
touch "\$XDG_RUNTIME_DIR/dodo-locked"
/usr/libexec/dodo-session/lock > $run/stale.log 2>&1 && [ -e "\$XDG_RUNTIME_DIR/dodo-locked" ] && pgrep -x gtklock > $run/stale-pids && touch $run/stale-ok
pkill -x gtklock; sleep 1; rm -f "\$XDG_RUNTIME_DIR/dodo-locked"
mkdir -p $run/fake && cp /usr/bin/sleep $run/fake/gtklock
$run/fake/gtklock 30 &
fake=\$!
(sleep 1; touch "\$XDG_RUNTIME_DIR/dodo-locked") &
sleep 0.3
/usr/libexec/dodo-session/lock && [ -e "\$XDG_RUNTIME_DIR/dodo-locked" ] && touch $run/slow-ok
kill \$fake; wait \$fake; rm -f "\$XDG_RUNTIME_DIR/dodo-locked"
/usr/libexec/dodo-session/lock > $run/gtklock.log 2>&1 && touch $run/lock1
[ -e "\$XDG_RUNTIME_DIR/dodo-locked" ] && touch $run/held1
pgrep -x gtklock > $run/pids1
tr '\\0' ' ' < /proc/\$(pgrep -x gtklock)/cmdline > $run/gtklock-args
/usr/libexec/dodo-session/lock >> $run/gtklock.log 2>&1 && touch $run/lock2
pgrep -x gtklock > $run/pids2
sleep 1; [ -d /test-out ] && grim /test-out/lock-screen.png
pkill -x gtklock
labwc --exit
EOF

echo "session"
rc=0
env -i HOME="$run/home" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$run/xdg" LANG=C.UTF-8 \
	WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=2 WLR_RENDERER=pixman WLR_NO_HARDWARE_CURSORS=1 \
	timeout 60 dodo-session || rc=$?
log="$run/home/.local/state/dodo-session.log"
cat "$log"
[ "$rc" = 0 ] || { echo "dodo-session exited with $rc"; exit 1; }
grep -q "labwc exited with 0" "$log"
grep -q "warning: labwc .* is not a Dodobian build" "$log"
grep -q "ignoring pinned=" "$log"
if grep -E '\[ERROR\] \[[^]]*src/(config|menu|action)' "$log" \
		| grep -vE "Invalid action: (AddDesktop|RemoveDesktop|ToggleDesktopOverview)$|Invalid argument for action GoToDesktop: 'add'$"; then
	echo "labwc found errors in the Dodo config"; exit 1
fi
[ ! -e "$run/xdg/dodo" ] || { echo "runtime layer left behind"; exit 1; }

echo "login-time files"
s="$run/snap/dodo"
[ ! -e "$s/xdg/labwc" ] || { echo "a login-time labwc layer is back"; exit 1; }
x="$s/xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-desktop.xml"
xmllint --noout "$x"
[ "$(grep -c 'name="monitorHEADLESS-[12]"' "$x")" = 2 ]
grep -q 'name="single-workspace-mode" type="bool" value="true"' "$x"  # desktops come and go
p="$s/xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml"
xmllint --noout "$p"
[ "$(grep -c 'name="output-name" type="string" value="HEADLESS-1"' "$p")" = 2 ]
[ "$(grep -c 'name="output-name" type="string" value="HEADLESS-2"' "$p")" = 2 ]
grep -q 'value="/usr/share/dodo/panel/dodo-screenshot.desktop"' "$p"
[ -r /usr/share/dodo/panel/dodo-screenshot.desktop ]

# Whisker falls back to its built-in defaults past the empty nodes the panel keeps in the user's
# channel, so its settings belong in defaults.rc, and none may come back to the xfconf layout.
echo "whisker"
! grep -q -e show-command- -e button-title "$p" || { echo "Whisker settings in the panel layout"; exit 1; }
w=/usr/share/dodo/xdg/xfce4/whiskermenu/defaults.rc
for c in logout switchuser hibernate settings menueditor profile; do
	grep -qx "show-command-$c=false" "$w" || { echo "Whisker shows $c"; exit 1; }
done
for c in lockscreen logoutuser restart shutdown suspend; do
	grep -qx "show-command-$c=true" "$w" || { echo "Whisker hides $c"; exit 1; }
	cmd=$(sed -n "s/^command-$c=//p" "$w")
	[ -x "${cmd%% *}" ] || { echo "Whisker $c runs a missing program: $cmd"; exit 1; }
done
# The look the session names must be there: an unknown key makes glib-compile-schemas drop the
# whole override with only a warning, and a missing theme falls back without a word.
echo "look"
glib-compile-schemas --strict --dry-run /usr/share/glib-2.0/schemas || { echo "the gschema override does not compile"; exit 1; }
for v in gtk-theme icon-theme cursor-theme; do
	t=$(sed -n "s/^$v='\\(.*\\)'$/\\1/p" /usr/share/glib-2.0/schemas/20_dodo-session.gschema.override)
	d=/usr/share/themes; [ "$v" = gtk-theme ] || d=/usr/share/icons
	[ -n "$t" ] && [ -d "$d/$t" ] || { echo "$v '$t' is not installed in $d"; exit 1; }
done
# The icon theme is named in three places: GTK (above), labwc's window and menu icons, fuzzel.
for t in "$(sed -n 's#.*<icon>\(.*\)</icon>.*#\1#p' /usr/share/dodo/xdg/labwc/rc.xml)" \
		"$(sed -n 's/^icon-theme=//p' /usr/share/dodo/xdg/fuzzel/fuzzel.ini)"; do
	[ -n "$t" ] && [ -s "/usr/share/icons/$t/index.theme" ] || { echo "labwc or fuzzel names icon theme '$t', not installed"; exit 1; }
done
c=$(sed -n 's/^XCURSOR_THEME=//p' /usr/share/dodo/xdg/labwc/environment)
[ -d "/usr/share/icons/$c" ] || { echo "XCURSOR_THEME '$c' is not installed"; exit 1; }
l=$(sed -n 's#.*<name>\(.*\)</name>.*#\1#p' /usr/share/dodo/xdg/labwc/rc.xml | head -n 1)
[ -s "/usr/share/themes/$l/labwc/themerc" ] || { echo "the labwc theme '$l' is not installed"; exit 1; }
i=$(sed -n 's/^button-icon=//p' "$w")
[ -s "$i" ] || { echo "the Applications button icon $i is missing"; exit 1; }
echo "lock"
cat "$run/gtklock.log"
# A marker left with no gtklock (one that died) is not a lock: the script locks.
[ -e "$run/stale-ok" ] && [ "$(wc -l < "$run/stale-pids")" = 1 ] \
	|| { echo "the lock script took a stale marker for a lock"; cat "$run/stale.log"; exit 1; }
# A gtklock that runs but has not locked yet (a fake that locks a second later) is waited for.
[ -e "$run/slow-ok" ] || { echo "the lock script returned while a running gtklock had not locked yet"; exit 1; }
[ -e "$run/lock1" ] || { echo "the lock script did not lock the session"; exit 1; }
[ -e "$run/held1" ] || { echo "the lock script returned before the screen was locked"; exit 1; }
[ "$(wc -l < "$run/pids1")" = 1 ] || { echo "the lock script left $(wc -l < "$run/pids1") gtklock running"; exit 1; }
[ -e "$run/lock2" ] || { echo "the lock script fails when the screen is already locked"; exit 1; }
cmp -s "$run/pids1" "$run/pids2" || { echo "the lock script started a second gtklock over a lock"; exit 1; }
# The password field on the primary monitor: primary = HEADLESS-2 in the session.conf above.
grep -q -- "--monitor-priority HEADLESS-2 " "$run/gtklock-args" \
	|| { echo "gtklock does not put the password field on the primary monitor: $(cat "$run/gtklock-args")"; exit 1; }
# Without AccountsService (as here) the userinfo module only warns; these are the real failures.
if grep -i -E "(module|style|config) loading failed|failed to lock|executing .* failed" "$run/gtklock.log"; then
	echo "gtklock reported a failure"; exit 1
fi
# Only our config loads the modules, so a line of the userinfo module proves gtklock read it.
grep -q "userinfo-module" "$run/gtklock.log" || { echo "gtklock did not load our config (no userinfo module)"; exit 1; }
g=/usr/share/dodo/xdg/gtklock
for k in style layout background; do
	f=$(sed -n "s/^$k=//p" "$g/config.ini")
	[ -s "$f" ] || { echo "gtklock $k '$f' is missing"; exit 1; }
done
xmllint --noout "$g/layout.ui"
for id in window-box info-box time-box clock-label date-label body-revealer body-grid input-label \
		input-field message-revealer message-scrolled-window message-box warning-label error-label \
		unlock-button; do
	grep -q "id=\"$id\"" "$g/layout.ui" || { echo "the gtklock layout lacks $id"; exit 1; }
done
grep -q "^Wants=.* dodo-idle.service" /usr/lib/systemd/user/dodo-session.target \
	|| { echo "dodo-idle.service is not in dodo-session.target"; exit 1; }
u=/usr/lib/systemd/user/dodo-idle.service
grep -qx "WorkingDirectory=/" "$u" || { echo "dodo-idle.service runs gtklock outside /"; exit 1; }
# Killed with swayidle, gtklock would leave a locked screen with no password field.
grep -qx "KillMode=process" "$u" || { echo "dodo-idle.service would kill a running gtklock"; exit 1; }
sed -n 's/^ExecStart=//p' "$u" > "$run/idle-exec"
LC_ALL=C grep -o '/usr/[a-z/-]*' "$run/idle-exec" > "$run/idle-bins" || true
[ -s "$run/idle-bins" ] || { echo "dodo-idle.service runs nothing by an absolute path"; exit 1; }
while IFS= read -r b; do
	[ -x "$b" ] || { echo "dodo-idle.service runs a missing $b"; exit 1; }
done < "$run/idle-bins"
grep -q "lock /usr/libexec/dodo-session/lock before-sleep /usr/libexec/dodo-session/lock" "$run/idle-exec" \
	|| { echo "swayidle does not run the lock script on lock and before sleep"; exit 1; }
grep -q '<keybind key="W-l"><action name="Execute" command="/usr/libexec/dodo-session/power lock"/>' \
	/usr/share/dodo/xdg/labwc/rc.xml || { echo "Super+L does not lock"; exit 1; }
grep -qx "command-lockscreen=/usr/libexec/dodo-session/power lock" "$w" \
	|| { echo "the Lock button does not run power lock"; exit 1; }
grep -q "^lock) exec loginctl lock-session ;;" /usr/libexec/dodo-session/power \
	|| { echo "power lock does not lock the session"; exit 1; }
echo "terminal"
t=$(env -i HOME="$run/home" PATH=/usr/bin:/bin XDG_CONFIG_DIRS=/usr/share/dodo/xdg:/etc/xdg xdg-terminal-exec --print-id)
[ "$t" = xfce4-terminal.desktop ] || { echo "default terminal is $t"; exit 1; }
echo "session test: ok"
