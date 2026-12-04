#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
#
# Tests brand/tools/theme.py on a palette of its own: a copy of the tool runs in a throwaway root
# (the tool finds its root from where it lies) with a small palette, one template and its output.
# Each case breaks one thing and runs `theme.py --check`; it must refuse with the expected message,
# or pass where the case says so. The last case runs the check on this repository's own palette.
#
# Usage: brand/tools/test-theme.sh   exit 0 when every case behaves, 1 otherwise, 2 could not test
# Needs python3.
set -eu
export LC_ALL=C
root=$(cd "$(dirname "$0")/../.." && pwd)
command -v python3 >/dev/null || { echo "test-theme: python3 is missing: tested nothing" >&2; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/test-theme.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT TERM HUP
mkdir -p "$work/brand/tools" "$work/t"
cp "$root/brand/tools/theme.py" "$work/brand/tools/"
failures=0

# A clean fixture: every role used, the pair above its threshold, ANSI dark to light, output fresh.
reset() {
	cat >"$work/brand/palette.json" <<'EOF'
{
  "brand": { "dark": "#101010" },
  "variants": {
    "light": {
      "fg": { "color": "dark" },
      "bg": { "color": "#FFFFFF" },
      "ansi-black": { "color": "#000000" },
      "ansi-bright-black": { "color": "#555555" },
      "ansi-white": { "color": "#AAAAAA" },
      "ansi-bright-white": { "color": "#FFFFFF" }
    }
  },
  "pairs": { "light": [ ["fg", "bg", "text"] ] },
  "targets": [ { "template": "t/a.in", "output": "t/a-light", "variant": "light", "comment": "#" } ]
}
EOF
	printf '%s\n' '# a template' 'fg @@fg@@ on @@bg@@' \
		'ansi @@ansi-black@@ @@ansi-bright-black@@ @@ansi-white@@ @@ansi-bright-white@@' >"$work/t/a.in"
	python3 "$work/brand/tools/theme.py" >/dev/null 2>"$work/err" ||
		{ echo "test-theme: the clean fixture does not build:" >&2; cat "$work/err" >&2; exit 2; }
}

# Change the palette with one python statement on P (the parsed JSON).
palette() {
	python3 -c 'import json, sys
p = sys.argv[1]
P = json.load(open(p))
exec(sys.argv[2])
json.dump(P, open(p, "w"))' "$work/brand/palette.json" "$1"
}

# <label> <want: pass|fail> <text the refusal must hold, or "" for a pass>
check() {
	python3 "$work/brand/tools/theme.py" --check >"$work/out" 2>&1 && rc=0 || rc=$?
	if [ "$2" = pass ] && [ "$rc" = 0 ]; then
		echo "PASS $1"
	elif [ "$2" = fail ] && [ "$rc" = 1 ] && grep -qF -- "$3" "$work/out"; then
		echo "PASS $1"
	else
		echo "FAIL $1 (exit $rc, wanted $2${3:+ with \"$3\"}): $(tail -n 3 "$work/out" | tr '\n' ' ')"
		failures=$((failures + 1))
	fi
	reset
}

reset
check "the clean fixture passes" pass ""

palette 'P["variants"]["light"]["fg"]["color"] = "#777777"'
check "text below 4.5 is refused with its ratio" fail "light: fg on bg = 4.48 < 4.5 (text)"
palette 'P["variants"]["light"]["fg"]["color"] = "#767676"'
python3 "$work/brand/tools/theme.py" >/dev/null 2>&1 || true # a new colour: a fresh output, or a refusal for check to show
check "text at 4.54 passes (the other side of the line)" pass ""
palette 'P["variants"]["light"]["fg"]["color"] = "#969696"; P["pairs"]["light"][0][2] = "graphic"'
check "a graphic below 3.0 is refused" fail "light: fg on bg = 2.96 < 3.0 (graphic)"
palette 'P["pairs"]["light"].append(["fg", "nowhere", "text"])'
check "a pair naming an unknown role is refused" fail "pairs/light: unknown role 'nowhere'"
palette 'P["pairs"]["light"][0][2] = "body"'
check "a pair of an unknown kind is refused" fail "pairs/light: kind 'body' is not one of"
palette 'P["pairs"]["light"].append(["fg", "bg"])'
check "a pair that is not three items is refused" fail "is not [foreground, background, kind]"
palette 'P["pairs"]["dusk"] = []'
check "pairs of an unknown variant are refused" fail "pairs/dusk: no such variant"
palette 'P["variants"]["light"]["ansi-white"]["color"] = "#222222"'
check "ANSI white darker than bright black is refused" fail "light: ansi-bright-black must be darker than ansi-white"
palette 'P["variants"]["light"]["ansi-black"]["color"] = "#555555"'
check "ANSI black as light as bright black is refused" fail "light: ansi-black must be darker than ansi-bright-black"

printf '%s\n' 'x #a1b2c3' >>"$work/t/a.in"
check "a colour literal in a template is refused" fail "colour literal '#a1b2c3'"
printf '%s\n' 'x @@Bad@@' >>"$work/t/a.in"
check "a malformed token is refused" fail "malformed token"
printf '%s\n' 'x @@nope@@' >>"$work/t/a.in"
check "a template naming an unknown role is refused" fail "unknown role 'nope'"
palette 'P["variants"]["light"]["spare"] = {"color": "#123456"}'
check "a role no template uses is refused" fail "light/spare: role used by no template"
palette 'P["variants"]["light"]["fg"]["color"] = "ghost"'
check "a role pointing to a missing brand colour is refused" fail "light/fg: 'ghost' is neither"
palette 'P["brand"]["dark"] = "#10101"'
check "a brand colour that is not #RRGGBB is refused" fail "brand/dark: '#10101' is not #RRGGBB"
printf '%s\n' 'edited by hand' >>"$work/t/a-light"
check "an output edited by hand is refused as out of date" fail "t/a-light is out of date"

python3 "$root/brand/tools/theme.py" --check >"$work/out" 2>&1 && rc=0 || rc=$?
if [ "$rc" = 0 ]; then echo "PASS this repository's palette passes"
else echo "FAIL this repository's palette (exit $rc): $(tail -n 3 "$work/out" | tr '\n' ' ')"; failures=$((failures + 1)); fi

echo "test-theme: $failures failed"
[ "$failures" = 0 ]
