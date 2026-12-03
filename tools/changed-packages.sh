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
# Anything else (docs, the site, apt/, CI, tools/) reaches no package.
#
# Usage: git diff --name-only A B | tools/changed-packages.sh REV
#   REV is the commit the paths are read at (the one being pushed). Prints one package a line,
#   sorted; exit 0 (also when none), 2 when REV cannot be read.
set -eu
export LC_ALL=C
[ $# = 1 ] || { echo "usage: tools/changed-packages.sh REV < paths" >&2; exit 2; }
rev=$1
git rev-parse -q --verify "$rev^{commit}" >/dev/null || { echo "changed-packages: no commit $rev" >&2; exit 2; }

# A package is a directory of packages/ with one of the four kinds build.sh knows.
is_package() {
	for k in debian/control series upstream components; do
		git cat-file -e "$rev:packages/$1/$k" 2>/dev/null && return 0
	done
	return 1
}
all_packages() {
	git ls-tree -d --name-only "$rev" packages/ | sed 's#^packages/##' | while IFS= read -r p; do
		if is_package "$p"; then echo "$p"; fi
	done
}
palette_packages() {
	git show "$rev:brand/palette.json" 2>/dev/null | grep -o '"packages/[^/"]*/' | sed 's#^"packages/##; s#/$##' || true
}
brand_list_packages() { # brand/<file>
	f=${1#brand/}
	all_packages | while IFS= read -r p; do
		if git show "$rev:packages/$p/brand.list" 2>/dev/null | grep -qxF -- "$f"; then echo "$p"; fi
	done
}

out=$(while IFS= read -r path; do
	case $path in
	packages/build.sh) all_packages ;;
	packages/*/*)
		p=${path#packages/}; p=${p%%/*}
		if is_package "$p"; then echo "$p"; fi
		;;
	labwc/patches/*) echo labwc ;;
	brand/palette.json | brand/tools/*) palette_packages ;;
	brand/*) brand_list_packages "$path" ;;
	esac
done)
[ -z "$out" ] || printf '%s\n' "$out" | sort -u
