#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
#
# Names the packages a set of changed paths reaches, so that only those are built and tested.
#   packages/<package>/...     that package (if it is still there at REV)
#   labwc/patches/...          labwc
#   brand/palette.json,        every package with a template among the palette's targets
#   brand/tools/...
#   other brand/ files         every package whose brand.list names the file
#   packages/build.sh          every package
# Anything else (docs, the site, apt/, CI, tools/) reaches no package. Give both names of a rename
# (git --no-renames) and unquoted paths (git -c core.quotePath=false): a path git still quotes (a
# newline, a quote or a backslash in it) cannot be mapped, and is refused.
#
# Usage: git -c core.quotePath=false diff --no-renames --name-only A B | tools/changed-packages.sh REV
#   REV is the commit the paths are read at (the one being pushed). Prints one package a line,
#   sorted; exit 0 (also when none), 2 when REV or what it holds cannot be read.
set -eu
export LC_ALL=C
die() { echo "changed-packages: $*" >&2; exit 2; }
[ $# = 1 ] || die "usage: tools/changed-packages.sh REV < paths"
rev=$1
git rev-parse -q --verify "$rev^{commit}" >/dev/null || die "no commit $rev"

dirs=$(git ls-tree -d --name-only "$rev" packages/) || die "cannot list packages/ at $rev"
# A package is a directory of packages/ with one of the four kinds build.sh knows.
is_package() {
	for k in debian/control series upstream components; do
		git cat-file -e "$rev:packages/$1/$k" 2>/dev/null && return 0
	done
	return 1
}
all_packages() {
	printf '%s\n' "$dirs" | sed -n 's#^packages/##p' | while IFS= read -r p; do
		if is_package "$p"; then echo "$p"; fi
	done
}
palette_packages() {
	if git cat-file -e "$rev:brand/palette.json" 2>/dev/null; then
		pal=$(git show "$rev:brand/palette.json") || die "cannot read brand/palette.json at $rev"
		printf '%s\n' "$pal" | grep -o '"packages/[^/"]*/' | sed 's#^"packages/##; s#/$##' || true
	else
		all_packages # no palette to ask: every package, rather than none
	fi
}
brand_list_packages() { # brand/<file>
	f=${1#brand/}
	all_packages | while IFS= read -r p; do
		git cat-file -e "$rev:packages/$p/brand.list" 2>/dev/null || continue
		list=$(git show "$rev:packages/$p/brand.list") || die "cannot read packages/$p/brand.list at $rev"
		if printf '%s\n' "$list" | grep -qxF -- "$f"; then echo "$p"; fi
	done
}

out=$(while IFS= read -r path; do
	case $path in
	'"'*) die "cannot map a path git quotes: $path" ;;
	packages/build.sh) all_packages ;;
	packages/*/*)
		p=${path#packages/}; p=${p%%/*}
		if is_package "$p"; then echo "$p"; fi
		;;
	labwc/patches/*) echo labwc ;;
	brand/palette.json | brand/tools/*) palette_packages ;;
	brand/*) brand_list_packages "$path" ;;
	esac
done) || exit 2
[ -z "$out" ] || printf '%s\n' "$out" | sort -u
