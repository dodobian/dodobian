#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
#
# Names the packages a set of changed paths reaches, so that only those are built and tested.
#   packages/<package>/...           that package (if it is still there at REV)
#   labwc/patches/...                labwc
#   brand/palette.json,              every package with a template among the palette's targets
#   brand/tools/theme.py             (build.sh runs theme.py --check over them)
#   other brand/ files               every package whose brand.list names the file
#   packages/build.sh                every package
# Anything else (docs, the site, apt/, CI, tools/, the other brand generators) reaches no package.
# Give both names of a rename (git --no-renames) and unquoted paths (git -c core.quotePath=false):
# a path git still quotes (a newline, a quote or a backslash in it) cannot be mapped, and is refused.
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

# Every git question is asked on its own, its answer kept: no failure hides inside a pipeline.
dirs=$(git ls-tree -d --name-only "$rev" packages/) || die "cannot list packages/ at $rev"
all=
for d in $dirs; do
	p=${d#packages/}
	case $p in *[!a-z0-9.+-]*) die "not a package name: $p" ;; esac
	for k in debian/control series upstream components; do
		if git cat-file -e "$rev:packages/$p/$k" 2>/dev/null; then all="$all $p"; break; fi
	done
done
is_package() { case " $all " in *" $1 "*) return 0 ;; esac; return 1; }

if git cat-file -e "$rev:brand/palette.json" 2>/dev/null; then
	pal=$(git show "$rev:brand/palette.json") || die "cannot read brand/palette.json at $rev"
	# The text is in hand; a palette without targets names none.
	targets=$(printf '%s\n' "$pal" | grep -o '"packages/[^/"]*/' | sed 's#^"packages/##; s#/$##' | sort -u)
else
	targets=$all # no palette to ask: every package, rather than none
fi

# The brand.list of every package, read once: "<package> <file>" a line.
lists=
for p in $all; do
	git cat-file -e "$rev:packages/$p/brand.list" 2>/dev/null || continue
	l=$(git show "$rev:packages/$p/brand.list") || die "cannot read packages/$p/brand.list at $rev"
	lists="$lists$(printf '%s\n' "$l" | sed -e '/^#/d' -e '/^$/d' -e "s#^#$p #")
"
done

out=
while IFS= read -r path; do
	case $path in
	'"'*) die "cannot map a path git quotes: $path" ;;
	packages/build.sh) out="$out $all" ;;
	packages/*/*)
		p=${path#packages/}; p=${p%%/*}
		if is_package "$p"; then out="$out $p"; fi
		;;
	labwc/patches/*) out="$out labwc" ;;
	brand/palette.json | brand/tools/theme.py) out="$out $targets" ;;
	brand/tools/*) ;;
	brand/*)
		f=${path#brand/}
		while IFS=' ' read -r p lf; do
			if [ "$lf" = "$f" ]; then out="$out $p"; fi
		done <<EOF
$lists
EOF
		;;
	esac
done
for p in $out; do echo "$p"; done | sort -u
