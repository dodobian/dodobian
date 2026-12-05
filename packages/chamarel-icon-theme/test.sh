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
#   - every folder of Tela's, its hard-coloured ones too, and our home and desktop draw their sheet and
#     symbol in the paper of /pkg/colours and keep no other light colour (white in any spelling);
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
# One paper everywhere, no white left: every folder of Tela's (an icon holding Tela's sheet path or the
# folder colour; Kora's folders hold neither) and our home and desktop draw their sheet and symbol in
# the paper (a symbol in currentColor takes the colour of its class) and keep no other light colour
# (every channel at least F0, in any spelling: #fff, #ffffffff, rgb(255, 255, 255), white).
folder=$(sed -n 's/^folder=//p' /pkg/colours); paper=$(sed -n 's/^paper=//p' /pkg/colours)
[ -n "$folder" ] && [ -n "$paper" ] || { echo "no folder or paper in /pkg/colours"; exit 2; }
rc=0; python3 -I - "$p" "$folder" "$paper" > /tmp/paper <<'EOF' || rc=$?
import os, re, sys
import xml.etree.ElementTree as ET
places, folder, paper = sys.argv[1], sys.argv[2].upper(), sys.argv[3].upper()
SHEET = 'd="m11.016 13.984'


def colours(text):
    for m in re.finditer(r"#([0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})(?![0-9a-fA-F])", text):
        h = m.group(1)
        h = "".join(c * 2 for c in h[:3]) if len(h) in (3, 4) else h[:6]
        yield m.group(0), h.upper()
    for m in re.finditer(r"rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)", text):
        yield m.group(0), "%02X%02X%02X" % tuple(min(int(v), 255) for v in m.groups())
    for m in re.finditer(r"\bwhite\b", text, re.I):
        yield m.group(0), "FFFFFF"


def light(h):
    return all(int(h[i:i + 2], 16) >= 0xF0 for i in (0, 2, 4))


SHAPES = {"path", "rect", "circle", "ellipse", "polygon", "polyline", "use"}


# what is defined to be drawn elsewhere, or not drawn at all: never judged where it stands
UNDRAWN = {"defs", "clipPath", "mask", "symbol", "pattern", "linearGradient", "radialGradient", "style", "title", "metadata"}
NAMED = {"white": "#FFFFFF", "black": "#000000"}


def norm(value):
    # a colour as #RRGGBB, however written (#rgb, #rgba, #rrggbbaa, rgb(), white, black); else as is
    v = value.strip()
    m = re.fullmatch(r"#([0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})", v)
    if m:
        h = m.group(1)
        return "#" + ("".join(c * 2 for c in h[:3]) if len(h) in (3, 4) else h[:6]).upper()
    m = re.fullmatch(r"rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+).*\)", v)
    if m:
        return "#%02X%02X%02X" % tuple(min(int(x), 255) for x in m.groups())
    return NAMED.get(v.lower(), v.upper())


def unread(text):
    # what of SVG this check does not read: it reads fills and colours set on shapes and groups,
    # by attribute, inline style or a style sheet rule for one class. Anything else (a shape drawn
    # through <use> or <symbol>, a rule for more than one class, !important, inherit) it refuses
    # rather than guesses: a new release of Tela, or an icon of ours, written so is to be looked at
    # by hand and the check taught.
    found = []
    for tag in ("use", "symbol"):
        if re.search(r"<%s\b" % tag, text):
            found.append(f"<{tag}>")
    for sheet in re.findall(r"<style\b[^>]*>(.*?)</style>", text, re.S):
        for selector in re.findall(r"([^{}]*)\{", sheet):
            if not re.fullmatch(r"\s*\.[A-Za-z][\w-]*\s*", selector):
                found.append(f"a style rule for '{selector.strip()}'")
    for word in ("!important", "inherit"):
        if word in text:
            found.append(word)
    return found


def drawn(text):
    # what each shape of the icon is filled with, as SVG draws it: for fill and color an inline
    # style wins over a rule of the icon's style sheet for the element's class, which wins over a
    # presentation attribute, which wins over what the parent passes down; currentColor is the color
    # there. Yields ("sheet", fill) for Tela's sheet and ("symbol", fill) for every shape in or of
    # the ColorScheme-Background class (the symbol), unless it is not filled at all.
    rules = {}
    for cls, body in re.findall(r"\.([A-Za-z][\w-]*)\s*\{([^}]*)\}", text):
        rules.setdefault(cls, {}).update(
            (k.strip(), v.strip()) for k, v in (d.split(":", 1) for d in body.split(";") if ":" in d))

    def walk(el, fill, color, symbol):
        tag = el.tag.split("}")[-1]
        if tag in UNDRAWN:
            return
        inline = dict((k.strip(), v.strip()) for k, v in (d.split(":", 1) for d in el.get("style", "").split(";") if ":" in d))
        by_class = {}
        for c in el.get("class", "").split():
            by_class.update(rules.get(c, {}))
            symbol = symbol or c == "ColorScheme-Background"

        def value(prop, inherited):
            for source in (inline, by_class, el.attrib):
                if prop in source:
                    return source[prop]
            return inherited
        color = value("color", color)
        fill = value("fill", fill)
        if tag in SHAPES and fill.lower() != "none":
            painted = norm(color if fill.lower() == "currentcolor" else fill)
            if el.get("d", "").startswith(SHEET[len('d="'):]):
                yield "sheet", painted
            elif symbol:
                yield "symbol", painted
        for child in el:
            yield from walk(child, fill, color, symbol)
    yield from walk(ET.fromstring(text), "#000000", "#000000", False)


n, bad = 0, []
for name in sorted(os.listdir(places)):
    f = os.path.join(places, name)
    if not name.endswith(".svg") or os.path.islink(f):
        continue
    text = open(f).read()
    if SHEET not in text and folder not in text.upper():
        continue
    n += 1
    for spelled, h in colours(text):
        if light(h) and "#" + h != paper:
            bad.append(f"{name}: a light colour {spelled}")
    # every shape, not paths alone: Tela draws some symbols as groups or rectangles
    refused = unread(text)
    if refused:
        bad.append(f"{name}: SVG the check does not read ({', '.join(refused)}): look at it by hand, teach the check")
        continue
    try:
        for part, painted in drawn(text):
            if not re.fullmatch(r"#[0-9A-F]{6}", painted):
                bad.append(f"{name}: the {part} is filled with '{painted}', which the check does not read: look at it by hand")
            elif painted != paper:
                bad.append(f"{name}: the {part} is {painted}")
    except ET.ParseError as e:  # an icon that is not well-formed XML is named, and the rest still checked
        bad.append(f"{name}: not readable as XML: {e}")
    except Exception as e:  # and a failure of the check itself is called that, not the icon's
        bad.append(f"{name}: the check failed on it: {type(e).__name__}: {e}")
print(n)
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
EOF
# (a failure to read the folders prints no count, which the next line refuses)
[ "$(sed -n 1p /tmp/paper)" -gt 60 ] || { echo "too few folders to check: $(sed -n 1p /tmp/paper)"; exit 2; }
[ "$rc" = 0 ] || { echo "the folders are not one paper ($paper):"; sed 1d /tmp/paper | head -n 20; exit 1; }
# The trash is ours, never Tela's (the owner turned Tela's down).
! grep -q 'ColorScheme' "$p/user-trash.svg" || { echo "the trash is Tela's"; exit 1; }
# GTK fills every shape of a symbolic icon with the text colour, so a stroked line would come out
# as a filled blob: our symbolic icons are drawn with fills only.
f=$t/actions/symbolic/go-home-symbolic.svg
! grep -q 'stroke[a-z-]*="' "$f" || { echo "$f draws with stroke: GTK would fill it"; exit 1; }
echo "icon theme test: ok"
