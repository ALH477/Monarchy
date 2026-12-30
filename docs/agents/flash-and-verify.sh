#!/bin/sh
# /usr/bin/flash-and-verify -- idempotent MonarchyOS SD image flash + read-back.
# Usage: flash-and-verify.sh <image.img> [expected-serial]
# Requires sudo for dd/e2fsck; uses udisksctl for unmounting when available.
set -eu

IMG="${1:?usage: $0 <image.img> [expected-serial]}"
EXPECT_SERIAL="${2:-816820130806}"
DEV=/dev/sda

have() { command -v "$1" >/dev/null 2>&1; }

die() { echo "flash-and-verify: $*" >&2; exit 1; }

[ -r "$IMG" ] || die "image not readable: $IMG"

serial="$(udevadm info --query=property --name="$DEV" 2>/dev/null \
  | sed -n 's/^ID_SERIAL_SHORT=//p')"
[ -n "$serial" ] || die "no serial for $DEV (is the card in the reader?)"
[ "$serial" = "$EXPECT_SERIAL" ] || die "serial mismatch: $serial != $EXPECT_SERIAL"

echo "target $DEV serial=$serial model=$(cat /sys/block/sda/device/model 2>/dev/null)"

unmount_all() {
  for p in /dev/sda1 /dev/sda2 /dev/sda3 /dev/sda4; do
    [ -e "$p" ] || continue
    if have udisksctl; then
      udisksctl unmount -b "$p" --no-user-interaction >/dev/null 2>&1 || true
    fi
  done
  if have findmnt && findmnt -rn -S "$DEV" >/dev/null 2>&1; then
    die "something from $DEV is still mounted"
  fi
}

unmount_all
echo "flashing $IMG -> $DEV ..."
sudo dd if="$IMG" of="$DEV" bs=4M conv=fsync status=progress
sync
sleep 2
unmount_all

img_hash() {
  if have python3; then
    python3 - "$1" "$2" "$3" <<'PY'
import hashlib, sys
path, skip, count = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
h = hashlib.sha256()
with open(path, 'rb') as f:
    f.seek(skip * 512)
    left = count * 512
    while left > 0:
        b = f.read(min(4 * 1024 * 1024, left))
        if not b:
            break
        h.update(b)
        left -= len(b)
print(h.hexdigest())
PY
  else
    dd if="$1" bs=512 skip="$2" count="$3" status=none | sha256sum | cut -d' ' -f1
  fi
}

tab="$(sfdisk -d "$IMG")"
for part in boot spl; do
  line="$(printf '%s\n' "$tab" | grep "name=\"$part\"" || true)"
  [ -n "$line" ] || continue
  off="$(printf '%s\n' "$line" | sed -E 's/.*start=[[:space:]]*([0-9]+).*/\1/')"
  sz="$(printf '%s\n' "$line" | sed -E 's/.*size=[[:space:]]*([0-9]+).*/\1/')"
  a="$(img_hash "$IMG" "$off" "$sz")"
  b="$(img_hash "$DEV" "$off" "$sz")"
  [ "$a" = "$b" ] || die "$part partition hash mismatch: $a != $b"
  echo "PASS: $part partition byte-identical ($a)"
done

line="$(printf '%s\n' "$tab" | grep 'name="root"')"
off="$(printf '%s\n' "$line" | sed -E 's/.*start=[[:space:]]*([0-9]+).*/\1/')"
sz="$(printf '%s\n' "$line" | sed -E 's/.*size=[[:space:]]*([0-9]+).*/\1/')"
tmp="$(mktemp)"
sudo dd if="$DEV" of="$tmp" bs=512 skip="$off" count="$sz" status=none
e2fsck -fn "$tmp" >/dev/null 2>&1 || die "e2fsck -fn found errors in the flashed rootfs"
echo "PASS: root ext4 clean (e2fsck -fn)"
if have debugfs; then
  shadow="$(debugfs -R 'cat /etc/shadow' "$tmp" 2>/dev/null | awk -F: '$1=="monarch"{print $2":"$3}')"
  # shellcheck disable=SC2016 # literal case pattern, not expansion
  case "$shadow" in
    '$6$'*:0) echo "PASS: monarch password is SHA-512 and expired (lastchange=0)" ;;
    *) die "unexpected shadow status: $shadow" ;;
  esac
  debugfs -R 'cat /etc/inittab' "$tmp" 2>/dev/null | grep -qE 'tty1::respawn:/(sbin/getty|usr/bin/kiosk-start)' \
    && echo "PASS: inittab tty1 respawn present"
fi
rm -f "$tmp"
unmount_all
echo "DONE: card flashed and verified; safe to eject."
