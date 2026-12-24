#!/bin/sh
# /usr/libexec/monarchy/judge-lib.sh -- fail-closed config-judge + LKG helper
# SPDX-License-Identifier: BSD-2-Clause
#
# Provides mandatory Exsecutor judge invocation and Last-Known-Good (LKG)
# fallback for every Monarchy rc script and applier.
#
# Environment overrides (used by tests and staged roots):
#   MONARCHY_JUDGE_DIR     extra directory searched first for judge binaries
#   MONARCHY_LKG_DIR       LKG directory (default: /var/lib/monarchy/lkg)
#   MONARCHY_DEFAULTS_DIR  shipped defaults dir (default: /usr/share/monarchy/defaults)

MONARCHY_LKG_DIR="${MONARCHY_LKG_DIR:-/var/lib/monarchy/lkg}"
MONARCHY_DEFAULTS_DIR="${MONARCHY_DEFAULTS_DIR:-/usr/share/monarchy/defaults}"
export MONARCHY_JUDGED_CONF=""
export MONARCHY_JUDGED_SOURCE=""

monarchy_judge_log() {
  _tag="$1"
  shift
  printf '%s: %s\n' "$_tag" "$*" >&2
  if command -v logger >/dev/null 2>&1; then
    logger -p authpriv.err -t "$_tag" -- "$*" 2>/dev/null || true
  fi
}

monarchy_find_judge() {
  _jname="$1"
  if [ -n "${MONARCHY_JUDGE_DIR:-}" ] && [ -x "${MONARCHY_JUDGE_DIR}/${_jname}" ]; then
    printf '%s\n' "${MONARCHY_JUDGE_DIR}/${_jname}"
    return 0
  fi
  if command -v "$_jname" >/dev/null 2>&1; then
    command -v "$_jname"
    return 0
  fi
  if [ -x "/usr/bin/${_jname}" ]; then
    printf '/usr/bin/%s\n' "$_jname"
    return 0
  fi
  return 1
}

# Usage: monarchy_judge_select <tag> <judge-bin> <lkg-name> <live-conf> [default-conf]
# On return 0: MONARCHY_JUDGED_CONF is a judged-valid file path, and
#              MONARCHY_JUDGED_SOURCE is "live", "lkg", or "default".
# On return 1: refused (missing judge, or live/lkg/default all invalid/missing).
monarchy_judge_select() {
  _tag="$1"
  _jname="$2"
  _lkg_name="$3"
  _live="$4"
  _def="${5:-${MONARCHY_DEFAULTS_DIR}/${_lkg_name}}"
  _lkg="${MONARCHY_LKG_DIR}/${_lkg_name}"

  MONARCHY_JUDGED_CONF=""
  MONARCHY_JUDGED_SOURCE=""

  _jbin="$(monarchy_find_judge "$_jname" || true)"
  if [ -z "$_jbin" ]; then
    monarchy_judge_log "$_tag" "REFUSED: mandatory judge '${_jname}' is missing; will not apply unjudged '${_live}'"
    return 1
  fi

  if [ -r "$_live" ]; then
    if _out="$("$_jbin" < "$_live" 2>&1)"; then
      MONARCHY_JUDGED_CONF="$_live"
      MONARCHY_JUDGED_SOURCE="live"
      return 0
    else
      monarchy_judge_log "$_tag" "REJECTED '${_live}' by ${_jname}: ${_out}"
    fi
  else
    monarchy_judge_log "$_tag" "MISSING '${_live}'; checking last-known-good"
  fi

  if [ -r "$_lkg" ]; then
    if _lout="$("$_jbin" < "$_lkg" 2>&1)"; then
      monarchy_judge_log "$_tag" "FALLBACK: keeping last-known-good '${_lkg}'"
      MONARCHY_JUDGED_CONF="$_lkg"
      MONARCHY_JUDGED_SOURCE="lkg"
      return 0
    else
      monarchy_judge_log "$_tag" "REJECTED LKG '${_lkg}': ${_lout}"
    fi
  fi

  if [ -n "$_def" ] && [ -r "$_def" ]; then
    if _dout="$("$_jbin" < "$_def" 2>&1)"; then
      monarchy_judge_log "$_tag" "FALLBACK: applying shipped default '${_def}'"
      MONARCHY_JUDGED_CONF="$_def"
      MONARCHY_JUDGED_SOURCE="default"
      return 0
    else
      monarchy_judge_log "$_tag" "REJECTED shipped default '${_def}': ${_dout}"
    fi
  fi

  monarchy_judge_log "$_tag" "REFUSED: no valid config, LKG, or shipped default for '${_lkg_name}'"
  return 1
}

monarchy_judge_save_lkg() {
  _lkg_name="$1"
  _src="$2"
  [ -r "$_src" ] || return 0
  if mkdir -p "$MONARCHY_LKG_DIR" 2>/dev/null; then
    chmod 0755 "$MONARCHY_LKG_DIR" 2>/dev/null || true
    _tmp="${MONARCHY_LKG_DIR}/.${_lkg_name}.tmp.$$"
    if cp "$_src" "$_tmp" 2>/dev/null; then
      chmod 0644 "$_tmp" 2>/dev/null || true
      mv -f "$_tmp" "${MONARCHY_LKG_DIR}/${_lkg_name}" 2>/dev/null || rm -f "$_tmp"
    fi
  fi
}
