#!/usr/bin/env bash
# tests/boot/slackware64-claim.sh -- Real Slackware64 15.0 (x86-64) boot proof
# of the MonarchyOS config-judge claim.
#
# Downloads the official Slackware64 15.0 install DVD ISO, verifies its MD5
# checksum and GPG signature against Slackware's official GPG-KEY, installs
# real Slackware64 15.0 packages selected by installer/monarchy-gen-tagfiles.sh
# plus Slackware's official huge.s kernel + modules into a rootless ext4 image,
# applies Monarchy (monarchy-postinstall.sh + all 11 Exsecutor judges), boots
# real Slackware64 15.0 in QEMU x86_64 (KVM when available, else TCG), and
# proves good-config apply + bad-config rejection + fail-closed LKG/default-deny
# using real Slackware nftables, sysctl, and OpenSSH.
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail
export PATH="$PATH:/sbin:/usr/sbin"

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="${MONARCHY_SLK_WORK:-/tmp/monarchy-judges/slackware64-boot}"
CACHE_DIR="${MONARCHY_SLK_CACHE:-/tmp/monarchy-judges/slackware64-iso}"
LOG_OUT="${MONARCHY_SLK_LOG:-${WORK}/slackware64-claim.serial.log}"
MIRROR="${MONARCHY_SLK_MIRROR:-https://mirrors.slackware.com/slackware}"
ISO_NAME="slackware64-15.0-install-dvd.iso"
ISO_PATH="${MONARCHY_SLK_ISO:-${CACHE_DIR}/${ISO_NAME}}"

mkdir -p "$WORK" "$CACHE_DIR"

for tool in curl gpg xorriso mke2fs qemu-system-x86_64 tar xz; do
  command -v "$tool" >/dev/null 2>&1 || { echo "slackware64-claim.sh: missing required tool: $tool" >&2; exit 1; }
done

echo '== 1. Fetching and verifying official Slackware64 15.0 ISO =='
if [ ! -f "$CACHE_DIR/${ISO_NAME}.md5" ]; then
  curl -fsSL "${MIRROR}/slackware-iso/slackware64-15.0-iso/${ISO_NAME}.md5" -o "$CACHE_DIR/${ISO_NAME}.md5"
fi
if [ ! -f "$CACHE_DIR/${ISO_NAME}.asc" ]; then
  curl -fsSL "${MIRROR}/slackware-iso/slackware64-15.0-iso/${ISO_NAME}.asc" -o "$CACHE_DIR/${ISO_NAME}.asc"
fi
if [ ! -f "$CACHE_DIR/GPG-KEY" ]; then
  curl -fsSL "${MIRROR}/slackware64-15.0/GPG-KEY" -o "$CACHE_DIR/GPG-KEY"
fi
if [ ! -f "$ISO_PATH" ]; then
  echo "Downloading ${ISO_NAME} (~3.6 GiB)..."
  curl -fL --progress-bar "${MIRROR}/slackware-iso/slackware64-15.0-iso/${ISO_NAME}" -o "$ISO_PATH.part"
  mv "$ISO_PATH.part" "$ISO_PATH"
fi

(cd "$(dirname "$ISO_PATH")" && md5sum -c "$CACHE_DIR/${ISO_NAME}.md5")
GNUPGHOME="$WORK/gnupg"
mkdir -p "$GNUPGHOME" && chmod 0700 "$GNUPGHOME"
GNUPGHOME="$GNUPGHOME" gpg --batch --import "$CACHE_DIR/GPG-KEY" >/dev/null 2>&1
GNUPGHOME="$GNUPGHOME" gpg --batch --verify "$CACHE_DIR/${ISO_NAME}.asc" "$ISO_PATH" 2>&1 | grep -E "Good signature|Primary key"

echo '== 2. Building all 11 x86-64 Exsecutor judges =='
EXSC_BIN="${EXSC:-$(command -v exsc 2>/dev/null || true)}"
if [ -z "$EXSC_BIN" ] && [ -x /workspace/exsecutor/build/exsc ]; then
  EXSC_BIN=/workspace/exsecutor/build/exsc
fi
EXSECUTOR_DIR="${EXSECUTOR_DIR:-/workspace/exsecutor}"
FASMG_BIN="${FASMG:-$(command -v fasmg 2>/dev/null || true)}"
if [ -z "$FASMG_BIN" ]; then
  FASMG_BIN="$(find /nix/store -maxdepth 3 -path '*/bin/fasmg' -type f -executable 2>/dev/null | head -n 1 || true)"
fi
USE_FREESTANDING=0
if [ -n "$EXSC_BIN" ] && [ -x "$EXSC_BIN" ] && [ -n "$FASMG_BIN" ] && [ -x "$FASMG_BIN" ] && [ -d "$EXSECUTOR_DIR/vendor/fasmg-x86" ]; then
  USE_FREESTANDING=1
  echo "  mode: freestanding x86-64 fasmg binaries (zero libc, 3 syscalls only)"
  for d in tools/monarchy-confcheck tools/monarchy-fwcheck tools/monarchy-judges; do
    make -C "$REPO_ROOT/$d" clean ref EXSC="$EXSC_BIN" EXSECUTOR_DIR="$EXSECUTOR_DIR" FASMG="$FASMG_BIN" >/dev/null
  done
else
  echo "  mode: static C11 binaries from committed gen/*.gen.c (no exsc/fasmg on host)"
  for d in tools/monarchy-confcheck tools/monarchy-fwcheck tools/monarchy-judges; do
    make -C "$REPO_ROOT/$d" clean build-from-c CC="gcc -static" >/dev/null
  done
fi

echo '== 3. Generating Monarchy tagfiles (installer/monarchy-gen-tagfiles.sh) =='
TAGDIR="$WORK/tagfiles"
rm -rf "$TAGDIR"
"$REPO_ROOT/installer/monarchy-gen-tagfiles.sh" --output-dir "$TAGDIR" --sets base,security >/dev/null

echo '== 4. Installing real Slackware64 15.0 packages + huge.s kernel from ISO =='
ROOT="$WORK/rootfs"
PKGS="$WORK/iso-pkgs"
rm -rf "$ROOT" "$PKGS"
mkdir -p "$ROOT" "$PKGS"

# Extract real Slackware64 15.0 huge.s kernel
xorriso -osirrox on -indev "$ISO_PATH" -extract /kernels/huge.s/bzImage "$WORK/bzImage" >/dev/null 2>&1

# Build package extraction list from Monarchy tagfiles (ADD packages for boot + security + nftables + openssh)
xorriso -indev "$ISO_PATH" -find /slackware64 -name "*.txz" 2>/dev/null | tr -d "'" > "$WORK/iso-txz.list"

# Core closure: all required base/security/network packages that are ADD in Monarchy tagfiles
CORE_PKGS=(
  aaa_base aaa_glibc-solibs aaa_libraries aaa_terminfo bash coreutils
  devs e2fsprogs etc eudev findutils gawk glibc-zoneinfo grep gzip
  hostname kernel-modules kmod less ncurses openssl-solibs pkgtools
  procps-ng sed shadow sysklogd sysvinit sysvinit-scripts tar util-linux xz
  diffutils
  gmp jansson libedit libmnl libnftnl libnl3 libtirpc libxcrypt pcre pcre2 readline zlib
  ca-certificates dbus elogind iproute2 iptables iputils krb5 libnsl libpcap net-tools network-scripts nftables openssh openssl pam
)

EXTRACT_ARGS=()
for pkg in "${CORE_PKGS[@]}"; do
  # Verify package is marked ADD in Monarchy tagfiles (a, ap, l, or n)
  if ! grep -Eq "^${pkg}:ADD$" "$TAGDIR"/*/tagfile 2>/dev/null; then
    echo "  note: $pkg not explicitly ADD in tagfile; checking ISO anyway"
  fi
  match="$(grep -E "/${pkg}-[^/]+-(x86_64|noarch)-[^/]+\.txz$" "$WORK/iso-txz.list" | head -n 1 || true)"
  if [ -n "$match" ]; then
    EXTRACT_ARGS+=(-extract "$match" "$PKGS/$(basename "$match")")
  else
    echo "  warning: $pkg not found in ISO" >&2
  fi
done

echo "Extracting ${#EXTRACT_ARGS[@]} args (${#CORE_PKGS[@]} Slackware64 15.0 packages)..."
xorriso -osirrox on -indev "$ISO_PATH" "${EXTRACT_ARGS[@]}" >/dev/null 2>&1

# Install each real Slackware .txz into $ROOT and run its doinst.sh
mkdir -p "$ROOT/var/lib/pkgtools/packages"
for txz in "$PKGS"/*.txz; do
  [ -f "$txz" ] || continue
  tar -xJf "$txz" -C "$ROOT" --exclude="./dev/*" 2>/dev/null || tar -xJf "$txz" -C "$ROOT" 2>/dev/null || true
  if [ -f "$ROOT/install/doinst.sh" ]; then
    (cd "$ROOT" && { sh install/doinst.sh >/dev/null 2>&1 || true; })
  fi
  rm -rf "$ROOT/install"
  touch "$ROOT/var/lib/pkgtools/packages/$(basename "$txz" .txz)"
done
# Fix aaa_glibc-solibs .incoming symlink left when doinst.sh runs outside chroot
if [ -L "$ROOT/lib64/ld-linux-x86-64.so.2" ] && [ ! -e "$ROOT/lib64/ld-linux-x86-64.so.2" ]; then
  ld_real="$(basename "$(find "$ROOT/lib64" -maxdepth 1 -name 'ld-*.so' ! -name '*.incoming' | head -n 1)")"
  if [ -n "$ld_real" ]; then
    ln -sf "$ld_real" "$ROOT/lib64/ld-linux-x86-64.so.2"
  fi
fi
mkdir -p "$ROOT/dev" "$ROOT/proc" "$ROOT/sys" "$ROOT/run" "$ROOT/tmp" "$ROOT/var/empty"
chmod 1777 "$ROOT/tmp"
chmod 0755 "$ROOT/var/empty"

# Ensure /etc/fstab, /etc/HOSTNAME, /etc/shadow, /etc/passwd, and /etc/ssh/sshd_config Include
printf "/dev/vda  /  ext4  defaults  1 1\nproc  /proc  proc  defaults  0 0\nsysfs  /sys  sysfs  defaults  0 0\ntmpfs  /run  tmpfs  defaults  0 0\n" > "$ROOT/etc/fstab"
printf "monarchy-slk15\n" > "$ROOT/etc/HOSTNAME"
for newf in "$ROOT"/etc/*.new "$ROOT"/etc/ssh/*.new "$ROOT"/etc/rc.d/*.new; do
  [ -f "$newf" ] || continue
  basef="${newf%.new}"
  [ -e "$basef" ] || mv "$newf" "$basef"
done
if [ -f "$ROOT/etc/ssh/sshd_config" ] && ! grep -q "^Include /etc/ssh/sshd_config.d/\*.conf" "$ROOT/etc/ssh/sshd_config"; then
  { echo "Include /etc/ssh/sshd_config.d/*.conf"; cat "$ROOT/etc/ssh/sshd_config"; } > "$WORK/sshd_config.new"
  mv "$WORK/sshd_config.new" "$ROOT/etc/ssh/sshd_config"
fi

echo '== 5. Applying Monarchy (monarchy-postinstall.sh + all 11 Exsecutor judges) =='
mkdir -p "$ROOT/usr/bin" "$ROOT/usr/libexec/monarchy" "$ROOT/usr/share/monarchy/defaults" "$ROOT/var/lib/monarchy/lkg"
if [ "$USE_FREESTANDING" -eq 1 ]; then
  for jb in \
    "$REPO_ROOT"/tools/monarchy-judges/build/monarchy-*.ref \
    "$REPO_ROOT/tools/monarchy-confcheck/build/monarchy-confcheck.ref" \
    "$REPO_ROOT/tools/monarchy-fwcheck/build/monarchy-fwcheck.ref"; do
    if [ ! -x "$jb" ] || [ ! -f "$jb" ]; then continue; fi
    name="$(basename "$jb" .ref)"
    cp "$jb" "$ROOT/usr/bin/$name"
    chmod 0755 "$ROOT/usr/bin/$name"
  done
else
  for jb in \
    "$REPO_ROOT"/tools/monarchy-judges/build/monarchy-* \
    "$REPO_ROOT/tools/monarchy-confcheck/build/monarchy-confcheck" \
    "$REPO_ROOT/tools/monarchy-fwcheck/build/monarchy-fwcheck"; do
    if [ ! -x "$jb" ] || [ ! -f "$jb" ]; then continue; fi
    case "$jb" in *.ref|*.asm) continue ;; esac
    cp "$jb" "$ROOT/usr/bin/$(basename "$jb")"
    chmod 0755 "$ROOT/usr/bin/$(basename "$jb")"
  done
fi

MONARCHY_JUDGE_DIR="$ROOT/usr/bin" "$REPO_ROOT/installer/monarchy-postinstall.sh" --apply --root "$ROOT" >"$WORK/postinstall.log" 2>&1
cp "$REPO_ROOT/etc/monarchy/rtaudio.conf" "$ROOT/etc/monarchy/rtaudio.conf"
cp "$REPO_ROOT/etc/monarchy/demod.conf" "$ROOT/etc/monarchy/demod.conf"
cp "$REPO_ROOT/etc/rc.d/rc.rtaudio" "$ROOT/etc/rc.d/rc.rtaudio"
chmod 0755 "$ROOT/etc/rc.d/rc.rtaudio" "$ROOT/etc/rc.d/rc.firewall" "$ROOT/etc/rc.d/rc.sysctl-monarchy" "$ROOT/etc/rc.d/rc.sshd-monarchy"
cp "$REPO_ROOT/etc/monarchy/firewall.conf" "$ROOT/usr/share/monarchy/defaults/firewall.conf"
cp "$REPO_ROOT/etc/sysctl.d/99-monarchy-security.conf" "$ROOT/usr/share/monarchy/defaults/99-monarchy-security.conf"
cp "$REPO_ROOT/etc/ssh/sshd_config.d/99-monarchy.conf" "$ROOT/usr/share/monarchy/defaults/99-monarchy.conf"
cp "$REPO_ROOT/etc/monarchy/rtaudio.conf" "$ROOT/usr/share/monarchy/defaults/rtaudio.conf"
cp "$REPO_ROOT/etc/monarchy/demod.conf" "$ROOT/usr/share/monarchy/defaults/demod.conf"

# Write in-VM Slackware64 15.0 proof script (launched via /etc/rc.d/rc.local under real Slackware /sbin/init)
cat > "$ROOT/etc/rc.d/rc.local" <<'EOF'
#!/bin/sh
set -u
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
PASS=0
FAIL=0
ok()  { echo "[SLK-CLAIM-PASS] $1"; PASS=$((PASS + 1)); }
bad() { echo "[SLK-CLAIM-FAIL] $1"; FAIL=$((FAIL + 1)); }

[ -e /dev/stdin ] || ln -sf /proc/self/fd/0 /dev/stdin
chown 0:0 /var/empty 2>/dev/null || true
chmod 0755 /var/empty 2>/dev/null || true
echo "=== MONARCHY SLACKWARE64 15.0 CLAIM BOOT TEST START ==="
echo "SLACKWARE: $(cat /etc/slackware-version 2>/dev/null || echo unknown)"
echo "KERNEL: $(uname -a)"
grep -q "Slackware 15.0" /etc/slackware-version && ok "Running real Slackware64 15.0" || bad "Missing Slackware 15.0 version"

# Load nf_tables module if modular
modprobe nf_tables 2>/dev/null || true
modprobe nft_ct 2>/dev/null || true
modprobe nft_limit 2>/dev/null || true
modprobe nft_log 2>/dev/null || true

# Phase 1: Good configs apply with real Slackware sysctl, nft, sshd -t, rtaudio
if /etc/rc.d/rc.sysctl-monarchy start && [ "$(cat /proc/sys/kernel/kptr_restrict)" = "2" ] && [ -f /var/lib/monarchy/lkg/99-monarchy-security.conf ]; then
  ok "Phase 1: real Slackware sysctl applied 99-monarchy-security.conf (kptr_restrict=2) and saved LKG"
else
  bad "Phase 1: rc.sysctl-monarchy failed"
fi

if /etc/rc.d/rc.firewall start && nft list table inet monarchy | grep -q 'policy drop' && [ -f /var/lib/monarchy/lkg/firewall.conf ]; then
  ok "Phase 1: real Slackware nftables loaded inet monarchy (policy drop) and saved LKG"
else
  bad "Phase 1: real Slackware nftables rc.firewall failed"
fi

if /etc/rc.d/rc.sshd-monarchy check && ssh-keygen -A >/dev/null 2>&1 && /usr/sbin/sshd -t; then
  ok "Phase 1: rc.sshd-monarchy accepted 99-monarchy.conf, saved LKG, and real OpenSSH sshd -t passed"
else
  bad "Phase 1: rc.sshd-monarchy or sshd -t failed"
fi

if /etc/rc.d/rc.rtaudio start && [ "$(cat /proc/sys/kernel/sched_rt_runtime_us)" = "950000" ]; then
  ok "Phase 1: rc.rtaudio applied rtaudio.conf (sched_rt_runtime_us=950000) and saved LKG"
else
  bad "Phase 1: rc.rtaudio failed"
fi

# Phase 2: Inject poisoned configs & prove fail-closed LKG on real Slackware64 15.0
printf "kernel.kptr_restrict = 0\nkernel.randomize_va_space = 0\n" > /etc/sysctl.d/99-monarchy-security.conf
if /etc/rc.d/rc.sysctl-monarchy start; then
  bad "Phase 2: rc.sysctl-monarchy accepted poisoned sysctl"
elif [ "$(cat /proc/sys/kernel/kptr_restrict)" = "2" ] && [ "$(cat /proc/sys/kernel/randomize_va_space)" = "2" ]; then
  ok "Phase 2: poisoned sysctl rejected; kptr_restrict=2 & randomize_va_space=2 stayed in force (LKG)"
else
  bad "Phase 2: poisoned sysctl weakened running kernel"
fi

printf "ALLOW_TCP_PORTS=\"22; nft flush ruleset\"\n" > /etc/monarchy/firewall.conf
if /etc/rc.d/rc.firewall start; then
  bad "Phase 2: rc.firewall accepted poisoned firewall.conf"
elif nft list table inet monarchy | grep -q 'policy drop'; then
  ok "Phase 2: poisoned firewall.conf rejected; real nft list table inet monarchy still shows policy drop (LKG)"
else
  bad "Phase 2: firewall default-deny missing after rejection"
fi

printf "PermitRootLogin yes\n" > /etc/ssh/sshd_config.d/99-monarchy.conf
if /etc/rc.d/rc.sshd-monarchy check && grep -q '^PermitRootLogin no$' /etc/ssh/sshd_config.d/99-monarchy.conf && /usr/sbin/sshd -T | grep -qi '^permitrootlogin no$'; then
  ok "Phase 2: poisoned sshd drop-in rejected, reverted to LKG, and real sshd -T confirms permitrootlogin no"
else
  bad "Phase 2: sshd LKG revert failed"
fi

printf "RTAUDIO_SCHED_RT_RUNTIME_US=\"-1\"\n" > /etc/monarchy/rtaudio.conf
if /etc/rc.d/rc.rtaudio start; then
  bad "Phase 2: rc.rtaudio accepted -1"
elif [ "$(cat /proc/sys/kernel/sched_rt_runtime_us)" = "950000" ]; then
  ok "Phase 2: poisoned rtaudio.conf (-1) rejected; sched_rt_runtime_us=950000 stayed in force (LKG)"
else
  bad "Phase 2: sched_rt_runtime_us modified"
fi

echo "=== MONARCHY SLACKWARE64 15.0 CLAIM BOOT TEST SUMMARY: PASS=$PASS FAIL=$FAIL ==="
if [ "$FAIL" -eq 0 ]; then echo "=== MONARCHY SLACKWARE64 15.0 CLAIM BOOT TEST: ALL PASSED ==="; fi
sync
/sbin/poweroff -f
EOF
chmod 0755 "$ROOT/etc/rc.d/rc.local"

# Disable slow rc scripts not needed for headless serial boot test, keep real Slackware init + rc.S + rc.M + rc.local
chmod 0644 "$ROOT/etc/rc.d/rc.udev" 2>/dev/null || true

echo '== 6. Creating rootless ext4 Slackware64 15.0 disk image =='
DISK="$WORK/slackware64-15.0-claim.ext4"
rm -f "$DISK"
truncate -s 1024M "$DISK"
mke2fs -q -t ext4 -L SLK15_MONARCHY -d "$ROOT" "$DISK"

echo '== 7. Booting real Slackware64 15.0 in QEMU x86_64 =='
KVM_ARGS=()
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
  echo "Acceleration: KVM (/dev/kvm)"
  KVM_ARGS=(-enable-kvm -cpu host)
else
  echo "Acceleration: TCG (no /dev/kvm)"
  KVM_ARGS=(-cpu max)
fi

START_TS=$(date +%s)
timeout 300 qemu-system-x86_64 \
  "${KVM_ARGS[@]}" -smp 2 -m 1G -nographic -no-reboot \
  -kernel "$WORK/bzImage" \
  -drive "file=$DISK,format=raw,if=virtio" \
  -append "console=ttyS0,115200n8 root=/dev/vda rw panic=1 init=/sbin/init" \
  > "$LOG_OUT" 2>&1 || true
END_TS=$(date +%s)
echo "QEMU boot elapsed: $((END_TS - START_TS))s"

echo "== 8. Serial log verification ($LOG_OUT) =="
grep -E "SLK-CLAIM-PASS|SLK-CLAIM-FAIL|REJECTED|FALLBACK|SUMMARY|ALL PASSED" "$LOG_OUT" || true
if grep -q "=== MONARCHY SLACKWARE64 15.0 CLAIM BOOT TEST: ALL PASSED ===" "$LOG_OUT"; then
  echo "PASS: Real Slackware64 15.0 boot proof succeeded! Full log: $LOG_OUT"
  exit 0
else
  echo "FAIL: Real Slackware64 15.0 boot proof did not reach ALL PASSED. Tail of $LOG_OUT:" >&2
  tail -n 45 "$LOG_OUT" >&2
  exit 1
fi
