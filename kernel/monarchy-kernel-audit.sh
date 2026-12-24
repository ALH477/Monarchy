#!/usr/bin/env bash
# monarchy-kernel-audit.sh -- compare a kernel .config with the Monarchy baseline.
#
# Usage:
#   monarchy-kernel-audit.sh [--config FILE] [--baseline FILE] [--strict]
#
# --config FILE    Kernel configuration to audit. May be plain text or gzip
#                  compressed (.gz). Default: /proc/config.gz if readable,
#                  otherwise /boot/config-$(uname -r).
# --baseline FILE  Hardening fragment listing the required settings
#                  (default: kernel/monarchy-hardening.config next to this script).
# --strict         Require exact matches: a baseline "CONFIG_X=m" is not
#                  satisfied by "CONFIG_X=y", and a baseline
#                  "# CONFIG_X is not set" is not satisfied by a symbol that
#                  is absent from the kernel config.
#
# Without --strict:
#   - "CONFIG_X=m" also passes when the option is built in (=y), because the
#     feature is then available too;
#   - "# CONFIG_X is not set" also passes when the symbol does not exist in
#     this kernel at all (for example CONFIG_DEVKMEM, removed in Linux 5.13).
#
# Output: one line per baseline setting, then a summary.
# Exit status: 0 compliant, 1 gaps found, 2 usage or input error.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

CONFIG=""
BASELINE="$SCRIPT_DIR/monarchy-hardening.config"
STRICT=0

usage() {
    sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

die() {
    echo "monarchy-kernel-audit: $*" >&2
    exit 2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --config)
            [ $# -ge 2 ] || die "--config needs a file"
            CONFIG="$2"
            shift
            ;;
        --config=*) CONFIG="${1#--config=}" ;;
        --baseline)
            [ $# -ge 2 ] || die "--baseline needs a file"
            BASELINE="$2"
            shift
            ;;
        --baseline=*) BASELINE="${1#--baseline=}" ;;
        --strict) STRICT=1 ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1 (see --help)" ;;
    esac
    shift
done

if [ -z "$CONFIG" ]; then
    if [ -r /proc/config.gz ]; then
        CONFIG=/proc/config.gz
    elif [ -r "/boot/config-$(uname -r)" ]; then
        CONFIG="/boot/config-$(uname -r)"
    else
        die "no kernel config given, and neither /proc/config.gz nor /boot/config-$(uname -r) is readable"
    fi
fi

[ -f "$CONFIG" ] || die "kernel config not found: $CONFIG"
[ -r "$CONFIG" ] || die "kernel config not readable: $CONFIG"
[ -f "$BASELINE" ] || die "baseline not found: $BASELINE"
[ -r "$BASELINE" ] || die "baseline not readable: $BASELINE"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Decompress gzip input (magic 1f 8b) into a plain-text file.
magic=$(dd if="$CONFIG" bs=1 count=2 2>/dev/null | od -An -tx1 | tr -d ' \n')
if [ "$magic" = "1f8b" ]; then
    if command -v gzip >/dev/null 2>&1; then
        gzip -dc -- "$CONFIG" > "$WORK/config" || die "cannot decompress $CONFIG"
    elif command -v zcat >/dev/null 2>&1; then
        zcat -- "$CONFIG" > "$WORK/config" || die "cannot decompress $CONFIG"
    else
        die "$CONFIG is gzip compressed, but neither gzip nor zcat is available"
    fi
else
    cat -- "$CONFIG" > "$WORK/config"
fi

[ -s "$WORK/config" ] || die "kernel config is empty: $CONFIG"

# Look up a symbol in the kernel config. Prints one of:
#   y m n "string" number     the value
#   unset                     "# CONFIG_X is not set"
#   absent                    not mentioned at all
config_value() {
    local sym="$1" line
    line=$(grep -E "^CONFIG_${sym}=" "$WORK/config" | tail -n 1 || true)
    if [ -n "$line" ]; then
        printf '%s' "${line#CONFIG_"${sym}"=}"
        return 0
    fi
    if grep -q -E "^# CONFIG_${sym} is not set$" "$WORK/config"; then
        printf 'unset'
        return 0
    fi
    printf 'absent'
}

pass=0
mismatch=0
missing=0
lineno=0

echo "Monarchy kernel audit"
echo "  config:   $CONFIG"
echo "  baseline: $BASELINE"
if [ "$STRICT" -eq 1 ]; then echo "  mode:     strict"; fi
echo

while IFS= read -r line || [ -n "$line" ]; do
    lineno=$((lineno + 1))
    sym=""
    want=""
    if [[ "$line" =~ ^CONFIG_([A-Za-z0-9_]+)=(.*)$ ]]; then
        sym="${BASH_REMATCH[1]}"
        want="${BASH_REMATCH[2]}"
    elif [[ "$line" =~ ^\#[[:space:]]CONFIG_([A-Za-z0-9_]+)[[:space:]]is[[:space:]]not[[:space:]]set[[:space:]]*$ ]]; then
        sym="${BASH_REMATCH[1]}"
        want="unset"
    else
        # Comments and blank lines.
        continue
    fi

    have=$(config_value "$sym")
    result=""
    note=""

    if [ "$want" = "unset" ]; then
        if [ "$have" = "unset" ]; then
            result=pass
        elif [ "$have" = "absent" ]; then
            if [ "$STRICT" -eq 1 ]; then
                result=missing
                note="symbol absent"
            else
                result=pass
                note="symbol absent, treated as disabled"
            fi
        else
            result=mismatch
        fi
    elif [ "$have" = "absent" ]; then
        result=missing
        note="symbol absent"
    elif [ "$have" = "$want" ]; then
        result=pass
    elif [ "$want" = "m" ] && [ "$have" = "y" ] && [ "$STRICT" -eq 0 ]; then
        result=pass
        note="built in, satisfies =m"
    else
        result=mismatch
    fi

    want_text="$want"
    [ "$want" = "unset" ] && want_text="not set"
    have_text="$have"
    [ "$have" = "unset" ] && have_text="not set"

    case "$result" in
        pass)
            pass=$((pass + 1))
            if [ -n "$note" ]; then
                printf '  [ PASS ]     CONFIG_%-32s want %-8s have %-8s (%s)\n' "$sym" "$want_text" "$have_text" "$note"
            else
                printf '  [ PASS ]     CONFIG_%-32s want %-8s have %s\n' "$sym" "$want_text" "$have_text"
            fi
            ;;
        mismatch)
            mismatch=$((mismatch + 1))
            printf '  [ MISMATCH ] CONFIG_%-32s want %-8s have %s\n' "$sym" "$want_text" "$have_text"
            ;;
        missing)
            missing=$((missing + 1))
            printf '  [ MISSING ]  CONFIG_%-32s want %-8s have absent\n' "$sym" "$want_text"
            ;;
    esac
done < "$BASELINE"

total=$((pass + mismatch + missing))
[ "$total" -gt 0 ] || die "baseline contains no CONFIG settings: $BASELINE"

echo
echo "Summary: $total checked, $pass pass, $mismatch mismatch, $missing missing."
if [ $((mismatch + missing)) -gt 0 ]; then
    exit 1
fi
exit 0
