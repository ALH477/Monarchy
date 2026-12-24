#!/usr/bin/env bash
# monarchy-iso-build.sh -- add a /monarchy overlay to a Slackware install ISO.
#
# Usage:
#   monarchy-iso-build.sh --slackware-iso FILE --output FILE
#                         [--work-dir DIR] [--sets LIST] [--keep-work] [--dry-run]
#
# --slackware-iso FILE  Stock Slackware installation ISO (input, never modified).
# --output FILE         Path of the new ISO to write. Must not exist yet.
# --work-dir DIR        Scratch directory (default: a new temporary directory,
#                       removed afterwards unless --keep-work is given).
# --sets LIST           Package sets for the generated tagfiles
#                       (default: base,security).
# --keep-work           Keep the work directory.
# --dry-run             Check inputs and prerequisites and print the plan,
#                       without extracting, writing or creating anything.
#
# What the real build does:
#   1. Extracts the Slackware ISO into <work-dir>/iso-tree (xorriso -osirrox,
#      or bsdtar).
#   2. Generates tagfiles with installer/monarchy-gen-tagfiles.sh into
#      <work-dir>/iso-tree/monarchy/tagfiles/.
#   3. Copies etc/, scripts/, packages/, installer/, kernel/, screensavers/, desktop/, slackbuilds/,
#      tools/ and docs/ from this repository into <work-dir>/iso-tree/monarchy/.
#   4. Repacks a bootable ISO with xorriso, replaying the original boot
#      equipment (BIOS isolinux and UEFI El Torito) unchanged:
#        xorriso -indev STOCK -outdev OUT -boot_image any replay \
#                -map <work-dir>/iso-tree/monarchy /monarchy
#
# The Slackware installer itself is not modified. After booting the ISO, the
# overlay is on the install media under .../monarchy (see installer/README.md).
#
# Exit status: 0 ok, 1 build failure, 2 usage or input error.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

SLACKWARE_ISO=""
OUTPUT=""
WORK_DIR=""
SETS="base,security"
KEEP_WORK=0
DRY_RUN=0

OVERLAY_DIRS=(etc scripts packages installer kernel screensavers tools docs desktop slackbuilds)

usage() {
    sed -n '2,32p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

die() {
    echo "monarchy-iso-build: $*" >&2
    exit 2
}

need_value() {
    [ "$2" -ge 2 ] || die "$1 needs a value"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --slackware-iso) need_value "$1" $#; SLACKWARE_ISO="$2"; shift ;;
        --slackware-iso=*) SLACKWARE_ISO="${1#--slackware-iso=}" ;;
        --output) need_value "$1" $#; OUTPUT="$2"; shift ;;
        --output=*) OUTPUT="${1#--output=}" ;;
        --work-dir) need_value "$1" $#; WORK_DIR="$2"; shift ;;
        --work-dir=*) WORK_DIR="${1#--work-dir=}" ;;
        --sets) need_value "$1" $#; SETS="$2"; shift ;;
        --sets=*) SETS="${1#--sets=}" ;;
        --keep-work) KEEP_WORK=1 ;;
        --dry-run) DRY_RUN=1 ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1 (see --help)" ;;
    esac
    shift
done

[ -n "$SLACKWARE_ISO" ] || die "--slackware-iso is required (see --help)"
[ -n "$OUTPUT" ] || die "--output is required (see --help)"
[ -f "$SLACKWARE_ISO" ] || die "Slackware ISO not found: $SLACKWARE_ISO"
[ -r "$SLACKWARE_ISO" ] || die "Slackware ISO is not readable: $SLACKWARE_ISO"
[ -s "$SLACKWARE_ISO" ] || die "Slackware ISO is empty: $SLACKWARE_ISO"

# ISO 9660 volumes carry "CD001" at byte offset 32769 (sector 16).
magic=$(dd if="$SLACKWARE_ISO" bs=1 skip=32769 count=5 2>/dev/null || true)
[ "$magic" = "CD001" ] || die "not an ISO 9660 image (no CD001 signature): $SLACKWARE_ISO"

[ -e "$OUTPUT" ] && die "output already exists, refusing to overwrite: $OUTPUT"
out_dir=$(dirname "$OUTPUT")
[ -d "$out_dir" ] || die "output directory does not exist: $out_dir"

if [ -n "$WORK_DIR" ] && [ -e "$WORK_DIR" ] && [ -n "$(ls -A "$WORK_DIR" 2>/dev/null)" ]; then
    die "work directory exists and is not empty: $WORK_DIR"
fi

for d in "${OVERLAY_DIRS[@]}"; do
    [ -d "$REPO_ROOT/$d" ] || die "repository directory missing: $REPO_ROOT/$d"
done
[ -x "$SCRIPT_DIR/monarchy-gen-tagfiles.sh" ] || die "missing $SCRIPT_DIR/monarchy-gen-tagfiles.sh"

# Prerequisites.
have() { command -v "$1" >/dev/null 2>&1; }

EXTRACTOR=""
if have xorriso; then
    EXTRACTOR="xorriso"
elif have bsdtar; then
    EXTRACTOR="bsdtar"
fi
REPACKER=""
if have xorriso; then
    REPACKER="xorriso"
fi

missing=""
[ -n "$EXTRACTOR" ] || missing="xorriso or bsdtar (to extract the ISO)"
if [ -z "$REPACKER" ]; then
    if [ -n "$missing" ]; then missing="$missing; "; fi
    missing="${missing}xorriso (to repack a bootable ISO with the original boot equipment)"
fi

echo "Monarchy ISO overlay build"
echo "  input ISO:   $SLACKWARE_ISO"
echo "  output ISO:  $OUTPUT"
echo "  sets:        $SETS"
echo "  extractor:   ${EXTRACTOR:-none found}"
echo "  repacker:    ${REPACKER:-none found}"
echo "  overlay:     /monarchy/{tagfiles,$(IFS=,; echo "${OVERLAY_DIRS[*]}")}"

if [ "$DRY_RUN" -eq 1 ]; then
    echo
    echo "Dry run: nothing extracted, written or created."
    echo "Plan:"
    echo "  1. extract $SLACKWARE_ISO -> <work-dir>/iso-tree (${EXTRACTOR:-missing tool})"
    echo "  2. generate tagfiles -> <work-dir>/iso-tree/monarchy/tagfiles"
    echo "  3. copy ${OVERLAY_DIRS[*]} -> <work-dir>/iso-tree/monarchy/"
    echo "  4. repack -> $OUTPUT (xorriso -indev ... -outdev ... -boot_image any replay -map ... /monarchy)"
    if [ -n "$missing" ]; then
        echo
        echo "Note: a real build on this machine would fail; missing: $missing"
    fi
    exit 0
fi

[ -z "$missing" ] || die "missing prerequisite: $missing"

WORK_CREATED=0
if [ -z "$WORK_DIR" ]; then
    WORK_DIR=$(mktemp -d)
    WORK_CREATED=1
else
    mkdir -p "$WORK_DIR"
fi

cleanup() {
    if [ "$WORK_CREATED" -eq 1 ] && [ "$KEEP_WORK" -eq 0 ]; then
        rm -rf "$WORK_DIR"
    fi
}
trap cleanup EXIT

TREE="$WORK_DIR/iso-tree"
mkdir -p "$TREE"

echo "== extracting"
if [ "$EXTRACTOR" = "xorriso" ]; then
    xorriso -osirrox on -indev "$SLACKWARE_ISO" -extract / "$TREE" >/dev/null
else
    bsdtar -xf "$SLACKWARE_ISO" -C "$TREE"
fi
chmod -R u+w "$TREE"

echo "== staging /monarchy overlay"
mkdir -p "$TREE/monarchy"
"$SCRIPT_DIR/monarchy-gen-tagfiles.sh" --sets "$SETS" --output-dir "$TREE/monarchy/tagfiles"
for d in "${OVERLAY_DIRS[@]}"; do
    cp -a "$REPO_ROOT/$d" "$TREE/monarchy/"
done
for f in README.md LICENSE; do
    if [ -f "$REPO_ROOT/$f" ]; then cp -a "$REPO_ROOT/$f" "$TREE/monarchy/"; fi
done
rm -rf "$TREE/monarchy/screensavers/build" "$TREE/monarchy/tools/"*/build
find "$TREE/monarchy" -name '.git*' -prune -exec rm -rf {} +

echo "== repacking"
# Replay keeps the stock boot images and catalog; only the new directory is added.
xorriso -indev "$SLACKWARE_ISO" -outdev "$OUTPUT" \
    -boot_image any replay \
    -map "$TREE/monarchy" /monarchy

[ -s "$OUTPUT" ] || { echo "monarchy-iso-build: output was not created: $OUTPUT" >&2; exit 1; }
echo "monarchy-iso-build: wrote $OUTPUT ($(du -h "$OUTPUT" | cut -f1))"
if [ "$KEEP_WORK" -eq 1 ] || [ "$WORK_CREATED" -eq 0 ]; then
    echo "  work directory: $WORK_DIR"
fi
