#!/usr/bin/env bash
# kernel/riscv64/rt-audit.sh -- verify every setting in jh7110-rt.config
# survived "make olddefconfig" in a target kernel .config.
#
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FRAGMENT="${SCRIPT_DIR}/jh7110-rt.config"
CONFIG_FILE=""
STRICT="no"

usage() {
  cat <<'EOF'
Usage: kernel/riscv64/rt-audit.sh --config <path> [--fragment <path>] [--strict]

Verifies every CONFIG_*=y, =m, =<val>, and "# CONFIG_* is not set" directive
in jh7110-rt.config against a resolved kernel .config (or /proc/config.gz).

Options:
  --config <path>     Kernel .config or gzipped config.gz to check (required)
  --fragment <path>   Baseline fragment (default: kernel/riscv64/jh7110-rt.config)
  --strict            Require exact =m match (default allows =y to satisfy =m)
  -h, --help          Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --config)   CONFIG_FILE="${2:?--config requires a path}"; shift 2 ;;
    --fragment) FRAGMENT="${2:?--fragment requires a path}"; shift 2 ;;
    --strict)   STRICT="yes"; shift ;;
    -h|--help)  usage; exit 0 ;;
    *)          echo "rt-audit.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[ -n "$CONFIG_FILE" ] || { echo "rt-audit.sh: --config is required" >&2; usage >&2; exit 2; }
[ -r "$CONFIG_FILE" ] || { echo "rt-audit.sh: cannot read config: $CONFIG_FILE" >&2; exit 2; }
[ -r "$FRAGMENT" ]    || { echo "rt-audit.sh: cannot read fragment: $FRAGMENT" >&2; exit 2; }

TMP_CFG=""
cleanup() { if [ -n "$TMP_CFG" ]; then rm -f "$TMP_CFG"; fi; }
trap cleanup EXIT

CFG_SRC="$CONFIG_FILE"
case "$CONFIG_FILE" in
  *.gz)
    TMP_CFG="$(mktemp)"
    gzip -dc "$CONFIG_FILE" > "$TMP_CFG"
    CFG_SRC="$TMP_CFG"
    ;;
esac

pass=0
fail=0

while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    "") continue ;;
    "# CONFIG_"*" is not set")
      sym="${line#\# }"
      sym="${sym% is not set}"
      if grep -qx "# ${sym} is not set" "$CFG_SRC"; then
        pass=$((pass + 1))
      elif grep -q "^${sym}=" "$CFG_SRC"; then
        actual="$(grep "^${sym}=" "$CFG_SRC" | head -n1)"
        printf 'FAIL  %-38s expected: not set   actual: %s\n' "$sym" "$actual" >&2
        fail=$((fail + 1))
      else
        pass=$((pass + 1))
      fi
      ;;
    \#*) continue ;;
    CONFIG_*=*)
      sym="${line%%=*}"
      want="${line#*=}"
      if grep -qx "${sym}=${want}" "$CFG_SRC"; then
        pass=$((pass + 1))
      elif [ "$STRICT" != "yes" ] && [ "$want" = "m" ] && grep -qx "${sym}=y" "$CFG_SRC"; then
        pass=$((pass + 1))
      else
        actual="$(grep -E "^(${sym}=.*|# ${sym} is not set)$" "$CFG_SRC" | head -n1 || true)"
        [ -n "$actual" ] || actual="(missing)"
        printf 'FAIL  %-38s expected: %s=%s   actual: %s\n' "$sym" "$sym" "$want" "$actual" >&2
        fail=$((fail + 1))
      fi
      ;;
  esac
done < "$FRAGMENT"

printf 'rt-audit.sh: %d passed, %d failed (fragment: %s)\n' "$pass" "$fail" "$(basename "$FRAGMENT")"
[ "$fail" -eq 0 ]
