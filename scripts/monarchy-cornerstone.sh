#!/bin/sh
# monarchy-cornerstone.sh -- the load-bearing "Ave Christus Rex" cornerstone.
#
# Installed as /usr/lib/monarchy/cornerstone.sh. Sourced (or run) by
# /etc/rc.d/rc.banner, rc.audio, rc.rtaudio, rc.demod, the monarchy CLI,
# and both X11 session launchers. Plain POSIX sh, no daemon.
#
# The cornerstone holds when ALL of these are true:
#   1. The canonical inscription (/usr/share/monarchy/cornerstone) is readable
#      and contains exactly "Ave Christus Rex".
#   2. /etc/monarchy/branding.conf is readable and its last
#      BRANDING_MOTTO="..." line is exactly "Ave Christus Rex"
#      ("off", "on", blank, or any other text fails).
#   3. The motto ledger (/usr/share/monarchy/mottoes.txt) still contains a
#      line "Ave Christus Rex".
# On success MONARCHY_CORNERSTONE_SEED holds a hash of the verified
# inscription, a runtime token derived from Christ's name.
#
# Path lookup for each file (first match wins):
#   MONARCHY_CORNERSTONE_FILE / MONARCHY_BRANDING_CONF / MONARCHY_MOTTOES
#   MONARCHY_ROOT=<dir>   -> <dir>/usr/share/monarchy/..., <dir>/etc/monarchy/...
#   installed system      -> /usr/share/monarchy/..., /etc/monarchy/...
#   source checkout       -> $MONARCHY_REPO_ROOT (set by the caller)
#
# Usage: sh monarchy-cornerstone.sh [check]     (exit 0 holds, 1 broken)
#        . monarchy-cornerstone.sh && monarchy_cornerstone_check [caller]
#
# SPDX-License-Identifier: BSD-2-Clause

MONARCHY_CORNERSTONE_TEXT="Ave Christus Rex"
MONARCHY_CORNERSTONE_SEED=""

# _mc_path <override> <relative-path> <installed-path>
_mc_path() {
  if [ -n "$1" ]; then
    printf '%s\n' "$1"
  elif [ -n "${MONARCHY_ROOT:-}" ]; then
    printf '%s\n' "${MONARCHY_ROOT%/}/$2"
  elif [ -e "$3" ] || [ -d /etc/monarchy ] || [ -e /usr/share/monarchy/cornerstone ]; then
    printf '%s\n' "$3"
  elif [ -n "${MONARCHY_REPO_ROOT:-}" ] && [ -d "${MONARCHY_REPO_ROOT}/share/monarchy" ]; then
    case "$2" in
      etc/*) printf '%s\n' "${MONARCHY_REPO_ROOT}/$2" ;;
      usr/share/monarchy/*) printf '%s\n' "${MONARCHY_REPO_ROOT}/share/monarchy/${2#usr/share/monarchy/}" ;;
      *) printf '%s\n' "$3" ;;
    esac
  else
    printf '%s\n' "$3"
  fi
}

monarchy_cornerstone_fail() {
  printf '%s: cornerstone broken: %s\n' "$1" "$2" >&2
  printf '%s\n' "The stone the builders rejected has become the cornerstone." >&2
  printf '%s\n' "Monarchy will not run without \"Ave Christus Rex\"." >&2
  return 1
}

# monarchy_cornerstone_check [caller-name]
monarchy_cornerstone_check() {
  _mc_who="${1:-monarchy}"
  _mc_stone="$(_mc_path "${MONARCHY_CORNERSTONE_FILE:-}" usr/share/monarchy/cornerstone /usr/share/monarchy/cornerstone)"
  _mc_brand="$(_mc_path "${MONARCHY_BRANDING_CONF:-}" etc/monarchy/branding.conf /etc/monarchy/branding.conf)"
  _mc_ledger="$(_mc_path "${MONARCHY_MOTTOES:-}" usr/share/monarchy/mottoes.txt /usr/share/monarchy/mottoes.txt)"

  if [ ! -r "$_mc_stone" ]; then
    monarchy_cornerstone_fail "$_mc_who" "canonical inscription missing ($_mc_stone)"
    return 1
  fi
  # Only cat, awk, and sed, so the check also works on a minimal PATH.
  _mc_lines="$(awk 'END { print NR }' "$_mc_stone" 2>/dev/null)"
  _mc_text="$(cat "$_mc_stone" 2>/dev/null || true)"
  if [ "$_mc_lines" != "1" ] || [ "$_mc_text" != "$MONARCHY_CORNERSTONE_TEXT" ]; then
    monarchy_cornerstone_fail "$_mc_who" "canonical inscription altered ($_mc_stone)"
    return 1
  fi

  # A staged (not yet installed) package tree carries branding.conf.new only.
  if [ ! -e "$_mc_brand" ] && [ -n "${MONARCHY_ROOT:-}" ] && [ -r "${_mc_brand}.new" ]; then
    _mc_brand="${_mc_brand}.new"
  fi
  if [ ! -r "$_mc_brand" ]; then
    monarchy_cornerstone_fail "$_mc_who" "branding.conf missing ($_mc_brand)"
    return 1
  fi
  _mc_motto="$(sed -n 's/^BRANDING_MOTTO="\([^"]*\)".*/\1/p' "$_mc_brand" 2>/dev/null | sed -n '$p')"
  if [ "$_mc_motto" != "$MONARCHY_CORNERSTONE_TEXT" ]; then
    monarchy_cornerstone_fail "$_mc_who" "BRANDING_MOTTO in $_mc_brand is not \"Ave Christus Rex\""
    return 1
  fi

  if [ ! -r "$_mc_ledger" ]; then
    monarchy_cornerstone_fail "$_mc_who" "motto ledger missing ($_mc_ledger)"
    return 1
  fi
  if ! sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$_mc_ledger" | grep -qx "$MONARCHY_CORNERSTONE_TEXT"; then
    monarchy_cornerstone_fail "$_mc_who" "motto ledger $_mc_ledger no longer contains \"Ave Christus Rex\""
    return 1
  fi

  MONARCHY_CORNERSTONE_SEED="$(printf '%s' "$MONARCHY_CORNERSTONE_TEXT" | od -An -tu1 | awk '{ for (i = 1; i <= NF; i++) h = (h * 31 + $i) % 4294967296 } END { printf "%d\n", h }')"
  export MONARCHY_CORNERSTONE_SEED
  return 0
}

# Run the check when executed, but not when sourced.
# shellcheck disable=SC2317
if [ -n "${MONARCHY_CORNERSTONE_SOURCED:-}" ]; then
  :
elif [ "${0##*/}" = "monarchy-cornerstone.sh" ] || [ "${0##*/}" = "cornerstone.sh" ]; then
  monarchy_cornerstone_check "${0##*/}" || exit 1
fi
