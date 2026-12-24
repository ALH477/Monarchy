#!/usr/bin/env bash
# monarchy-gen-tagfiles.sh -- generate Slackware tagfiles from packages/*.list.
#
# Usage:
#   monarchy-gen-tagfiles.sh [--sets LIST] [--packages-dir DIR]
#                            [--series-map FILE] [--output-dir DIR]
#                            [--external-series NAME] [--stdout]
#
# --sets LIST          Comma- or space-separated package sets to install
#                      (default: base,security). Each set NAME is read from
#                      <packages-dir>/NAME.list.
# --packages-dir DIR   Directory holding the *.list files
#                      (default: packages/ next to this script's repository).
# --series-map FILE    "series package" map of the target Slackware release
#                      (default: installer/slackware64-15.0.series).
# --output-dir DIR     Where to write the tagfiles (default: ./tagfiles).
# --external-series N  Series directory used for packages that are not in the
#                      Slackware release, such as SlackBuilds.org builds
#                      (default: monarchy).
# --stdout             Print the tagfiles instead of writing them.
#
# Output layout (what Slackware setup's "tagpath" prompt mode expects: one
# subdirectory per series, each holding a file named "tagfile"):
#
#   <output-dir>/a/tagfile
#   <output-dir>/ap/tagfile
#   ...
#   <output-dir>/monarchy/tagfile     packages not shipped by Slackware
#   <output-dir>/SUMMARY.txt          selected sets, counts, external packages
#
# Every package of every series in the map gets a line: "pkg:ADD" when it is
# in a selected set, "pkg:SKP" otherwise. Packages from the lists that are not
# in the map are written as "pkg:ADD" in <external-series>/tagfile; they are
# not on the Slackware media, so install them afterwards with installpkg.
#
# In setup, choose prompt mode "tagpath" and enter <output-dir>. Series you do
# not select in the series menu are not installed at all.
#
# Exit status: 0 ok, 2 usage or input error.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

SETS="base,security"
PACKAGES_DIR="$REPO_ROOT/packages"
SERIES_MAP="$SCRIPT_DIR/slackware64-15.0.series"
OUTPUT_DIR="./tagfiles"
EXTERNAL_SERIES="monarchy"
TO_STDOUT=0

usage() {
    sed -n '2,38p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

die() {
    echo "monarchy-gen-tagfiles: $*" >&2
    exit 2
}

need_value() {
    [ "$2" -ge 2 ] || die "$1 needs a value"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --sets) need_value "$1" $#; SETS="$2"; shift ;;
        --sets=*) SETS="${1#--sets=}" ;;
        --packages-dir) need_value "$1" $#; PACKAGES_DIR="$2"; shift ;;
        --packages-dir=*) PACKAGES_DIR="${1#--packages-dir=}" ;;
        --series-map) need_value "$1" $#; SERIES_MAP="$2"; shift ;;
        --series-map=*) SERIES_MAP="${1#--series-map=}" ;;
        --output-dir) need_value "$1" $#; OUTPUT_DIR="$2"; shift ;;
        --output-dir=*) OUTPUT_DIR="${1#--output-dir=}" ;;
        --external-series) need_value "$1" $#; EXTERNAL_SERIES="$2"; shift ;;
        --external-series=*) EXTERNAL_SERIES="${1#--external-series=}" ;;
        --stdout) TO_STDOUT=1 ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1 (see --help)" ;;
    esac
    shift
done

[ -d "$PACKAGES_DIR" ] || die "packages directory not found: $PACKAGES_DIR"
[ -f "$SERIES_MAP" ] || die "series map not found: $SERIES_MAP"
[ -n "$OUTPUT_DIR" ] || die "--output-dir must not be empty"
[[ "$EXTERNAL_SERIES" =~ ^[a-z0-9]+$ ]] || \
    die "--external-series must be a lower-case name of letters and digits: $EXTERNAL_SERIES"

# Split the set list on commas and whitespace.
read -r -a SET_LIST <<< "${SETS//,/ }"
[ "${#SET_LIST[@]}" -gt 0 ] || die "--sets must name at least one set"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Selected packages, one per line, validated.
: > "$WORK/selected"
for set in "${SET_LIST[@]}"; do
    [[ "$set" =~ ^[A-Za-z0-9._-]+$ ]] || die "invalid set name: $set"
    list="$PACKAGES_DIR/$set.list"
    [ -f "$list" ] || die "package list not found: $list"
    lineno=0
    while IFS= read -r line || [ -n "$line" ]; do
        lineno=$((lineno + 1))
        line="${line%%#*}"
        # shellcheck disable=SC2086 # deliberate word split: trims and splits
        set -- $line
        [ $# -gt 0 ] || continue
        [ $# -eq 1 ] || die "$list:$lineno: expected one package name, got: $line"
        [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]] || \
            die "$list:$lineno: invalid package name: $1"
        echo "$1" >> "$WORK/selected"
    done < "$list"
done
sort -u "$WORK/selected" -o "$WORK/selected"

# Series map: "series package".
: > "$WORK/map"
lineno=0
while IFS= read -r line || [ -n "$line" ]; do
    lineno=$((lineno + 1))
    line="${line%%#*}"
    # shellcheck disable=SC2086
    set -- $line
    [ $# -gt 0 ] || continue
    [ $# -eq 2 ] || die "$SERIES_MAP:$lineno: expected 'series package'"
    [[ "$1" =~ ^[a-z0-9]+$ ]] || die "$SERIES_MAP:$lineno: invalid series name: $1"
    [[ "$2" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]] || \
        die "$SERIES_MAP:$lineno: invalid package name: $2"
    [ "$1" != "$EXTERNAL_SERIES" ] || \
        die "$SERIES_MAP:$lineno: series '$1' clashes with --external-series"
    printf '%s %s\n' "$1" "$2" >> "$WORK/map"
done < "$SERIES_MAP"
[ -s "$WORK/map" ] || die "series map is empty: $SERIES_MAP"

# A package listed twice in the map (same or different series) is an error.
dups=$(awk '{ print $2 }' "$WORK/map" | sort | uniq -d)
[ -z "$dups" ] || die "$SERIES_MAP: package listed more than once: $(echo "$dups" | tr '\n' ' ')"

awk '{ print $2 }' "$WORK/map" | sort -u > "$WORK/known"
comm -23 "$WORK/selected" "$WORK/known" > "$WORK/external"
comm -12 "$WORK/selected" "$WORK/known" > "$WORK/internal"

awk -v sel="$WORK/internal" '
    BEGIN {
        while ((getline p < sel) > 0) want[p] = 1
    }
    {
        tag = ($2 in want) ? "ADD" : "SKP"
        print $1 " " $2 ":" tag
    }
' "$WORK/map" | sort -k1,1 -k2,2 > "$WORK/tags"

mapfile -t SERIES < <(awk '{ print $1 }' "$WORK/map" | sort -u)

emit_series() {
    local series="$1"
    awk -v s="$series" '$1 == s { print $2 }' "$WORK/tags"
}

emit_external() {
    awk '{ print $0 ":ADD" }' "$WORK/external"
}

count_add() {
    awk -v s="$1" '$1 == s && $2 ~ /:ADD$/ { n++ } END { print n + 0 }' "$WORK/tags"
}

summary() {
    echo "# Monarchy tagfiles"
    echo "# Generated by installer/monarchy-gen-tagfiles.sh"
    echo "# Sets: ${SET_LIST[*]}"
    echo "# Series map: $SERIES_MAP"
    echo "#"
    printf '# %-10s %6s %6s\n' series ADD SKP
    local s add total
    for s in "${SERIES[@]}"; do
        add=$(count_add "$s")
        total=$(awk -v s="$s" '$1 == s { n++ } END { print n + 0 }' "$WORK/tags")
        printf '  %-10s %6s %6s\n' "$s" "$add" "$((total - add))"
    done
    if [ -s "$WORK/external" ]; then
        printf '  %-10s %6s %6s\n' "$EXTERNAL_SERIES" "$(wc -l < "$WORK/external")" 0
        echo "#"
        echo "# Not in the Slackware release (install later with installpkg, e.g."
        echo "# packages built from SlackBuilds.org):"
        sed 's/^/#   /' "$WORK/external"
    fi
}

if [ "$TO_STDOUT" -eq 1 ]; then
    for s in "${SERIES[@]}"; do
        echo "==> $s/tagfile"
        emit_series "$s"
    done
    if [ -s "$WORK/external" ]; then
        echo "==> $EXTERNAL_SERIES/tagfile"
        emit_external
    fi
    echo "==> SUMMARY.txt"
    summary
    exit 0
fi

mkdir -p "$OUTPUT_DIR"
for s in "${SERIES[@]}"; do
    mkdir -p "$OUTPUT_DIR/$s"
    emit_series "$s" > "$OUTPUT_DIR/$s/tagfile"
done
if [ -s "$WORK/external" ]; then
    mkdir -p "$OUTPUT_DIR/$EXTERNAL_SERIES"
    emit_external > "$OUTPUT_DIR/$EXTERNAL_SERIES/tagfile"
elif [ -f "$OUTPUT_DIR/$EXTERNAL_SERIES/tagfile" ]; then
    rm -f "$OUTPUT_DIR/$EXTERNAL_SERIES/tagfile"
fi
summary > "$OUTPUT_DIR/SUMMARY.txt"

echo "monarchy-gen-tagfiles: wrote tagfiles for ${#SERIES[@]} series to $OUTPUT_DIR"
echo "  sets: ${SET_LIST[*]}"
echo "  selected Slackware packages: $(wc -l < "$WORK/internal")"
if [ -s "$WORK/external" ]; then
    echo "  not in Slackware (see $EXTERNAL_SERIES/tagfile): $(tr '\n' ' ' < "$WORK/external")"
fi
