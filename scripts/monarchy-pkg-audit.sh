#!/usr/bin/env bash
# monarchy-pkg-audit.sh -- validate Monarchy package lists and report which
# listed packages are installed.
#
# Usage:
#   monarchy-pkg-audit.sh [--pkg-dir DIR] [LIST ...]
#   monarchy-pkg-audit.sh --syntax-only [LIST ...]
#
# LIST ...        Package list files (default: packages/*.list in the repo).
# --pkg-dir DIR   Directory of installed-package records, as in Slackware's
#                 /var/log/packages. Each file name is
#                 <name>-<version>-<arch>-<build>.
# --syntax-only   Only validate list syntax; do not look at installed packages.
# -h, --help      Show this help.
#
# Without --pkg-dir, /var/log/packages is used when it exists (Slackware).
# Otherwise only syntax is checked.
#
# The script only reads; it never installs, removes or upgrades anything.
#
# Exit status:
#   0  lists are valid and (if a package directory was checked) nothing is missing
#   1  syntax errors, or at least one listed package is missing
#   2  usage error

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

PKG_DIR=""
SYNTAX_ONLY=0
LISTS=()

usage() {
    sed -n '2,24p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

die() {
    echo "monarchy-pkg-audit: $*" >&2
    exit 2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --pkg-dir)
            [ $# -ge 2 ] || die "--pkg-dir needs a directory"
            PKG_DIR="$2"
            shift
            ;;
        --pkg-dir=*) PKG_DIR="${1#--pkg-dir=}" ;;
        --syntax-only) SYNTAX_ONLY=1 ;;
        -h|--help) usage; exit 0 ;;
        --) shift; LISTS+=("$@"); break ;;
        -*) die "unknown option: $1 (see --help)" ;;
        *) LISTS+=("$1") ;;
    esac
    shift
done

if [ "${#LISTS[@]}" -eq 0 ]; then
    shopt -s nullglob
    for list in "$REPO_ROOT"/packages/*.list; do
        # *-optional.list files describe opt-in extras, not expected packages.
        case "$list" in
            *-optional.list) continue ;;
        esac
        LISTS+=("$list")
    done
    shopt -u nullglob
    [ "${#LISTS[@]}" -gt 0 ] || die "no package lists given and none found in $REPO_ROOT/packages"
fi

if [ "$SYNTAX_ONLY" -eq 0 ] && [ -z "$PKG_DIR" ] && [ -d /var/log/packages ]; then
    PKG_DIR=/var/log/packages
fi
if [ -n "$PKG_DIR" ] && [ ! -d "$PKG_DIR" ]; then
    die "package directory does not exist: $PKG_DIR"
fi

syntax_errors=0
missing_total=0
listed_total=0

# Slackware package names: letters, digits, and _ . + -
valid_name='^[A-Za-z0-9][A-Za-z0-9._+-]*$'

# Print the package name from an installed-package record file name:
# strip the trailing -<version>-<arch>-<build>.
record_name() {
    local f="$1"
    f="${f%-*}"   # build
    f="${f%-*}"   # arch
    f="${f%-*}"   # version
    printf '%s' "$f"
}

declare -A INSTALLED=()
if [ -n "$PKG_DIR" ] && [ "$SYNTAX_ONLY" -eq 0 ]; then
    for rec in "$PKG_DIR"/*; do
        [ -e "$rec" ] || continue
        INSTALLED["$(record_name "${rec##*/}")"]=1
    done
fi

check_installed=0
if [ -n "$PKG_DIR" ] && [ "$SYNTAX_ONLY" -eq 0 ]; then
    check_installed=1
fi

echo "Monarchy package list audit"
if [ "$check_installed" -eq 1 ]; then
    echo "Installed-package records: $PKG_DIR (${#INSTALLED[@]} records)"
else
    echo "Installed-package records: none checked (syntax only)"
fi
echo

for list in "${LISTS[@]}"; do
    echo "== $list"
    if [ ! -f "$list" ] || [ ! -r "$list" ]; then
        echo "  [ERROR] cannot read list"
        syntax_errors=$((syntax_errors + 1))
        continue
    fi

    declare -A SEEN=()
    lineno=0
    entries=0
    installed=0
    missing=0

    while IFS= read -r line || [ -n "$line" ]; do
        lineno=$((lineno + 1))
        line="${line%$'\r'}"
        # Drop comments and surrounding whitespace.
        line="${line%%#*}"
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        [ -n "$line" ] || continue

        if [[ "$line" =~ [[:space:]] ]]; then
            echo "  [ERROR] line $lineno: more than one package name: $line"
            syntax_errors=$((syntax_errors + 1))
            continue
        fi
        if ! [[ "$line" =~ $valid_name ]]; then
            echo "  [ERROR] line $lineno: invalid package name: $line"
            syntax_errors=$((syntax_errors + 1))
            continue
        fi
        if [ -n "${SEEN[$line]:-}" ]; then
            echo "  [WARN]  line $lineno: duplicate entry: $line (first at line ${SEEN[$line]})"
            continue
        fi
        SEEN["$line"]=$lineno
        entries=$((entries + 1))

        if [ "$check_installed" -eq 1 ]; then
            if [ -n "${INSTALLED[$line]:-}" ]; then
                printf '  [installed] %s\n' "$line"
                installed=$((installed + 1))
            else
                printf '  [MISSING]   %s\n' "$line"
                missing=$((missing + 1))
            fi
        fi
    done < "$list"

    listed_total=$((listed_total + entries))
    missing_total=$((missing_total + missing))
    if [ "$check_installed" -eq 1 ]; then
        echo "  -- $entries listed, $installed installed, $missing missing"
    else
        echo "  -- $entries listed"
    fi
    unset SEEN
    echo
done

echo "Summary: $listed_total packages listed, $syntax_errors syntax errors, $missing_total missing."

if [ "$syntax_errors" -gt 0 ] || [ "$missing_total" -gt 0 ]; then
    exit 1
fi
exit 0
