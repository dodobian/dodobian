# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
# shellcheck shell=sh
#
# Test of our xfdesktop4 patch icons-of-an-unplugged-monitor-go-home. Run by packages/build.sh inside
# the install-test container, after our xfdesktop4 (and our libxfce4windowing, test-with) is
# installed. Labwc (Debian's, software rendering) runs headless with two outputs, the main one
# (XFW_PRIMARY_MONITOR) on the right, and xfdesktop shows five files of ~/Desktop there. The main
# output is switched off, then on again; after each step the layouts xfdesktop saved
# (icons.screen0.yaml, one per monitor) are read:
#   - off: the icons are shown on the other output, but its layout gets none of them, and the
#     main output's layout is as it was;
#   - on: both layouts are as at the start, and the icons are shown on the main output again (one
#     pixel where the first icon of each output is drawn, on a black background).
export DEBIAN_FRONTEND=noninteractive
apt-get install -y -qq --no-install-recommends labwc dbus-daemon xfconf wlr-randr grim swaybg \
	>/dev/null

run=$(mktemp -d)
mkdir -p "$run/config" "$run/xdg" "$run/home/Desktop"
chmod 700 "$run/xdg"
for i in 1 2 3 4 5; do echo x > "$run/home/Desktop/file$i.txt"; done

cat > "$run/scenario.sh" <<'EOF'
exec > "$RUN/out" 2>&1
y=$HOME/.config/xfce4/desktop/icons.screen0.yaml
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; fi; }
# The saved layouts, one line each: "<output> <icon>@<row>,<col>...", icons sorted by name
layouts() {
	awk '
		/^- level:/ { if (out != "") print out; out = "?" ; next }
		/display_name:/ { gsub(/.*"Headless output /, "H"); gsub(/".*/, ""); out = $0; next }
		/^    "/ { icon = $0; gsub(/^ *"|": *$/, "", icon); sub(/.*\//, "", icon); next }
		/^      row:/ { row = $2; next }
		/^      col:/ { out = out " " icon "@" row "," $2; next }
		END { if (out != "") print out }' "$y" |
		while read -r name rest; do
			printf '%s %s\n' "$name" "$(echo "$rest" | tr ' ' '\n' | sort | tr '\n' ' ')"
		done | sort
}
# "icon" if an icon is drawn at the top left of the output starting at x = $1, else "none"
icon() {
	v=$(grim -g "$(($1 + 60)),40 1x1" -t ppm - 2>/dev/null | tail -c 3 | od -An -tu1 |
		awk 'NF == 3 { print int(0.299 * $1 + 0.587 * $2 + 0.114 * $3) }')
	case $v in '' | *[!0-9]*) echo "no-shot" ;; *) [ "$v" -gt 60 ] && echo icon || echo none ;; esac
}
wlr-randr --output HEADLESS-1 --custom-mode 1280x720 --pos 0,0 \
	--output HEADLESS-2 --custom-mode 1920x1080 --pos 1280,0
sleep 0.5
swaybg -c 000000 >/dev/null 2>&1 & sleep 0.5
xfdesktop > "$RUN/xfdesktop.log" 2>&1 & sleep 6
start=$(layouts)
check "start: the icons on the main output" "none icon" "$(icon 0) $(icon 1280)"
check "start: the main output's layout holds the files" 5 "$(echo "$start" | grep '^H2 ' | grep -o 'file' | wc -l)"
wlr-randr --output HEADLESS-2 --off; sleep 5
check "off: the icons shown on the other output" icon "$(icon 0)"
check "off: the layouts as at the start" "$start" "$(layouts)"
wlr-randr --output HEADLESS-2 --on --custom-mode 1920x1080 --pos 1280,0; sleep 5
check "on: the layouts as at the start" "$start" "$(layouts)"
check "on: the icons back on the main output" "none icon" "$(icon 0) $(icon 1280)"
echo DONE
xfdesktop --quit; sleep 1
labwc --exit
EOF

export RUN="$run" XDG_RUNTIME_DIR="$run/xdg" HOME="$run/home" XFW_PRIMARY_MONITOR=HEADLESS-2 \
	WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=2 WLR_RENDERER=pixman LANG=C.UTF-8
rc=0
timeout 120 dbus-run-session -- labwc -C "$run/config" -s "sh $run/scenario.sh" > "$run/log" 2>&1 || rc=$?
[ -d /test-out ] && cp "$run/xfdesktop.log" /test-out/ 2>/dev/null
echo "--- desktop icons on two monitors"
cat "$run/out"
if [ "$rc" != 0 ] || ! grep -q '^DONE' "$run/out" || grep -q '^FAIL' "$run/out"; then
	echo "desktop icons on two monitors failed (labwc exit $rc); last lines of the xfdesktop log:"
	tail -n 20 "$run/xfdesktop.log"
	exit 1
fi
