# Contributing to Dodobian

Dodobian is a Debian distribution built around Dodo Desktop, a classic desktop: Labwc and Waybar
with our own packages on top, a patch stack for Labwc (scenefx: rounded corners and soft shadows,
later animations), and the brand. Everything lives in this one repository.

## Layout

| Path | What |
|---|---|
| `brand/` | logo, palette, wallpapers and the generators that produce them |
| `labwc/` | patches on top of upstream Labwc tags, one file per patch with a "why" header |
| `packages/` | sources of our Debian packages |
| `apt/` | the APT archive: creating its key and releasing packages to it |
| `site/` | the website |
| `docs/` | public documentation |
| `tools/` | checks of the repository itself: shellcheck over every script, the text rules, tests of the hooks |
| `.githooks/` | the pre-commit and commit-msg hooks |
| `.github/workflows/` | CI |

## Before the first commit

Enable the hooks in every clone; git does not do it for you:

```sh
git config core.hooksPath .githooks
git config core.hooksPath      # must print .githooks
tools/test-hooks.sh            # must end with "0 failed": proves the hooks run and refuse
```

The pre-commit hook checks what is staged: no Cyrillic outside `site/ru/`, no secrets (it needs
[gitleaks](https://github.com/gitleaks/gitleaks) and refuses without it), and shellcheck over every
script (it needs shellcheck). The commit-msg hook checks the Conventional Commits form below. CI runs
the same checks on the whole tree, so an unwired hook is caught there.

The pre-push hook builds and tests, with `packages/build.sh`, every package the pushed commits change
(`tools/changed-packages.sh` names them: a package's own files, a Labwc patch, the palette or a brand
file it uses), and every package whose `test-with` installs one of them, the installed ones first. It
builds each pushed commit from a snapshot of it (a detached `git worktree`), so what is built is what
is pushed, whatever the working tree holds meanwhile. A package already built from the same sources,
or built and tested at them in the last 24 hours, is skipped and says so: retrying a push that failed
after a green build is quick. A `test-with` that names no package, or a cycle of them, refuses the
push. It needs docker; logs go to `build/prepush/`. A push that changes only documents, the site or
tools builds nothing; one that changes Labwc takes minutes.

Each clone may also keep a list of words that must never be published, one per line, in
`.git/info/forbidden-words` (inside `.git`, so never committed): host names, home paths, the names of
private tools. The hooks refuse any staged line or commit message that contains one of them.

## Rules

- **This repository is public.** Do not commit research notes, session logs, machine details
  (disk serials, hostnames, IP addresses, home paths), server details, e-mail addresses or secrets.
  Working notes live outside the repository.
- **Licence.** New files are GPL-2.0-or-later, `Copyright (C) <year> The Dodobian authors`.
  Patches in `labwc/` modify Labwc and follow its licence, GPL-2.0-only.
- **Commits** follow [Conventional Commits](https://www.conventionalcommits.org/):
  `<type>[optional scope]: <description>`, in English, imperative mood, lowercase, no trailing period.
  Commit with an address you are happy to publish; a GitHub noreply address works.
- **Language.** Code, comments, file names and commit messages are in English. Translations of the
  website live in `site/<lang>/` (Russian in `site/ru/`); nothing else carries another language.
- **Names.** Dodo Desktop (Dodo for short) is the desktop, Dodobian the distribution. Whatever
  could run on another distribution carries the desktop's name: packages `dodo-*`, among them the
  `dodo-desktop` metapackage, commands, `/usr/share/dodo`, `/etc/dodo`, `DODO_*` variables. Only
  what belongs to Debian packaging and our archive is `dodobian-*`: the `dodobian-desktop`
  metapackage (`dodo-desktop` plus the distribution's defaults), the archive keyring, the
  installer, and the `+dodobian<N>` rebuilds of Debian packages.
  Chamarel is the visual style of the desktop (GTK and labwc themes, icons): made to be installed on
  any distribution on its own, it ships as `chamarel-*` packages that the `dodo-*` ones depend on.
- **Generated files** are regenerated from their tools in `brand/tools/`, never edited by hand.
- **Shell scripts** follow [docs/shell.md](docs/shell.md); a new test is proven by making it fail once.
- **Configs ship as Debian packages**, so `apt upgrade` updates them. No `git clone` installers.
