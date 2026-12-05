# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 The Dodobian authors
# shellcheck shell=sh disable=SC2034 # the variables are read by the scripts that source this file
#
# Shared by the dodo-session scripts (sourced, not run).

DODO_LIB=/usr/libexec/dodo-session
DODO_DEFAULTS=/usr/share/dodo

# Timestamped line in the session log (the scripts send stderr there).
say() {
	printf '%s %s: %s\n' "$(date +%H:%M:%S)" "${0##*/}" "$*" >&2
}

# Value of a key in session.conf: the machine file first, the user's file wins, an empty value
# ("key =") too, which takes the machine's back to the default. Lines are "key = value"; "#"
# starts a comment line. The value may hold spaces (a path), not at its ends. The files are read,
# never sourced; each gets a newline added, as editors may save the last line without one (sed
# would then glue the user's value to the machine's).
conf_get() {
	for f in /etc/dodo/session.conf "${XDG_CONFIG_HOME:-$HOME/.config}/dodo/session.conf"; do
		[ -r "$f" ] && { cat "$f"; echo; } | sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p"
	done | sed 's/[[:space:]]*$//' | tail -n 1
}

# Output names go into generated XML and JSON: letters, digits and - _ . only
# (a comma separates names in a list).
valid_outputs() {
	case $1 in
	*[!A-Za-z0-9._,-]*) return 1 ;;
	esac
	return 0
}

# The runtime layer: generated at login, first in XDG_CONFIG_DIRS.
runtime_dir() {
	printf '%s/dodo' "${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is not set}"
}

# The Midnight Commander skin the session gives (dodo-theme's chamarel, in the terminal's own
# colours), or nothing when the user chose one: MC_SKIN already set, or a skin= in mc's ini, which
# MC_SKIN would override. mc writes skin=default itself when it saves its setup, so default is no
# choice (one who picked mc's default skin on purpose cannot be told apart). An ini that cannot be
# read is no answer: the session leaves mc alone.
mc_skin() {
	[ -z "${MC_SKIN:-}" ] || return 0
	ini=${XDG_CONFIG_HOME:-$HOME/.config}/mc/ini
	chosen=
	if [ -e "$ini" ]; then
		chosen=$(sed -n 's/^[[:space:]]*skin[[:space:]]*=[[:space:]]*//p' "$ini") || return 0
	fi
	case $(printf '%s' "$chosen" | tr -d '[:space:]') in
	'' | default) echo chamarel ;;
	esac
}
