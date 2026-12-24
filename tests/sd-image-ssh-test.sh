#!/usr/bin/env bash
# tests/sd-image-ssh-test.sh -- CI test for monarchy-sd-image.sh first-boot SSH
# password hashing, shadow expiry, root SSH lockdown, and dual-kernel extlinux.
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail
PATH="${PATH}:/sbin:/usr/sbin"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0
ok()   { echo "PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }

SECRET="S3cr3t-M0narchy-Test-Pw-99"
IMG="${WORK}/test-sd.img"
FAKE_RT="${WORK}/Image-rt"
FAKE_DISP="${WORK}/Image-display"
printf "FAKE-RT-KERNEL" > "$FAKE_RT"
printf "FAKE-DISPLAY-KERNEL" > "$FAKE_DISP"

"${REPO_ROOT}/image/monarchy-sd-image.sh" \
  --output "$IMG" \
  --minimal-rootfs \
  --kernel "$FAKE_RT" \
  --display-kernel "$FAKE_DISP" \
  --ssh-user monarch \
  --ssh-password "$SECRET" \
  --boot-mb 36 \
  --root-mb 16 >/dev/null

# 1. Plaintext password must NEVER appear anywhere in the raw image
if grep -aFq "$SECRET" "$IMG"; then
  fail "plaintext SSH password leaked into raw SD image"
else
  ok "no plaintext SSH password anywhere in raw SD image"
fi

# Extract FAT32 boot (36 MiB at sector 4096) and ext4 root (16 MiB at sector 77824)
ROOT_EXT4="${WORK}/root.ext4"
BOOT_VFAT="${WORK}/boot.vfat"
dd if="$IMG" of="$BOOT_VFAT" bs=512 skip=4096 count=73728 status=none
dd if="$IMG" of="$ROOT_EXT4" bs=512 skip=77824 count=32768 status=none

# 2. Check /etc/shadow via debugfs (SHA-512 $6$ hash + lastchange=0 expired)
SHADOW="$(debugfs -R "cat /etc/shadow" "$ROOT_EXT4" 2>/dev/null)"
USER_LINE="$(printf "%s\n" "$SHADOW" | grep "^monarch:" || true)"
SHADOW_HASH="$(printf "%s" "$USER_LINE" | cut -d: -f2)"
SHADOW_LSTCHG="$(printf "%s" "$USER_LINE" | cut -d: -f3)"
if [ "${SHADOW_HASH#\$6\$}" != "$SHADOW_HASH" ] && [ "$SHADOW_LSTCHG" = "0" ]; then
  ok "/etc/shadow has SHA-512 hash and lastchange=0 (expired at first login)"
else
  fail "unexpected /etc/shadow line: ${USER_LINE}"
fi

# 3. Check root is locked in /etc/shadow
if printf "%s\n" "$SHADOW" | grep -Eq "^root:!:"; then
  ok "root password is locked in /etc/shadow"
else
  fail "root not locked in /etc/shadow"
fi

# 4. Check 50-monarchy-firstboot.conf and PermitRootLogin no
FB_CONF="$(debugfs -R "cat /etc/ssh/sshd_config.d/50-monarchy-firstboot.conf" "$ROOT_EXT4" 2>/dev/null)"
if printf "%s\n" "$FB_CONF" | grep -qx "PasswordAuthentication yes" && printf "%s\n" "$FB_CONF" | grep -qx "PermitRootLogin no"; then
  ok "50-monarchy-firstboot.conf enables password auth and keeps PermitRootLogin no"
else
  fail "50-monarchy-firstboot.conf missing expected directives"
fi

# 5. Check firewall allows TCP 22
FW_CONF="$(debugfs -R "cat /etc/monarchy/firewall.conf" "$ROOT_EXT4" 2>/dev/null)"
if printf '%s\n' "$FW_CONF" | grep -qx 'ALLOW_TCP_PORTS="22"'; then
  ok "firewall.conf allows TCP 22 for first-boot SSH profile"
else
  fail "firewall.conf does not allow TCP 22"
fi

# 6. Check /etc/pam.d/sshd uses relocated pam_unix.so
PAM_CONF="$(debugfs -R "cat /etc/pam.d/sshd" "$ROOT_EXT4" 2>/dev/null)"
if printf "%s\n" "$PAM_CONF" | grep -q "/opt/monarchy/openssh/lib/security/pam_unix.so"; then
  ok "/etc/pam.d/sshd references relocated pam_unix.so"
else
  fail "/etc/pam.d/sshd missing relocated pam_unix.so"
fi

# 7. Check dual-kernel extlinux.conf defaults to monarchy-rt (6.18 RT+Display) and includes monarchy-display fallback
EXTLINUX_OUT="$(mtype -i "$BOOT_VFAT" ::/extlinux/extlinux.conf 2>/dev/null)"
if printf "%s\n" "$EXTLINUX_OUT" | grep -qx "default monarchy-rt" && printf "%s\n" "$EXTLINUX_OUT" | grep -q "label monarchy-display"; then
  ok "dual-kernel extlinux.conf defaults to monarchy-rt (6.18 RT+Display) and includes monarchy-display fallback"
else
  fail "dual-kernel extlinux.conf missing expected default or fallback entry"
fi

echo "sd-image-ssh-test: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" -eq 0 ]
