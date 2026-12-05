# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
# shellcheck shell=sh
#
# Package test, run by packages/build.sh after install (as root, in a clean debian:forky container):
#   - the theme's index.theme lists every icon directory there is, each listed one exists, and every
#     directory has a Scale=2 twin (fractional scaling clips icons without them);
#   - no link in the theme dangles, and GTK builds the theme's icon cache without a complaint;
#   - GTK finds our icons by the names applications ask for: the sage folders of Tela, our home and
#     desktop, the sage file manager under Thunar's names, the small drives from 16 to 24 pixels and
#     Kora's above, our trash, our session buttons under Whisker's names; at scale 2 from the
#     Scale=2 directories;
#   - no Tela folder is left blue, and the folders share their colour with our home;
#   - no folder keeps a white sheet or symbol, and Tela's sheet and symbol share the paper of our home;
#   - our symbolic icons have no strokes (GTK fills them).
apt-get install -y -qq --no-install-recommends python3-gi gir1.2-gtk-3.0 gtk-update-icon-cache >/dev/null

t=/usr/share/icons/Chamarel
idx=$t/index.theme
echo "directories"
sed -n 's/^Directories=//p' "$idx" | tr ',' '\n' > /tmp/listed
[ -s /tmp/listed ] || { echo "index.theme lists no directories"; exit 1; }
cp /tmp/listed /tmp/names
while IFS= read -r d; do
	[ -d "$t/$d" ] || { echo "listed but missing: $d"; exit 1; }
	grep -qx "\\[$d\\]" "$idx" || { echo "listed without a section: $d"; exit 1; }
	case $d in
	*@2) sed -n "/^\\[$(echo "$d" | sed 's/[@/]/\\&/g')\\]\$/,/^\$/p" "$idx" | grep -qx 'Scale=2' \
		|| { echo "$d has no Scale=2"; exit 1; } ;;
	*) grep -qx "$d@2" /tmp/names || { echo "$d has no Scale=2 twin"; exit 1; } ;;
	esac
done < /tmp/listed
(cd "$t" && find . -mindepth 2 -maxdepth 2 \( -type d -o -type l \) | sed 's#^\./##' | sort) > /tmp/ondisk
while IFS= read -r d; do
	grep -qx "$d" /tmp/listed || { echo "on disk but not in index.theme: $d"; exit 1; }
done < /tmp/ondisk

echo "links and cache"
find -L "$t" -type l > /tmp/dangling
[ ! -s /tmp/dangling ] || { echo "dangling links:"; head /tmp/dangling; exit 1; }
gtk-update-icon-cache --force "$t" > /tmp/cache.log 2>&1 || { cat /tmp/cache.log; echo "the icon cache does not build"; exit 1; }
[ -s "$t/icon-theme.cache" ] || { echo "no icon cache after gtk-update-icon-cache"; exit 1; }

echo "lookup"
python3 - "$t" <<'EOF'
import os, sys
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk

root = sys.argv[1]
theme = Gtk.IconTheme.new()
theme.set_custom_theme("Chamarel")
# name, size, scale, the file it must end at (after links), relative to the theme
want = [
    ("folder", 48, 1, "places/scalable/default-folder.svg"),
    ("folder-documents", 48, 1, "places/scalable/default-folder-documents.svg"),
    ("user-home", 48, 1, "places/scalable/default-user-home.svg"),
    ("folder-home", 48, 1, "places/scalable/default-user-home.svg"),
    ("user-desktop", 48, 1, "places/scalable/default-user-desktop.svg"),
    ("desktop", 48, 1, "places/scalable/default-user-desktop.svg"),
    ("org.xfce.thunar", 48, 1, "apps/scalable/file-manager-sage.svg"),
    ("system-file-manager", 48, 1, "apps/scalable/file-manager-sage.svg"),
    ("drive-harddisk", 16, 1, "devices/16/drive-harddisk.svg"),
    ("drive-harddisk", 24, 1, "devices/16/drive-harddisk.svg"),
    ("drive-harddisk", 32, 1, "devices/scalable/drive-harddisk.svg"),
    ("drive-removable-media-usb", 16, 1, "devices/16/drive-removable-media.svg"),
    ("media-optical", 16, 1, "devices/16/media-optical.svg"),
    ("user-trash", 48, 1, "places/scalable/user-trash.svg"),
    ("user-trash", 16, 1, "places/scalable/user-trash.svg"),
    ("user-trash-full", 24, 2, "places/scalable/user-trash-full.svg"),
    # The session buttons of the Applications menu: Whisker asks for xfsm-* first.
    ("xfsm-lock", 16, 1, "actions/16/system-lock-screen.svg"),
    ("xfsm-logout", 16, 1, "actions/16/system-log-out.svg"),
    ("xfsm-reboot", 16, 1, "actions/16/system-restart.svg"),
    ("xfsm-shutdown", 16, 1, "actions/16/system-shutdown.svg"),
    ("xfsm-suspend", 16, 1, "actions/16/system-suspend.svg"),
    ("system-reboot", 16, 1, "actions/16/system-restart.svg"),
    ("computer", 24, 1, "devices/scalable/computer.svg"),
    ("network-workgroup", 24, 1, "places/scalable/default-network.svg"),
    ("org.xfce.panel.showdesktop", 16, 1, "apps/scalable/org.xfce.panel.showdesktop.svg"),
    ("go-home", 16, 1, "actions/16/go-home.svg"),
    ("go-home-symbolic", 16, 2, "actions/symbolic/go-home-symbolic.svg"),
]
bad = 0
for name, size, scale, end in want:
    info = theme.lookup_icon_for_scale(name, size, scale, 0)
    got = os.path.realpath(info.get_filename()) if info else None
    if got != os.path.realpath(os.path.join(root, end)):
        print(f"{name} at {size}: {got}, not {end}"); bad = 1
# At scale 2 GTK must take a Scale=2 directory, not stretch a scale-1 one.
for name in ("folder", "user-home", "drive-harddisk"):
    info = theme.lookup_icon_for_scale(name, 16, 2, 0)
    f = info.get_filename() if info else ""
    if "@2/" not in f:
        print(f"{name} at scale 2 comes from {f}, not a Scale=2 directory"); bad = 1
# Where our icon replaces a Kora file of the same name the path alone proves nothing: our icons
# carry theme.py's stamp.
for f in ("devices/scalable/computer.svg", "actions/16/go-home.svg", "actions/symbolic/go-home-symbolic.svg",
          "actions/16/system-shutdown.svg", "places/scalable/user-trash.svg", "places/scalable/user-trash-full.svg",
          "apps/scalable/org.xfce.panel.showdesktop.svg", "places/scalable/default-user-home.svg"):
    if "Generated by brand/tools/theme.py" not in open(os.path.join(root, f)).read():
        print(f"{f} is not ours"); bad = 1
sys.exit(bad)
EOF

echo "colour"
p=$t/places/scalable
rc=0; blue=$(grep -l -i '#5294e2' "$p"/*.svg) || rc=$?
[ "$rc" -le 1 ] || { echo "could not read the folders ($rc)"; exit 2; }
[ -z "$blue" ] || { echo "Tela blue left in: $blue"; exit 1; }
c=$(grep -o 'fill="#[0-9A-Fa-f]\{6\}"' "$p/default-user-home.svg" | sed -n 1p)
if [ -z "$c" ] || ! grep -q "$c" "$p/default-folder.svg"; then
	echo "the folders are not in the colour of our home ($c)"; exit 1
fi
# The sheet and the symbol of every folder are the paper, not white: Tela's folders (the ones with
# its highlight class) and our home and desktop.
: > /tmp/folders
for f in "$p"/*.svg; do
	if [ ! -L "$f" ] && grep -q 'ColorScheme-Highlight' "$f"; then echo "$f" >> /tmp/folders; fi
done
echo "$p/default-user-home.svg" >> /tmp/folders
echo "$p/default-user-desktop.svg" >> /tmp/folders
[ "$(grep -c . /tmp/folders)" -gt 40 ] || { echo "too few folders to check: $(grep -c . /tmp/folders)"; exit 2; }
while read -r f; do
	if grep -q -i -E '#fff(fff)?([^0-9a-f]|$)|white' "$f"; then echo "white left in $f"; exit 1; fi
done < /tmp/folders
# One paper everywhere: the sheet of Tela's folder, the sheet of our home (the same path) and the
# symbol Tela draws in currentColor on its class line.
sheet() { grep 'd="m11.016 13.984' "$1" | grep -o 'fill="[^"]*"'; }
tela=$(sheet "$p/default-folder.svg") || { echo "no sheet in default-folder.svg"; exit 1; }
ours=$(sheet "$p/default-user-home.svg") || { echo "no sheet in default-user-home.svg"; exit 1; }
symbol=$(grep 'class="ColorScheme-Background"' "$p/default-folder-documents.svg" | grep -o 'fill="[^"]*"') ||
	{ echo "no symbol in default-folder-documents.svg"; exit 1; }
if [ "$tela" != "$ours" ] || [ "$symbol" != "$tela" ]; then
	echo "the paper differs: Tela sheet $tela, our sheet $ours, Tela symbol $symbol"; exit 1
fi
# The trash is ours, never Tela's (the owner turned Tela's down).
! grep -q 'ColorScheme' "$p/user-trash.svg" || { echo "the trash is Tela's"; exit 1; }
# GTK fills every shape of a symbolic icon with the text colour, so a stroked line would come out
# as a filled blob: our symbolic icons are drawn with fills only.
f=$t/actions/symbolic/go-home-symbolic.svg
! grep -q 'stroke[a-z-]*="' "$f" || { echo "$f draws with stroke: GTK would fill it"; exit 1; }
echo "icon theme test: ok"
