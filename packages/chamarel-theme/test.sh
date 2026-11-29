# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
# shellcheck shell=sh
#
# Package test, run by packages/build.sh after install (as root, in a clean debian:forky container,
# with adw-gtk3 installed alongside):
#   - every theme in themes.list is installed whole: index.theme, GTK 3, GTK 4 and labwc parts;
#   - GTK 3 and GTK 4 load each theme's CSS, adw-gtk3 under it included, without a parsing error:
#     GTK skips what it cannot parse in silence, and the theme just looks wrong;
#   - the labwc themerc holds no unfilled role and no line labwc cannot read as "key: value";
#   - every title-bar button labwc looks for is there, active and inactive, as well-formed SVG.
apt-get install -y -qq --no-install-recommends python3-gi gir1.2-gtk-3.0 gir1.2-gtk-4.0 libxml2-utils >/dev/null

themes=$(grep -v -e '^#' -e '^$' /pkg/themes.list | while read -r t _; do echo "$t"; done)
[ -n "$themes" ] || { echo "no theme in themes.list"; exit 1; }

echo "files"
for t in $themes; do
	d=/usr/share/themes/$t
	for f in index.theme gtk-3.0/gtk.css gtk-3.0/apps.css gtk-3.0/shell.css gtk-4.0/gtk.css gtk-4.0/apps.css labwc/themerc; do
		[ -s "$d/$f" ] || { echo "$t: missing $f"; exit 1; }
	done
done

echo "labwc"
for t in $themes; do
	f=/usr/share/themes/$t/labwc/themerc
	! grep -n '@@' "$f" || { echo "$t: unfilled role"; exit 1; }
	rc=0; bad=$(grep -v -e '^#' -e '^$' -e '^[a-z][a-z0-9.-]*: [^ ]' "$f") || rc=$?
	[ "$rc" -le 1 ] || { echo "$t: could not read $f"; exit 2; }
	[ -z "$bad" ] || { echo "$t: lines labwc cannot read: $bad"; exit 1; }
done

echo "buttons"
for t in $themes; do
	for b in close close_hover iconify max max_toggled; do
		for s in active inactive; do
			f=/usr/share/themes/$t/labwc/$b-$s.svg
			[ -s "$f" ] || { echo "$t: missing button $b-$s.svg"; exit 1; }
			xmllint --noout "$f" || { echo "$t: $b-$s.svg is not well-formed"; exit 1; }
			! grep -q '@@' "$f" || { echo "$t: $b-$s.svg has an unfilled role"; exit 1; }
		done
	done
done

echo "gtk"
for v in 3.0 4.0; do
	for t in $themes; do
		python3 - "$v" "/usr/share/themes/$t/gtk-$v/gtk.css" <<'EOF'
import sys
import gi
gi.require_version("Gtk", sys.argv[1])
from gi.repository import Gtk
errors = []
provider = Gtk.CssProvider()
provider.connect("parsing-error", lambda p, section, error: errors.append(
    f"{section.get_file().get_path() if section.get_file() else '?'}: {error.message}"))
try:
    provider.load_from_path(sys.argv[2])
except Exception as e:  # GTK 3 raises on the first error as well as signalling it
    errors.append(str(e))
for e in errors:
    print(f"GTK {sys.argv[1]}: {sys.argv[2]}: {e}")
sys.exit(1 if errors else 0)
EOF
	done
done
echo "theme test: ok"
