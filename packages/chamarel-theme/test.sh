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
#   - a selected row of a navigation sidebar, of a tree view in a sidebar (Thunar's side pane) and
#     of the places sidebar (file dialogs) starts with a 3 px bar of the theme's sel-mark, straight
#     from the row's top, then the selection colour (drawn on its own with cairo; GTK 3; their
#     contrast is theme.py's); the places row keeps both while pressed (state flag set by hand).
#     Which of the test's windows labwc treats as focused is not up to the test (present() and the
#     order of showing did not make the places window active), so a selected row under the pointer
#     in a focused GTK 3 window is read, not measured; checks whose rules differ by focus expect the
#     colour of the state the widget is in;
#   - the close button of a GTK 3 title bar is the theme's close colour, faint when its window is
#     not focused;
#   - a button in a GTK 4 title bar stands in its middle, as far from the top as from the bottom (GTK 3's
#     4 px above and below is read, not measured: the test's header bars place a button in the middle
#     with or without them);
#   - the default button of a title bar (the file chooser's Open) is drawn in the theme's title-btn
#     with its label in title-btn-fg, a step darker under the pointer and two pressed, not in the
#     accent, which is the bar's own colour by day (GTK 3; measured in an unfocused window);
#   - GTK 4: a header bar is 33 px (32 and the bottom line, as GTK 3's), its close button the theme's close (faint unfocused); it draws a
#     suggested button in the theme's accent, not in libadwaita's blue, accent text
#     (an .accent label) in the theme's accent, not darkened, and a selected navigation-sidebar row
#     in the selection colour under the pointer and while pressed. Accent text in a title bar is
#     the accent, the bar's own sea by day: rare, and left so (an override reached the bar's menus).
apt-get install -y -qq --no-install-recommends python3-gi python3-gi-cairo gir1.2-gtk-3.0 gir1.2-gtk-4.0 libxml2-utils \
	labwc fonts-noto-core >/dev/null

themes=$(grep -v -e '^#' -e '^$' /pkg/themes.list | while read -r t _; do echo "$t"; done)
[ -n "$themes" ] || { echo "no theme in themes.list"; exit 1; }

echo "files"
for t in $themes; do
	d=/usr/share/themes/$t
	for f in index.theme gtk-3.0/gtk.css gtk-3.0/apps.css gtk-3.0/shell.css gtk-3.0/titlebars.css \
		gtk-4.0/gtk.css gtk-4.0/apps.css gtk-4.0/gtk4.css labwc/themerc; do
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
from gi.repository import Gio, GLib, Gtk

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
chooser.set_default_response(Gtk.ResponseType.ACCEPT)
chooser.show_all()
chooser.set_response_sensitive(Gtk.ResponseType.ACCEPT, True)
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
# should start with the bar too.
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
# The places sidebar of GTK's file dialogs, its home selected: a rounded row in adw-gtk3
places_window = Gtk.Window()
# its own title bar with the window's buttons: the window shown last is drawn on every frame, so its
# close button is restyled when its state changes (a covered window's is not)
places_bar = Gtk.HeaderBar(title="Places", show_close_button=True)
places_window.set_titlebar(places_bar)
places_side = Gtk.PlacesSidebar()
places_side.set_location(Gio.File.new_for_path(GLib.get_home_dir()))
places_window.add(places_side)
places_window.set_default_size(220, 300)
places_window.show_all()


def selected_row(sidebar):
    rows = []

    def walk(w):
        if isinstance(w, Gtk.ListBoxRow) and w.is_selected():
            rows.append(w)
        if isinstance(w, Gtk.Container):
            w.forall(walk)
    walk(sidebar)
    return rows[0] if rows else None


def selection_bar(selected):
    # "bar" when the widget, drawn on its own with its selected row on top, has 3 px of the theme's
    # sel-mark at the row's start, then the selection colour GTK resolves
    import cairo
    if selected is None:
        return "norow"
    a = selected.get_allocation()
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, a.width, a.height)
    cr = cairo.Context(surface)
    cr.set_source_rgb(1, 0, 1)  # magenta where GTK draws nothing: the row's margin
    cr.paint()
    selected.draw(cr)
    surface.flush()
    # Read 2 px below the row's top, from where the row is drawn (adw-gtk3 gives sidebar rows a
    # margin): above the glyphs of its label, which start at the bar's edge
    data, stride, y = surface.get_data(), surface.get_stride(), 2
    line = [tuple(data[y * stride + 4 * x + i] for i in (2, 1, 0)) for x in range(min(a.width, 16))]
    start = next((x for x, p in enumerate(line) if p != (255, 0, 255)), 0)
    px = line[start:start + 4]
    def named(name):
        found, c = selected.get_style_context().lookup_color(name)
        return tuple(round(v * 255) for v in (c.red, c.green, c.blue)) if found else None
    sel, mark = named("theme_selected_bg_color"), named("chamarel_sel_mark")
    hexes = "".join("%02X%02X%02X," % p for p in px)
    # How far the bar stands from the selection is theme.py's to check (pairs in brand/palette.json)
    if len(px) < 4 or set(px[:3]) != {mark} or px[3] != sel:
        return f"nobar({hexes}sel:{hx(sel)},mark:{hx(mark)})"
    return "bar"


def hx(c):
    return "%02X%02X%02X" % c if c else "none"


def window_close(bar):
    # "wclose" when the bar's close button is a circle of the theme's close colour, or of faint in an
    # unfocused window (the colour expected follows the button's own backdrop state): read 4 px in
    # from its start at half its height, inside the circle and away from the cross
    import cairo
    found = [w for w in buttons(bar, []) if w.get_style_context().has_class("close")]
    if not found:
        return "noclosebutton"
    b = found[0]
    a = b.get_allocation()
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, a.width, a.height)
    b.draw(cairo.Context(surface))
    surface.flush()
    data, stride = surface.get_data(), surface.get_stride()
    at = (a.height // 2) * stride + 4 * 4
    px = tuple(data[at + i] for i in (2, 1, 0))
    backdrop = bool(b.get_state_flags() & Gtk.StateFlags.BACKDROP)
    ok, c = b.get_style_context().lookup_color("chamarel_faint" if backdrop else "chamarel_close")
    want = tuple(round(v * 255) for v in (c.red, c.green, c.blue)) if ok else None
    return "wclose" if px == want else f"nowclose({hx(px)},want:{hx(want)},backdrop:{backdrop})"


def default_button(bar):
    found = [w for w in buttons(bar, []) if w.get_style_context().has_class("suggested-action")]
    return found[0] if found else None


def title_button(b, name, word, label=False):
    # word when the bar's default (suggested) button is drawn in the named colour: read 6 px in from
    # its start, at half its height, away from its label; with label, its label's colour too
    import cairo
    if b is None:
        return "nobutton"
    a = b.get_allocation()
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, a.width, a.height)
    b.draw(cairo.Context(surface))
    surface.flush()
    data, stride = surface.get_data(), surface.get_stride()
    at = (a.height // 2) * stride + 4 * 6
    px = tuple(data[at + i] for i in (2, 1, 0))
    ok, c = b.get_style_context().lookup_color(name)
    want = tuple(round(v * 255) for v in (c.red, c.green, c.blue)) if ok else None
    if px != want:
        return f"no{word}({hx(px)},want:{hx(want)},on:{b.get_sensitive()})"
    if label:
        lab = b.get_child()
        sc = lab.get_style_context()
        c = sc.get_property("color", sc.get_state())
        got = tuple(round(v * 255) for v in (c.red, c.green, c.blue))
        ok, c = b.get_style_context().lookup_color("chamarel_title_btn_fg")
        want = tuple(round(v * 255) for v in (c.red, c.green, c.blue)) if ok else None
        if got != want:
            return f"no{word}label({hx(got)},want:{hx(want)})"
    return word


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
    out = [" ".join(str(b.get_allocated_height()) for b in bars), where, close,
           row.get_allocated_height(), selection_bar(side.get_row_at_index(0)), selection_bar(tree),
           selection_bar(selected_row(places_side))]
    # Measures a frame after their state is set (GTK restyles a widget whose state changed on its
    # next frame): the chooser's Open (it turns Open off again until a file is chosen, so it is
    # switched on first), with its label, then under the pointer and pressed; the places row pressed.
    chooser.set_response_sensitive(Gtk.ResponseType.ACCEPT, True)
    open_button = default_button(bars[2])
    places_row = selected_row(places_side)
    places_close = [w for w in buttons(places_bar, []) if w.get_style_context().has_class("close")]
    places_close = places_close[0] if places_close else None
    steps = [
        (None, None, lambda: window_close(places_bar)),
        (places_close, Gtk.StateFlags.BACKDROP, lambda: window_close(places_bar)),
        (None, None, lambda: title_button(open_button, "chamarel_title_btn", "titlebtn", label=True)),
        (open_button, Gtk.StateFlags.PRELIGHT, lambda: title_button(open_button, "chamarel_title_btn_hover", "titlehover", label=True)),
        (open_button, Gtk.StateFlags.ACTIVE, lambda: title_button(open_button, "chamarel_title_btn_active", "titleactive", label=True)),
        (places_row, Gtk.StateFlags.ACTIVE, lambda: selection_bar(places_row) if places_row is not None else "norow"),
    ]

    def in_state():
        widget, flag, read = steps.pop(0)
        out.append(read())
        if widget is not None:
            widget.unset_state_flags(flag)
        if not steps:
            print(*out, flush=True)
            Gtk.main_quit()
            return False
        if steps[0][0] is not None:
            # the chooser may have turned Open off again since: on before each state
            chooser.set_response_sensitive(Gtk.ResponseType.ACCEPT, True)
            steps[0][0].set_state_flags(steps[0][1], False)
        return True
    GLib.timeout_add(500, in_state)


GLib.timeout_add(1500, report)
Gtk.main()
EOF
cat > "$run/accent4.py" <<'EOF'
# Print eight words: "accent" when GTK 4 draws a suggested button in the theme's accent colour
# (the middle of a button without a label is its background), "hb33" when the window's header bar is
# 33 px, "centred" when a button in it stands in its middle, "wclose" when its close button's circle is the theme's close (or faint, unfocused), "text"
# when an .accent label is in
# the accent colour (the middle of a large "I", inside its stem), then "sel" for a selected row of a
# navigation sidebar under the pointer and while pressed when it keeps the selection colour (read
# at its end, away from the label), and "wclose" for the close button as in an unfocused window
# (faint); else what was drawn.
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("Graphene", "1.0")
from gi.repository import Gdk, GLib, Graphene, Gtk

# the interface font the Dodo session sets (dodo-session's gschema override): heights and the place of
# a button in a title bar follow the font's metrics
Gtk.Settings.get_default().set_property("gtk-font-name", "Noto Sans 10")
window = Gtk.Window()
box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
button = Gtk.Button()
button.add_css_class("suggested-action")
button.set_size_request(60, 30)
side = Gtk.ListBox()
side.add_css_class("navigation-sidebar")
side.append(Gtk.Label(label="Home", xalign=0))
side.set_size_request(160, -1)
label = Gtk.Label(label="I")
label.add_css_class("accent")
label.add_css_class("probe")
big = Gtk.CssProvider()
big.load_from_string("label.probe { font-size: 96px; font-weight: bold; }")
Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), big, Gtk.STYLE_PROVIDER_PRIORITY_USER)
box.append(label)
box.append(button)
box.append(side)
bar = Gtk.HeaderBar()
bar_open = Gtk.Button(label="Open")
bar_open.add_css_class("suggested-action")
bar.pack_end(bar_open)
window.set_titlebar(bar)
window.set_child(box)
window.present()
side.select_row(side.get_row_at_index(0))
loop = GLib.MainLoop()


def centred4(bar, b):
    # "centred" when the button stands as far below the bar's top as above its bottom: the window's
    # 1 px edge lies over the bar's first row, so the space above starts under it; the bar's bottom
    # shade is a faint 7 % and reads as part of the space below (GTK 3's bottom line is a real one)
    ok, r = b.compute_bounds(bar)
    if not ok:
        return "nobounds"
    above, below = round(r.get_y()) - 1, bar.get_height() - round(r.get_y() + r.get_height())
    return "centred" if above == below else f"nocentred(above:{above},below:{below})"


def find_close(widget):
    # the close button of the bar's window controls
    if isinstance(widget, Gtk.Button) and widget.has_css_class("close"):
        return widget
    child = widget.get_first_child()
    while child is not None:
        found = find_close(child)
        if found is not None:
            return found
        child = child.get_next_sibling()
    return None


def drawn(widget, x, name, word):
    w, h = widget.get_width(), widget.get_height()
    snapshot = Gtk.Snapshot()
    Gtk.WidgetPaintable.new(widget).snapshot(snapshot, w, h)
    rect = Graphene.Rect().init(0, 0, w, h)
    texture = widget.get_native().get_renderer().render_texture(snapshot.to_node(), rect)
    down = Gdk.TextureDownloader.new(texture)
    down.set_format(Gdk.MemoryFormat.R8G8B8A8)
    data, stride = down.download_bytes()
    data = data.get_data()
    at = (h // 2) * stride + 4 * x(w)
    px = tuple(data[at:at + 3])
    found, c = widget.get_style_context().lookup_color(name)
    want = tuple(round(v * 255) for v in (c.red, c.green, c.blue)) if found else None
    return word if px == want else "no%s(%02X%02X%02X,want:%s)" % ((word,) + px + ("%02X%02X%02X" % want if want else "none",))


def report():
    close = find_close(bar)
    backdrop = close is not None and bool(close.get_state_flags() & Gtk.StateFlags.BACKDROP)
    image = close.get_first_child() if close is not None else None
    out = [drawn(button, lambda w: w // 2, "accent_bg_color", "accent"),
           "hb33" if bar.get_height() == 33 else f"nohb33({bar.get_height()})",
           centred4(bar, bar_open),
           drawn(image, lambda w: 3, "chamarel_faint" if backdrop else "chamarel_close", "wclose") if image else "noclosebutton",
           drawn(label, lambda w: w // 2, "accent_color", "text")]
    # The row under the pointer, then pressed: each state is set, then drawn on a later frame,
    # when GTK has restyled the row.
    # then the close button as in an unfocused window
    row = side.get_row_at_index(0)
    steps = [
        (row, Gtk.StateFlags.PRELIGHT, lambda: drawn(row, lambda w: w - 8, "theme_selected_bg_color", "sel")),
        (row, Gtk.StateFlags.ACTIVE, lambda: drawn(row, lambda w: w - 8, "theme_selected_bg_color", "sel")),
        (close, Gtk.StateFlags.BACKDROP, lambda: drawn(image, lambda w: 3, "chamarel_faint", "wclose") if image else "noclosebutton"),
    ]

    def in_state():
        widget, flag, read = steps.pop(0)
        out.append(read())
        if widget is not None:
            widget.unset_state_flags(flag)
        if not steps:
            print(*out, flush=True)
            loop.quit()
            return False
        if steps[0][0] is not None:
            steps[0][0].set_state_flags(steps[0][1], False)
        return True
    row.set_state_flags(steps[0][1], False)
    GLib.timeout_add(300, in_state)
    return False


GLib.timeout_add(1500, report)
loop.run()
EOF
measure() { # THEME: the measures, in $run/THEME
	rc=0
	XDG_RUNTIME_DIR="$run/xdg" WLR_BACKENDS=headless WLR_RENDERER=pixman GTK_THEME=$1 LANG=C.UTF-8 \
		GSK_RENDERER=cairo timeout 60 labwc -s "sh -c 'python3 $run/bars.py > $run/$1 2>$run/$1.err;
			python3 $run/accent4.py > $run/$1.4 2>$run/$1.4.err; labwc --exit'" \
		> "$run/labwc.log" 2>&1 || rc=$?
}
# The list row under adw-gtk3 alone, which Chamarel should not change
measure adw-gtk3
read -r _ _ _ _ _ adw_row _ _ _ _ _ _ _ _ _ < "$run/adw-gtk3" || { echo "no measure under adw-gtk3 (labwc exit $rc)"; exit 1; }
for t in $themes; do
	measure "$t"
	read -r room shown chooser subtitle close row mark tree places wclose wclosed titlebtn titlehover titleactive press < "$run/$t" || {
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
	[ "$places" = bar ] || { echo "$t: a selected row of the places sidebar has no straight 3 px bar at its start: $places"; exit 1; }
	[ "$wclose" = wclose ] || { echo "$t: the close button of a GTK 3 title bar is off the theme's close (or faint): $wclose"; exit 1; }
	[ "$wclosed" = wclose ] || { echo "$t: the close button of an unfocused GTK 3 window is off the theme's faint: $wclosed"; exit 1; }
	[ "$titlebtn" = titlebtn ] || { echo "$t: the default button of a title bar is off the theme's title-btn: $titlebtn"; exit 1; }
	[ "$titlehover" = titlehover ] || { echo "$t: the default button of a title bar under the pointer is off title-btn-hover: $titlehover"; exit 1; }
	[ "$titleactive" = titleactive ] || { echo "$t: the default button of a title bar pressed is off title-btn-active: $titleactive"; exit 1; }
	[ "$press" = bar ] || { echo "$t: a selected places row while pressed loses its bar or colour: $press"; exit 1; }
	read -r accent hb4 centred4 wclose4 text4 hover4 press4 wclosed4 < "$run/$t.4" || { echo "$t: no GTK 4 measure"; tail -n 5 "$run/$t.4.err"; exit 1; }
	[ "$accent" = accent ] || { echo "$t: GTK 4 draws a suggested button off the theme's accent: $accent"; exit 1; }
	[ "$hb4" = hb33 ] || { echo "$t: a GTK 4 header bar is not 33 px (32 and the bottom line, as GTK 3's): $hb4"; exit 1; }
	[ "$centred4" = centred ] || { echo "$t: a button of a GTK 4 title bar is not in its middle: $centred4"; exit 1; }
	[ "$wclose4" = wclose ] || { echo "$t: GTK 4's close button is off the theme's close (or faint): $wclose4"; exit 1; }
	[ "$text4" = text ] || { echo "$t: GTK 4 draws accent text off the theme's accent: $text4"; exit 1; }
	[ "$hover4" = sel ] || { echo "$t: GTK 4: a selected sidebar row under the pointer loses its colour: $hover4"; exit 1; }
	[ "$wclosed4" = wclose ] || { echo "$t: GTK 4's close button in an unfocused window is off the theme's faint: $wclosed4"; exit 1; }
	[ "$press4" = sel ] || { echo "$t: GTK 4: a selected sidebar row while pressed loses its colour: $press4"; exit 1; }
done
echo "theme test: ok"
