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
#   - on: both layouts are as at the start, and every icon is shown on the main output again,
#     none left on the other (anything drawn over the black background of each output); and its
#     places are saved again (a smaller mode moves an icon, and the move is written).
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
# "icons" if anything is drawn on the output at X,Y of W x H on the black background (the whole
# output, grabbed at a quarter of its size), else "none"
icons() {
	n=$(grim -g "$1,$2 $3x$4" -s 0.25 -t ppm - 2>/dev/null | tail -c $(($3 * $4 * 3 / 16)) |
		od -An -v -tu1 | awk '{ for (i = 1; i <= NF; i++) if ($i > 60) n++ } END { print n + 0 }')
	case $n in '' | *[!0-9]*) echo "no-shot" ;; 0) echo none ;; *) echo icons ;; esac
}
left() { icons 0 0 1280 720; }
right() { icons 1280 0 1920 1080; }
wlr-randr --output HEADLESS-1 --custom-mode 1280x720 --pos 0,0 \
	--output HEADLESS-2 --custom-mode 1920x1080 --pos 1280,0
sleep 0.5
swaybg -c 000000 >/dev/null 2>&1 & sleep 0.5
xfdesktop > "$RUN/xfdesktop.log" 2>&1 & sleep 6
start=$(layouts)
check "start: the icons on the main output only" "none icons" "$(left) $(right)"
check "start: the main output's layout holds the files" 5 "$(echo "$start" | grep '^H2 ' | grep -o 'file' | wc -l)"
wlr-randr --output HEADLESS-2 --off; sleep 5
check "off: the icons shown on the other output" icons "$(left)"
check "off: the layouts as at the start" "$start" "$(layouts)"
wlr-randr --output HEADLESS-2 --on --custom-mode 1920x1080 --pos 1280,0; sleep 5
check "on: the layouts as at the start" "$start" "$(layouts)"
check "on: every icon back on the main output" "none icons" "$(left) $(right)"
# Back home, places are saved again: a smaller mode leaves the icon in the last row (file1, row 6)
# outside the grid, it is placed anew, and that place is written
wlr-randr --output HEADLESS-2 --custom-mode 1280x720; sleep 5
file1=$(layouts | grep '^H2 ' | tr ' ' '\n' | grep '^file1.txt@' || echo none)
check "on: places are saved again" written \
	"$(case $file1 in none) echo "not in the layout" ;; *@6,0) echo "kept at row 6" ;; *) echo written ;; esac)"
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
