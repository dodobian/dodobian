#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
#
# Tests the git hooks (.githooks/) by committing in a throwaway repository that holds exactly the
# hooks and tools of this working tree. Each case is a commit that must go through or be refused,
# or a push to a throwaway remote, with a stand-in package builder, that must build the packages it
# names and go through, or be refused.
#
# Usage: tools/test-hooks.sh       exit 0 when every case behaves, 1 otherwise
# Needs git, shellcheck, gitleaks.
set -eu
export LC_ALL=C
root=$(cd "$(dirname "$0")/.." && pwd)
for t in git shellcheck gitleaks; do
	command -v "$t" >/dev/null || { echo "test-hooks: $t is missing: tested nothing" >&2; exit 2; }
done
work=$(mktemp -d "${TMPDIR:-/tmp}/test-hooks.XXXXXX")
trap 'rm -rf "$work"' EXIT
r=$work/repo
failures=0
ok() { echo "PASS $*"; }
bad() { echo "FAIL $*"; failures=$((failures + 1)); }

git init -q "$r"
cp -r "$root/.githooks" "$root/tools" "$r/"
cp "$root/.shellcheckrc" "$r/" 2>/dev/null || true
cd "$r"
git config user.name test
git config user.email test@example.org
git config commit.gpgsign false
git add -A
git commit -q --no-verify -m "chore: start"
git config core.hooksPath .githooks
printf '# test list\nzebrafinch\n' >"$(git rev-parse --git-path info/forbidden-words)"
cyr=$(printf '\320\224\320\276\320\264\320\276')

# <label> <want: pass|fail> <message>: commit what is staged; a refused commit is unstaged again.
commit() {
	out=$(git commit -q -m "$3" 2>&1) && rc=0 || rc=$?
	if { [ "$2" = pass ] && [ "$rc" = 0 ]; } || { [ "$2" = fail ] && [ "$rc" != 0 ]; }; then ok "$1"
	else bad "$1 (exit $rc): $(printf '%s' "$out" | tail -n 2 | tr '\n' ' ')"; fi
	git reset -q --hard HEAD
	git clean -qfd
}
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" >"$1"; git add "$1"; }

echo "== pre-commit"
put docs/a.md "plain English"
commit "clean text goes through" pass "docs: add a"
put docs/b.md "text with $cyr"
commit "Cyrillic outside site/ru/ refused" fail "docs: add b"
put site/ru/b.md "text with $cyr"
commit "Cyrillic in site/ru/ goes through" pass "docs: add b"
put docs/c.md "a ZebraFinch here"
commit "a forbidden word, any case, refused" fail "docs: add c"
put docs/d.md "clean in the index"
printf 'zebrafinch\n' >>docs/d.md
commit "the index is checked, not the working tree (clean index)" pass "docs: add d"
put docs/e.md "zebrafinch in the index"
printf 'clean\n' >docs/e.md
commit "the index is checked, not the working tree (dirty index)" fail "docs: add e"
# shellcheck disable=SC2016 # the test scripts are text; $1 must stay literal
put tools/bad.sh "$(printf '#!/bin/sh\necho $1\n')"
commit "a shell warning refused" fail "chore: add bad"
# shellcheck disable=SC2016 # the test scripts are text; $1 must stay literal
put tools/good.sh "$(printf '#!/bin/sh\necho "$1"\n')"
commit "a clean shell script goes through" pass "chore: add good"
token=$(printf 'gh%s_%s' p "$(printf '%s' "Q7mK2vR9xT4nB8cW1zL6yH3jF5sD0aP" | cut -c1-30)abCDef")
put config/f.txt "token = $token"
commit "a secret refused" fail "chore: add f"
put docs/g.md "fine"
export DODOBIAN_GITLEAKS=no-such-gitleaks
commit "gitleaks missing: refused" fail "docs: add g"
unset DODOBIAN_GITLEAKS
put docs/g.md "fine"
export DODOBIAN_SHELLCHECK=no-such-shellcheck
commit "shellcheck missing: refused" fail "docs: add g"
unset DODOBIAN_SHELLCHECK

echo "== commit-msg"
for m in "Add a file" "feat: Add a file" "feat: add a file." "feature: add a file" "feat(Scope): add a file" \
	"$(printf 'feat: add a file\n\nwhy %s' "$cyr")" "$(printf 'feat: add a file\n\nsee zebrafinch')" \
	"$(printf 'feat: add a file\n\n# a comment line that -m keeps, with %s' "$cyr")"; do
	put docs/h.md "fine"
	commit "refused: $(printf '%s' "$m" | tr '\n' ' ')" fail "$m"
done
for m in "feat: add a file" "fix(apt)!: refuse an empty target" "docs(site.ru): add a page" \
	"fixup! feat: add a file"; do
	put docs/h.md "fine $m"
	commit "goes through: $(printf '%s' "$m" | head -n 1)" pass "$m"
done

echo "== pre-push"
# A bare remote, a stand-in builder that writes down each package it is asked for and fails on
# $NEEDLE, and three packages: alpha (with a brand.list and a palette target), labwc, needle.
git init -q --bare "$work/remote.git"
git remote add origin "$work/remote.git"
export BUILT="$work/built" NEEDLE='' DODOBIAN_DOCKER=true
git branch -M main
# shellcheck disable=SC2016 # the stand-in is text; $1 must stay literal
put packages/build.sh '#!/bin/sh
# Test stand-in for the package builder: writes the package down, fails on $NEEDLE.
echo "$1" >>"$BUILT"
[ "$1" != "$NEEDLE" ]'
chmod +x packages/build.sh
put packages/alpha/debian/control "Source: alpha"
put packages/alpha/brand.list "svg/a.svg"
put packages/labwc/series "labwc"
put packages/needle/debian/control "Source: needle"
put brand/palette.json '{"targets": [{"template": "packages/alpha/x.in"}]}'
put brand/svg/a.svg "<svg/>"
commit "pre-push: packages set up" pass "chore: add packages"

# <label> <want: pass|fail> <packages built, space-separated> <git push arguments...>
push() {
	label=$1 want=$2 wanted=$3
	shift 3
	: >"$BUILT"
	out=$(git push -q "$@" 2>&1) && rc=0 || rc=$?
	got=$(sort "$BUILT" | tr '\n' ' ' | sed 's/ $//')
	if { [ "$want" = pass ] && [ "$rc" = 0 ]; } || { [ "$want" = fail ] && [ "$rc" != 0 ]; }; then
		if [ "$got" = "$wanted" ]; then ok "$label"; else bad "$label: built '$got', not '$wanted'"; fi
	else bad "$label (exit $rc): $(printf '%s' "$out" | tail -n 2 | tr '\n' ' ')"; fi
}
change() { put "$1" "$(date +%s%N)"; commit "change $1" pass "chore: change $1" >/dev/null; }

push "new branch: every package its commits reach" pass "alpha labwc needle" -u origin main
change docs/a.md
push "docs only: nothing built" pass "" origin main
change packages/alpha/x
push "a package's file: that package" pass "alpha" origin main
change labwc/patches/0001.patch
push "a labwc patch: labwc" pass "labwc" origin main
put brand/palette.json "{\"targets\": [{\"template\": \"packages/alpha/x.in\"}], \"n\": $(date +%s%N)}"
commit "change the palette" pass "chore: change the palette" >/dev/null
push "the palette: the packages it fills" pass "alpha" origin main
change brand/svg/a.svg
push "a brand file: the packages listing it" pass "alpha" origin main
change packages/alpha/y
NEEDLE=alpha push "a package that fails: refused" fail "alpha" origin main
push "the same push once it builds" pass "alpha" origin main
change packages/alpha/z
printf 'edit\n' >>packages/alpha/z
push "uncommitted changes in a built package: refused" fail "" origin main
git checkout -q -- packages/alpha/z
change packages/alpha/w
push "a commit that is not HEAD: refused" fail "" origin HEAD~1:refs/heads/main
push "HEAD itself" pass "alpha" origin main
change packages/alpha/v
DODOBIAN_DOCKER="$work/no-docker" push "no docker, a package changed: refused" fail "" origin main
push "the same with docker" pass "alpha" origin main
change docs/b.md
DODOBIAN_DOCKER="$work/no-docker" push "no docker, docs only: goes through" pass "" origin main
git branch topic
push "a new branch with nothing new: nothing built" pass "" origin topic
push "deleting a branch: nothing built" pass "" origin --delete topic
git tag v1
push "a tag: nothing built" pass "" origin v1

echo "== $failures failed"
[ "$failures" = 0 ]
