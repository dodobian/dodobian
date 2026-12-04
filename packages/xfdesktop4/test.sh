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
#   - off: the icons are shown on the other output, and the main output's layout is as it was (the
#     other one holds their places meanwhile);
#   - on: both layouts are as at the start (the places given meanwhile are taken back), and every
#     icon is shown on the main output again,
#     none left on the other (anything drawn over the black background of each output); and its
#     places are saved again (a smaller mode moves an icon, and the move is written);
#   - an icon moved to the other monitor once (a place in both layouts) is not held as away: a new
#     place it gets with the main monitor off is kept when the main monitor returns;
#   - an icon of the other monitor only goes home to it after that monitor is unplugged and back;
#   - xfdesktop quitting while the main monitor is away keeps none of the places given meanwhile.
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
# The saved layouts, one line each: "<output> <icon>@<row>,<col>...", icons sorted, files of the
# desktop by name and the others ("/", the home folder) by path
layouts() {
	awk '
		/^- level:/ { if (out != "") print out; out = "?" ; next }
		/display_name:/ { gsub(/.*"Headless output /, "H"); gsub(/".*/, ""); out = $0; next }
		/^    "/ { icon = $0; gsub(/^ *"|": *$/, "", icon); sub(/.*\/Desktop\//, "", icon); next }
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
check "start: file1 in the last row (the smaller mode below moves it)" yes \
	"$(echo "$start" | grep '^H2 ' | grep -q ' file1.txt@6,0 ' && echo yes || echo no)"
wlr-randr --output HEADLESS-2 --off; sleep 5
check "off: the icons shown on the other output" icons "$(left)"
check "off: the main output's layout as at the start" "$(echo "$start" | grep '^H2 ')" "$(layouts | grep '^H2 ')"
wlr-randr --output HEADLESS-2 --on --custom-mode 1920x1080 --pos 1280,0; sleep 5
check "on: the layouts as at the start" "$start" "$(layouts)"
check "on: every icon back on the main output" "none icons" "$(left) $(right)"
# Back home, places are saved again: a smaller mode leaves the icon in the last row (file1, row 6)
# outside the grid, it is placed anew, and that place is written
wlr-randr --output HEADLESS-2 --custom-mode 1280x720; sleep 5
file1=$(layouts | grep '^H2 ' | tr ' ' '\n' | grep '^file1.txt@' || echo none)
check "on: places are saved again" written \
	"$(case $file1 in none) echo "not in the layout" ;; *@6,0) echo "kept at row 6" ;; *) echo written ;; esac)"

# Icons moved to the other monitor once live there: xfdesktop leaves them a place in the main
# monitor's layout too (it removes an icon only from layouts of the same or a higher level). Here
# all five files are given places on the other monitor between two runs of xfdesktop, which packs
# them into rows 0-4 of it at start. With the main monitor away, a smaller mode of the other one
# moves the icon of row 4, and that new place is kept when the main monitor returns.
xfdesktop --quit; sleep 2
awk -v d="$HOME/Desktop" '
	/display_name:/ { h1 = ($0 ~ /"Headless output 1"/) }
	h1 && /^  icons:/ {
		print "  icons:"
		for (i = 1; i <= 5; i++) { print "    \"" d "/file" i ".txt\":"; print "      row: " i - 1; print "      col: 0" }
		h1 = 0; next
	}
	{ print }' "$y" > "$y.new" && mv "$y.new" "$y"
xfdesktop > "$RUN/xfdesktop2.log" 2>&1 & sleep 6
row4=$(layouts | grep '^H1 ' | tr ' ' '\n' | sed -n 's/@4,0$//p')
check "moved once: the files in both layouts, one in row 4 of the other monitor" "10 yes" \
	"$(layouts | grep -o ' file[1-5].txt@' | wc -l) $(case $row4 in file?.txt) echo yes ;; *) echo "no: '$row4'" ;; esac)"
wlr-randr --output HEADLESS-2 --off; sleep 5
wlr-randr --output HEADLESS-1 --custom-mode 1280x480; sleep 5
moved=$(layouts | grep '^H1 ' | tr ' ' '\n' | grep "^$row4@" || echo none)
wlr-randr --output HEADLESS-2 --on --custom-mode 1920x1080 --pos 1280,0; sleep 5
check "moved once: its new place, given while the main monitor was away, is kept" \
	"$(case $moved in none | *@4,0) echo "moved" ;; *) echo "$moved" ;; esac)" \
	"$(layouts | grep '^H1 ' | tr ' ' '\n' | grep "^$row4@" || echo none)"

# An icon that lives on the other monitor only (here: file5, taken out of the main monitor's
# layout between two runs) goes home to it when that monitor is unplugged and plugged back in:
# its place, written on the main monitor meanwhile, does not cost it its own
xfdesktop --quit; sleep 2
awk '
	/display_name:/ { h2 = ($0 ~ /"Headless output 2"/) }
	h2 && /^    ".*\/file5\.txt":$/ { skip = 3 }
	skip > 0 { skip--; next }
	{ print }' "$y" > "$y.new" && mv "$y.new" "$y"
xfdesktop > "$RUN/xfdesktop3.log" 2>&1 & sleep 6
check "the other monitor's own: file5 in its layout only" "1 0" \
	"$(layouts | grep '^H1 ' | grep -o ' file5.txt@' | wc -l) $(layouts | grep '^H2 ' | grep -o ' file5.txt@' | wc -l)"
wlr-randr --output HEADLESS-1 --off; sleep 5
wlr-randr --output HEADLESS-1 --on --custom-mode 1280x480 --pos 0,0; sleep 5
check "the other monitor's own: back home after it was unplugged" "1 0" \
	"$(layouts | grep '^H1 ' | grep -o ' file5.txt@' | wc -l) $(layouts | grep '^H2 ' | grep -o ' file5.txt@' | wc -l)"

# xfdesktop quits while the main monitor is away: the places its icons were given on the other
# monitor meanwhile are not kept
other=$(layouts | grep '^H1 ')
wlr-randr --output HEADLESS-2 --off; sleep 5
xfdesktop --quit; sleep 2
check "quit while the main monitor is away: the other layout as before" "$other" "$(layouts | grep '^H1 ')"
echo DONE
labwc --exit
EOF

export RUN="$run" XDG_RUNTIME_DIR="$run/xdg" HOME="$run/home" XFW_PRIMARY_MONITOR=HEADLESS-2 \
	WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=2 WLR_RENDERER=pixman LANG=C.UTF-8
rc=0
timeout 300 dbus-run-session -- labwc -C "$run/config" -s "sh $run/scenario.sh" > "$run/log" 2>&1 || rc=$?
[ ! -d /test-out ] || cp "$run"/xfdesktop*.log /test-out/ 2>/dev/null || true
[ "$rc" != 124 ] || { echo "desktop icons on two monitors: no end within 300 s, after: $(tail -n 1 "$run/out")"; exit 1; }
echo "--- desktop icons on two monitors"
cat "$run/out"
if [ "$rc" != 0 ] || ! grep -q '^DONE' "$run/out" || grep -q '^FAIL' "$run/out"; then
	echo "desktop icons on two monitors failed (labwc exit $rc); last lines of the xfdesktop log:"
	tail -n 20 "$run/xfdesktop.log"
	exit 1
fi
