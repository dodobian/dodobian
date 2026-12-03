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
# A bare remote, a stand-in builder that writes down each package it is asked for, fails on $NEEDLE
# and, as the real one, starts build/<package>/ afresh and leaves a .deb there (holding the
# package's files, to show what was built), and five packages: alpha (a brand.list, a palette
# target), beta (its test installs alpha), delta (its test installs needle), labwc, needle.
git init -q --bare "$work/remote.git"
git remote add origin "$work/remote.git"
export BUILT="$work/built" NEEDLE='' DODOBIAN_DOCKER=true
git branch -M main
# shellcheck disable=SC2016 # the stand-in is text; $1 must stay literal
put packages/build.sh '#!/bin/sh
# Test stand-in for the package builder: writes the package down, fails on $NEEDLE.
rm -rf "build/$1" && mkdir -p "build/$1"
echo "$1" >>"$BUILT"
[ "$1" != "$NEEDLE" ] || exit "${NEEDLE_RC:-1}"
find "packages/$1" -type f | sort | xargs cat >"build/$1/$1_1_all.deb"'
chmod +x packages/build.sh
put packages/alpha/debian/control "Source: alpha"
put packages/alpha/brand.list "svg/a.svg"
put packages/beta/debian/control "Source: beta"
put packages/beta/test-with "alpha"
put packages/delta/debian/control "Source: delta"
put packages/delta/test-with "needle"
put packages/labwc/series "labwc"
put packages/needle/debian/control "Source: needle"
put brand/palette.json '{"targets": [{"template": "packages/alpha/x.in"}]}'
put brand/svg/a.svg "<svg/>"
put .gitignore "build/"
commit "pre-push: packages set up" pass "chore: add packages"

# <label> <want: pass|fail> <packages built, in order, space-separated> <git push arguments...>
# A refusal may also be required to say $SAYS; with QUIET=1 the hook must not even skip a package
# (stamps can hide a wrong set when nothing is built). commit() resets and cleans the tree after each
# commit: make uncommitted edits after change().
push() {
	label=$1 want=$2 wanted=$3
	shift 3
	: >"$BUILT"
	out=$(git push -q "$@" 2>&1) && rc=0 || rc=$?
	got=$(tr '\n' ' ' <"$BUILT" | sed 's/ $//')
	if { [ "$want" = pass ] && [ "$rc" = 0 ]; } || { [ "$want" = fail ] && [ "$rc" != 0 ]; }; then
		if [ "$got" != "$wanted" ]; then bad "$label: built '$got', not '$wanted'"
		elif [ -n "${SAYS:-}" ] && ! printf '%s' "$out" | grep -qF -- "$SAYS"; then
			bad "$label: does not say '$SAYS': $(printf '%s' "$out" | tail -n 2 | tr '\n' ' ')"
		elif [ -n "${QUIET:-}" ] && printf '%s' "$out" | grep -q '^pre-push:'; then
			bad "$label: the hook was not quiet: $(printf '%s' "$out" | grep '^pre-push:' | head -n 2 | tr '\n' ' ')"
		else ok "$label"; fi
	else bad "$label (exit $rc): $(printf '%s' "$out" | tail -n 2 | tr '\n' ' ')"; fi
}
change() { put "$1" "$(date +%s%N)"; commit "change $1" pass "chore: change $1" >/dev/null; }

push "new branch: every package its commits reach, installed ones first" pass "alpha beta needle delta labwc" -u origin main
change docs/a.md
QUIET=1 push "docs only: nothing built" pass "" origin main
change packages/beta/x
push "a package's file: that package; what its test installs is fresh" pass "beta" origin main
change packages/alpha/x
push "a package another test installs: both, in order" pass "alpha beta" origin main
change labwc/patches/0001.patch
push "a labwc patch: labwc" pass "labwc" origin main
put brand/palette.json "{\"targets\": [{\"template\": \"packages/alpha/x.in\"}], \"n\": $(date +%s%N)}"
commit "change the palette" pass "chore: change the palette" >/dev/null
push "the palette: its targets and their dependents, nothing else" pass "alpha beta" origin main
change brand/tools/wordmark.py
QUIET=1 push "a brand generator other than theme.py: nothing built" pass "" origin main
change brand/svg/a.svg
push "a brand file: the packages listing it" pass "alpha beta" origin main
git mv brand/svg/a.svg brand/svg/renamed.svg
commit "rename a brand file" pass "chore: rename a brand file" >/dev/null
push "a renamed brand file: the package listing its old name" pass "alpha beta" origin main
change "packages/alpha/caf$(printf '\303\251')"
push "a path with a non-ASCII name: its package" pass "alpha beta" origin main
change packages/beta/y
rm -f build/alpha/.prepush-src
push "a stale build of an installed package: rebuilt first" pass "alpha beta" origin main
change packages/beta/t
printf 'tampered\n' >>build/alpha/alpha_1_all.deb
push "an installed package's .deb changed by hand: rebuilt first" pass "alpha beta" origin main
change packages/alpha/y
NEEDLE=beta SAYS="beta failed to build or test" push "a package that fails: refused" fail "alpha beta" origin main
NEEDLE=beta NEEDLE_RC=2 SAYS="could not build beta" push "a build that could not run: not checked" fail "beta" origin main
push "the retry: what passed at these sources is skipped" pass "beta" origin main
change packages/alpha/z
printf 'EDIT-IN-THE-TREE\n' >>packages/alpha/z
push "an uncommitted edit: goes through" pass "alpha beta" origin main
if grep -q EDIT-IN-THE-TREE build/alpha/*.deb; then bad "the build took the uncommitted edit"
else ok "the build is of the commit, not of the working tree"; fi
git checkout -q -- packages/alpha/z
change labwc/patches/0002.patch
printf 'draft\n' >brand/draft.txt
push "an untracked file in brand/: goes through" pass "labwc" origin main
rm -f brand/draft.txt
change packages/alpha/w
change packages/alpha/u
push "a commit that is not HEAD: that commit is built" pass "alpha beta" origin HEAD~1:refs/heads/main
push "then HEAD" pass "alpha beta" origin main
git checkout -q -b docs-only
change docs/c.md
git checkout -q main
push "another branch, docs only, not HEAD: goes through" pass "" origin docs-only
change packages/alpha/v
DODOBIAN_DOCKER="$work/no-docker" SAYS="docker is missing" push "no docker, a package changed: refused" fail "" origin main
push "the same with docker" pass "alpha beta" origin main
change docs/b.md
DODOBIAN_DOCKER="$work/no-docker" push "no docker, docs only: goes through" pass "" origin main
put packages/needle/test-with "delta"
commit "a test-with cycle" pass "chore: make a test-with cycle" >/dev/null
SAYS="test-with cycle" push "a test-with cycle: refused" fail "" origin main
git rm -q packages/needle/test-with
commit "no cycle" pass "chore: drop the cycle" >/dev/null
push "the cycle undone: nothing to build" pass "" origin main
put packages/beta/test-with "$(printf 'alpha\ngone')"
commit "a test-with naming no package" pass "chore: name a missing package" >/dev/null
SAYS="names gone, which is not a package" push "a test-with naming no package: refused" fail "" origin main
put packages/beta/test-with "alpha"
commit "test-with fixed" pass "chore: fix test-with" >/dev/null
push "test-with fixed: nothing to build" pass "" origin main
git checkout -q -b via-url
change docs/u.md
QUIET=1 push "a new branch pushed to a URL: only its own commits" pass "" "$work/remote.git" via-url
git checkout -q main
# A new branch whose only new commit is a merge, with a conflict resolved inside a package.
git checkout -q -b left; change packages/needle/k; push "left branch" pass "needle delta" origin left
git checkout -q main; git checkout -q -b right; change packages/needle/k; push "right branch" pass "needle delta" origin right
git checkout -q -b merged left
git merge -q right >/dev/null 2>&1 && rc=0 || rc=$?
if [ "$rc" != 0 ] && [ -f "$(git rev-parse --git-path MERGE_HEAD)" ]; then ok "the merge stops on a conflict"
else bad "the merge did not stop on a conflict (exit $rc)"; fi
put packages/needle/k "resolved"
commit "merge" pass "chore: merge right into left" >/dev/null
if [ "$(git rev-list --parents -n 1 HEAD | wc -w)" = 3 ]; then ok "a merge commit"; else bad "not a merge commit"; fi
push "a new branch of one merge: the package it resolves" pass "needle delta" origin merged
git checkout -q main
git branch topic
push "a new branch with nothing new: nothing built" pass "" origin topic
push "deleting a branch: nothing built" pass "" origin --delete topic
git tag v1
push "a tag: nothing built" pass "" origin v1
if [ "$(git worktree list | wc -l)" = 1 ]; then ok "no worktree left behind"
else bad "worktrees left: $(git worktree list | tail -n +2 | tr '\n' ' ')"; fi

echo "== $failures failed"
[ "$failures" = 0 ]
