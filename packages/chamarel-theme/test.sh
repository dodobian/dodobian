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
#   - every title-bar button labwc looks for is there, active and inactive, as well-formed SVG;
#   - GTK 3 header bars are 32 px (33 with the bottom border): measured in real windows under
#     Labwc (Debian's, headless): one with a button, a search entry and room for a subtitle, one
#     with a subtitle shown, and the file chooser's; the subtitle shown lies whole inside its bar,
#     and the close button is 20 px; a list row with a subtitle is as tall as under adw-gtk3;
#   - a selected row of a navigation sidebar, and of a tree view in a sidebar (Thunar's side
#     pane), starts with a 3 px bar of one colour, then the selection colour (drawn on its own
#     with cairo; GTK 3 only; their contrast is theme.py's).
apt-get install -y -qq --no-install-recommends python3-gi python3-gi-cairo gir1.2-gtk-3.0 gir1.2-gtk-4.0 libxml2-utils \
	labwc fonts-noto-core >/dev/null

themes=$(grep -v -e '^#' -e '^$' /pkg/themes.list | while read -r t _; do echo "$t"; done)
[ -n "$themes" ] || { echo "no theme in themes.list"; exit 1; }

echo "files"
for t in $themes; do
	d=/usr/share/themes/$t
	for f in index.theme gtk-3.0/gtk.css gtk-3.0/apps.css gtk-3.0/shell.css gtk-3.0/titlebars.css \
		gtk-4.0/gtk.css gtk-4.0/apps.css labwc/themerc; do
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

echo "title bars"
run=$(mktemp -d)
mkdir -p "$run/xdg"
chmod 700 "$run/xdg"
cat > "$run/bars.py" <<'EOF'
# Print the heights of three GTK 3 header bars: one with a button, a search entry and room for a
# subtitle (the default), one showing a subtitle, and the file chooser's.
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gtk

bars = []
for subtitle in (None, "~/Documents"):
    window = Gtk.Window()
    bar = Gtk.HeaderBar(title="Title", subtitle=subtitle, show_close_button=True)
    bar.pack_start(Gtk.Button(label="Open"))
    if subtitle is None:
        bar.pack_end(Gtk.SearchEntry())
    window.set_titlebar(bar)
    window.show_all()
    bars.append(bar)
chooser = Gtk.FileChooserDialog(title="Open", action=Gtk.FileChooserAction.OPEN, use_header_bar=1)
chooser.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Open", Gtk.ResponseType.ACCEPT)
chooser.show_all()
bars.append(chooser.get_header_bar())
# A list row with a title and a subtitle, as libhandy's action rows draw them: the squeezed
# subtitle of header bars must not reach it
row_window = Gtk.Window()
listbox = Gtk.ListBox()
row = Gtk.ListBoxRow()
box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
for text, style in (("Title", "title"), ("~/Documents", "subtitle")):
    label = Gtk.Label(label=text, xalign=0)
    label.get_style_context().add_class(style)
    box.add(label)
row.add(box)
listbox.add(row)
row_window.add(listbox)
row_window.show_all()
# A navigation sidebar with its first row selected: the row should start with a bar
side_window = Gtk.Window()
side = Gtk.ListBox()
side.get_style_context().add_class("navigation-sidebar")
for name in ("Home", "Desktop"):
    side_row = Gtk.ListBoxRow()
    side_row.add(Gtk.Label(label=name, xalign=0))
    side.add(side_row)
side_window.add(side)
side_window.show_all()
side.select_row(side.get_row_at_index(0))
# The same in a tree view, as file managers draw their side pane (Thunar): a selected row of it
# should start with the bar too. Shown last, this window takes the focus, so the list above is
# measured in an inactive window and the tree in an active one.
tree_window = Gtk.Window()
pane = Gtk.ScrolledWindow()
pane.get_style_context().add_class("sidebar")
places = Gtk.ListStore(str)
for name in ("Home", "Desktop"):
    places.append([name])
tree = Gtk.TreeView(model=places, headers_visible=False)
tree.append_column(Gtk.TreeViewColumn("Place", Gtk.CellRendererText(), text=0))
pane.add(tree)
tree_window.add(pane)
tree_window.set_default_size(200, 80)
tree_window.show_all()
tree.get_selection().select_path(Gtk.TreePath(0))


def selection_bar(selected):
    # "bar" when the widget, drawn on its own with its selected row on top, has 3 px of one colour
    # at the row's start, then the selection colour GTK resolves
    import cairo
    a = selected.get_allocation()
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, a.width, a.height)
    selected.draw(cairo.Context(surface))
    surface.flush()
    # Read 2 px below the row's top: above the glyphs of its label, which start at the bar's edge
    data, stride, y = surface.get_data(), surface.get_stride(), 2
    px = [tuple(data[y * stride + 4 * x + i] for i in (2, 1, 0)) for x in range(6)]
    found, sel = selected.get_style_context().lookup_color("theme_selected_bg_color")
    sel = tuple(round(c * 255) for c in (sel.red, sel.green, sel.blue)) if found else None
    hexes = "".join("%02X%02X%02X," % p for p in px)
    # How far the bar stands from the selection is theme.py's to check (pairs in brand/palette.json)
    if len(set(px[:3])) != 1 or px[3] != sel or px[3] == px[0]:
        return f"nobar({hexes}sel:{sel})"
    return "bar"


def labels(widget, found):
    if isinstance(widget, Gtk.Label):
        found.append(widget)
    if isinstance(widget, Gtk.Container):
        widget.forall(lambda child: labels(child, found))
    return found


def buttons(widget, found):
    if isinstance(widget, Gtk.Button):
        found.append(widget)
    if isinstance(widget, Gtk.Container):
        widget.forall(lambda child: buttons(child, found))
    return found


def report():
    # The subtitle shown in the second bar: "inside" when all of it lies within the bar
    subtitle = [l for l in labels(bars[1], []) if l.get_style_context().has_class("subtitle")]
    # and whole: its glyphs (the ink of its text, where the label draws it) end at least 2 px above
    # the bar's bottom border; a label's own place can fit while its text runs into the border
    where = "missing"
    if subtitle:
        _, text_y = subtitle[0].get_layout_offsets()
        ink, _ = subtitle[0].get_layout().get_pixel_extents()
        bar = bars[1].get_allocation()
        top, bottom = text_y + ink.y, text_y + ink.y + ink.height
        inside = top >= bar.y and bottom <= bar.y + bar.height - 1 - 2  # border, 2 px of air
        where = "inside" if inside else f"cut(text:{top}..{bottom},bar:{bar.y}..{bar.y + bar.height})"
    # The close button of the first bar
    close = [w for w in buttons(bars[0], []) if w.get_style_context().has_class("close")]
    close = close[0].get_allocated_height() if close else "missing"
    print(" ".join(str(b.get_allocated_height()) for b in bars), where, close,
          row.get_allocated_height(), selection_bar(side.get_row_at_index(0)), selection_bar(tree), flush=True)
    Gtk.main_quit()


GLib.timeout_add(1500, report)
Gtk.main()
EOF
measure() { # THEME: the measures, in $run/THEME
	rc=0
	XDG_RUNTIME_DIR="$run/xdg" WLR_BACKENDS=headless WLR_RENDERER=pixman GTK_THEME=$1 LANG=C.UTF-8 \
		timeout 60 labwc -s "sh -c 'python3 $run/bars.py > $run/$1 2>$run/$1.err; labwc --exit'" \
		> "$run/labwc.log" 2>&1 || rc=$?
}
# The list row under adw-gtk3 alone, which Chamarel should not change
measure adw-gtk3
read -r _ _ _ _ _ adw_row _ _ < "$run/adw-gtk3" || { echo "no measure under adw-gtk3 (labwc exit $rc)"; exit 1; }
for t in $themes; do
	measure "$t"
	read -r room shown chooser subtitle close row mark tree < "$run/$t" || {
		echo "$t: no measure of the header bars (labwc exit $rc)"; tail -n 5 "$run/$t.err"; exit 1; }
	bad=
	[ "$room" = 33 ] || bad="$bad; a header bar with room for a subtitle is $room px"
	[ "$shown" = 33 ] || bad="$bad; a header bar showing a subtitle is $shown px"
	[ "$chooser" = 33 ] || bad="$bad; the file chooser's header bar is $chooser px"
	[ "$subtitle" = inside ] || bad="$bad; the subtitle shown is not whole inside its bar: $subtitle"
	[ "$close" = 20 ] || bad="$bad; the close button is $close px, not 20"
	[ "$row" = "$adw_row" ] || bad="$bad; a list row with a subtitle is $row px, $adw_row under adw-gtk3"
	[ -z "$bad" ] || { echo "$t: GTK 3 title bars, 33 px expected (32 and the bottom border)$bad"; exit 1; }
	[ "$mark" = bar ] || { echo "$t: a selected sidebar row has no 3 px bar of its own colour at its start: $mark"; exit 1; }
	[ "$tree" = bar ] || { echo "$t: a selected row of a sidebar tree view has no 3 px bar at its start: $tree"; exit 1; }
done
echo "theme test: ok"
