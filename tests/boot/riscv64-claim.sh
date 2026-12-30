#!/usr/bin/env bash
# tests/boot/riscv64-claim.sh -- End-to-end RISC-V boot proof of the Monarchy config-judge claim.
# Builds the riscv64 SD image with all 11 static riscv64 Exsecutor judges, proves
# build-time extlinux.conf rejection, boots the image in qemu-system-riscv64 -M virt
# on Linux 6.18 PREEMPT_RT, and proves good-config apply + bad-config rejection +
# fail-closed LKG/default-deny enforcement at runtime.
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail
export PATH="$PATH:/sbin:/usr/sbin"

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="${MONARCHY_BOOT_WORK:-/tmp/monarchy-judges/riscv64-boot}"
LOG_OUT="${MONARCHY_BOOT_LOG:-${WORK}/riscv64-claim.serial.log}"
KERNEL="${MONARCHY_RISCV_KERNEL:-}"
QEMU_BIN="${QEMU_RISCV64:-}"

mkdir -p "$WORK"

# Locate qemu-system-riscv64
if [ -z "$QEMU_BIN" ]; then
  QEMU_BIN="$(command -v qemu-system-riscv64 2>/dev/null || find /nix/store -maxdepth 3 -name qemu-system-riscv64 2>/dev/null | head -n 1 || true)"
fi
[ -x "$QEMU_BIN" ] || { echo "riscv64-claim.sh: qemu-system-riscv64 not found" >&2; exit 1; }

# Locate kernel Image (copy to WORK, never modify source)
if [ -z "$KERNEL" ]; then
  for cand in \
    "/tmp/monarchy-periph/kbuild-6.18-rt-display/arch/riscv/boot/Image" \
    "/tmp/monarchy-judges/Image-6.18-rt" \
    "/tmp/monarchy-riscv-work/kbuild-6.18-rt-virt/arch/riscv/boot/Image" \
    "/tmp/monarchy-periph/kbuild-6.18-rt-periph/arch/riscv/boot/Image"; do
    if [ -r "$cand" ]; then KERNEL="$cand"; break; fi
  done
fi
[ -r "$KERNEL" ] || { echo "riscv64-claim.sh: riscv64 kernel Image not found (set MONARCHY_RISCV_KERNEL)" >&2; exit 1; }
cp "$KERNEL" "$WORK/Image"

echo '== 1. Building x86-64 (host) and static riscv64 (target) judges =='
for d in tools/monarchy-confcheck tools/monarchy-fwcheck tools/monarchy-judges; do
  make -C "$REPO_ROOT/$d" build-from-c >/dev/null
done
if [ -z "${MONARCHY_TEST_IMAGE:-}" ]; then
  for d in tools/monarchy-confcheck tools/monarchy-fwcheck tools/monarchy-judges; do
    make -C "$REPO_ROOT/$d" build-from-c riscv64 >/dev/null
  done
fi

echo '== 2. Proving build-time extlinux.conf cmdline rejection =='
cat > "$WORK/bad-extlinux.conf" <<'EOF'
label monarchy-rt
    kernel /Image
    append console=ttyS0,115200n8 root=LABEL=MONARCHY_ROOT mitigations=off
EOF
if "$REPO_ROOT/image/monarchy-sd-image.sh" --minimal-rootfs --kernel "$WORK/Image" --extlinux "$WORK/bad-extlinux.conf" --output "$WORK/bad.img" >"$WORK/bad-extlinux.log" 2>&1; then
  echo "[FAIL] monarchy-sd-image.sh accepted mitigations=off in extlinux.conf!" >&2
  exit 1
else
  echo "[PASS] Build-time cmdline judge refused mitigations=off: $(grep -m1 monarchy-cmdlinecheck "$WORK/bad-extlinux.log")"
fi

echo '== 3. Building good riscv64 SD image with all 11 judges =='
PKG_DIR="${MONARCHY_RISCV_PKGS:-}"
if [ -z "$PKG_DIR" ]; then
  mkdir -p "$WORK/pkgs"
  for p in /tmp/monarchy-riscv-work/virt-618/pkgs/busybox-*.txz /tmp/monarchy-periph/txz/nftables-*.txz; do
    [ -f "$p" ] && cp "$p" "$WORK/pkgs/"
  done
  PKG_DIR="$WORK/pkgs"
fi
IMG="$WORK/monarchy-riscv64-claim.img"
if [ -n "${MONARCHY_TEST_IMAGE:-}" ]; then
  [ -r "$MONARCHY_TEST_IMAGE" ] || { echo "riscv64-claim.sh: MONARCHY_TEST_IMAGE not readable: $MONARCHY_TEST_IMAGE" >&2; exit 1; }
  echo "== Using prebuilt image: $MONARCHY_TEST_IMAGE =="
  cp "$MONARCHY_TEST_IMAGE" "$IMG"
else
  "$REPO_ROOT/image/monarchy-sd-image.sh" --minimal-rootfs --kernel "$WORK/Image" --packages "$PKG_DIR" --root-mb 96 --output "$IMG" >"$WORK/sd-build.log" 2>&1
fi

# Inject in-VM claim verification script into /etc/rc.d/rc.local using debugfs (rootless!)
cat > "$WORK/claim-rc.local" <<'EOF'
#!/bin/sh
# In-VM proof of MonarchyOS config-judge claim on real Linux 6.18 PREEMPT_RT riscv64
set -u
PASS=0
FAIL=0
ok()  { echo "[CLAIM-PASS] $1"; PASS=$((PASS + 1)); }
bad() { echo "[CLAIM-FAIL] $1"; FAIL=$((FAIL + 1)); }

echo "=== MONARCHY RISCV64 CLAIM BOOT TEST START ==="
echo "KERNEL: $(uname -a)"
case "$(uname -a)" in *riscv64*) ok "Running on riscv64 kernel" ;; *) bad "Not riscv64" ;; esac
case "$(uname -v)" in *PREEMPT_RT*) ok "PREEMPT_RT kernel active" ;; *) bad "Not PREEMPT_RT" ;; esac

# Real nftables is mandatory for the claim proof (no mock wrapper).
if command -v nft >/dev/null 2>&1 && nft --version; then
  ok "Real nftables binary present and functional ($(nft --version))"
else
  bad "Real nftables binary missing or unusable"
fi

# --- Phase 1: Good configs applied & LKG saved ---
if [ -f /var/lib/monarchy/lkg/99-monarchy-security.conf ] && [ "$(cat /proc/sys/kernel/kptr_restrict)" = "2" ] && [ "$(cat /proc/sys/kernel/randomize_va_space)" = "2" ]; then
  ok "Phase 1: rc.sysctl-monarchy applied good baseline (kptr_restrict=2, randomize_va_space=2) and saved LKG"
else
  bad "Phase 1: rc.sysctl-monarchy did not apply baseline or save LKG"
fi

if [ -f /var/lib/monarchy/lkg/rtaudio.conf ] && [ "$(cat /proc/sys/kernel/sched_rt_runtime_us)" = "950000" ]; then
  ok "Phase 1: rc.rtaudio applied good config (sched_rt_runtime_us=950000) and saved LKG"
else
  bad "Phase 1: rc.rtaudio did not apply or save LKG (sched_rt_runtime_us=$(cat /proc/sys/kernel/sched_rt_runtime_us 2>/dev/null || echo ?))"
fi

if /etc/rc.d/rc.firewall start && [ -f /var/lib/monarchy/lkg/firewall.conf ] && nft list table inet monarchy | grep -q 'policy drop'; then
  ok "Phase 1: real nftables rc.firewall judged and loaded inet monarchy (policy drop) and saved LKG"
else
  bad "Phase 1: rc.firewall failed on good firewall.conf"
fi

if /etc/rc.d/rc.sshd-monarchy check && [ -f /var/lib/monarchy/lkg/sshd-99-monarchy.conf ]; then
  ok "Phase 1: rc.sshd-monarchy judged 99-monarchy.conf + 50-monarchy-firstboot.conf and saved LKG"
else
  bad "Phase 1: rc.sshd-monarchy failed on good drop-ins"
fi

# --- Phase 2: Inject poisoned configs & prove fail-closed LKG / default-deny ---
printf "kernel.kptr_restrict = 0\nkernel.randomize_va_space = 0\n" > /etc/sysctl.d/99-monarchy-security.conf
if /etc/rc.d/rc.sysctl-monarchy start; then
  bad "Phase 2: rc.sysctl-monarchy should have exited non-zero on poisoned sysctl"
else
  if [ "$(cat /proc/sys/kernel/kptr_restrict)" = "2" ] && [ "$(cat /proc/sys/kernel/randomize_va_space)" = "2" ]; then
    ok "Phase 2: poisoned sysctl rejected; kptr_restrict=2 & randomize_va_space=2 stayed in force (LKG)"
  else
    bad "Phase 2: poisoned sysctl weakened running kernel values!"
  fi
fi

printf "RTAUDIO_SCHED_RT_RUNTIME_US=\"-1\"\n" > /etc/monarchy/rtaudio.conf
if /etc/rc.d/rc.rtaudio start; then
  bad "Phase 2: rc.rtaudio should have rejected sched_rt_runtime_us=-1"
else
  if [ "$(cat /proc/sys/kernel/sched_rt_runtime_us)" = "950000" ]; then
    ok "Phase 2: poisoned rtaudio.conf (-1) rejected; sched_rt_runtime_us=950000 stayed in force (LKG)"
  else
    bad "Phase 2: sched_rt_runtime_us was modified!"
  fi
fi

printf "PermitRootLogin yes\n" > /etc/ssh/sshd_config.d/99-monarchy.conf
if /etc/rc.d/rc.sshd-monarchy check && grep -q '^PermitRootLogin no$' /etc/ssh/sshd_config.d/99-monarchy.conf; then
  ok "Phase 2: poisoned sshd drop-in (PermitRootLogin yes) rejected and reverted to LKG (PermitRootLogin no)"
else
  bad "Phase 2: rc.sshd-monarchy did not revert poisoned drop-in to LKG"
fi

rm -f /var/lib/monarchy/lkg/sshd-99-monarchy.conf /usr/share/monarchy/defaults/99-monarchy.conf
printf "PermitRootLogin yes\n" > /etc/ssh/sshd_config.d/99-monarchy.conf
if /etc/rc.d/rc.sshd-monarchy check; then
  bad "Phase 2: rc.sshd-monarchy should refuse sshd start when no LKG/default exists"
else
  ok "Phase 2: rc.sshd-monarchy refused sshd start with poisoned drop-in and no LKG/default (fail closed)"
fi

printf "ALLOW_TCP_PORTS=\"22; nft flush ruleset\"\n" > /etc/monarchy/firewall.conf
if /etc/rc.d/rc.firewall start; then
  bad "Phase 2: rc.firewall should exit non-zero on poisoned firewall.conf"
else
  if nft list table inet monarchy | grep -q 'policy drop'; then
    ok "Phase 2: poisoned firewall.conf rejected; real nftables inet monarchy (policy drop) stayed in force"
  else
    bad "Phase 2: real nftables default-deny ruleset missing!"
  fi
fi

# Prove missing nft fails closed: writes /run/monarchy-firewall.failed and rc.inet1 refuses external interfaces
mv /usr/bin/nft /usr/bin/nft.hidden
mv /opt/monarchy/nftables/bin/nft /opt/monarchy/nftables/bin/nft.hidden 2>/dev/null || true
rm -f /run/monarchy-firewall.failed
if /etc/rc.d/rc.firewall start; then
  bad "Phase 2: rc.firewall should fail when nft is missing"
else
  if [ -f /run/monarchy-firewall.failed ]; then
    ip link set eth0 down 2>/dev/null || true
    if /etc/rc.d/rc.inet1 start; then
      bad "Phase 2: rc.inet1 should refuse external interfaces when nft is missing"
    else
      ok "Phase 2: missing nft wrote /run/monarchy-firewall.failed and rc.inet1 kept external interfaces down (fail closed)"
    fi
  else
    bad "Phase 2: missing nft did not write /run/monarchy-firewall.failed"
  fi
fi
mv /opt/monarchy/nftables/bin/nft.hidden /opt/monarchy/nftables/bin/nft 2>/dev/null || true
mv /usr/bin/nft.hidden /usr/bin/nft

rm -f /var/lib/monarchy/lkg/demod.conf /usr/share/monarchy/defaults/demod.conf
printf "DEMOD_RT_CPUS=\"2-3\"\nDEMOD_RT_CORE=\"4\"\n" > /etc/monarchy/demod.conf
if monarchy-demodcheck < /etc/monarchy/demod.conf; then
  bad "Phase 2: monarchy-demodcheck accepted DEMOD_RT_CORE=4 outside 2-3"
else
  ok "Phase 2: MD-20 monarchy-demodcheck rejected DEMOD_RT_CORE=4 outside DEMOD_RT_CPUS=2-3"
fi

echo "=== MONARCHY RISCV64 CLAIM BOOT TEST SUMMARY: PASS=$PASS FAIL=$FAIL ==="
if [ "$FAIL" -eq 0 ]; then echo "=== MONARCHY RISCV64 CLAIM BOOT TEST: ALL PASSED ==="; fi
sync
poweroff -f
EOF

# Extract the rootfs partition (by GPT name "root"), inject claim-rc.local into
# /etc/rc.d/rc.local via debugfs, write back. Supports 2- and 4-partition layouts.
ROOT_LINE="$(sfdisk -d "$IMG" | grep 'name="root"')"
ROOT_OFF="$(printf '%s\n' "$ROOT_LINE" | sed -E 's/.*start=[[:space:]]*([0-9]+).*/\1/')"
ROOT_SZ="$(printf '%s\n' "$ROOT_LINE" | sed -E 's/.*size=[[:space:]]*([0-9]+).*/\1/')"
ROOT_UUID="$(printf '%s\n' "$ROOT_LINE" | grep -oE 'uuid=[0-9A-Fa-f-]+' | cut -d= -f2)"
[ -n "$ROOT_OFF" ] && [ -n "$ROOT_SZ" ] || { echo "riscv64-claim.sh: root partition not found in $IMG" >&2; exit 1; }
ROOT_ARG="root=/dev/vda2"
if [ -n "$ROOT_UUID" ]; then ROOT_ARG="root=PARTUUID=$ROOT_UUID"; fi
dd if="$IMG" of="$WORK/root.ext4" bs=512 skip="$ROOT_OFF" count="$ROOT_SZ" status=none
debugfs -w "$WORK/root.ext4" -R "rm /etc/rc.d/rc.local" >/dev/null 2>&1 || true
debugfs -w "$WORK/root.ext4" -R "write $WORK/claim-rc.local /etc/rc.d/rc.local" >/dev/null 2>&1
debugfs -w "$WORK/root.ext4" -R "set_inode_field /etc/rc.d/rc.local mode 0100755" >/dev/null 2>&1
dd if="$WORK/root.ext4" of="$IMG" bs=512 seek="$ROOT_OFF" count="$ROOT_SZ" conv=notrunc status=none

echo '== 4. Booting riscv64 PREEMPT_RT VM in QEMU (-M virt, 4 vCPUs) =='
timeout 120 "$QEMU_BIN" \
  -M virt -smp 4 -m 1G -nographic -no-reboot \
  -kernel "$WORK/Image" \
  -drive "file=$IMG,format=raw,id=hd0,if=none" \
  -device virtio-blk-device,drive=hd0 \
  -netdev user,id=net0 \
  -device virtio-net-device,netdev=net0 \
  -append "console=ttyS0,115200n8 earlycon=sbi $ROOT_ARG rootwait rw isolcpus=domain,managed_irq,2,3 nohz_full=2,3 rcu_nocbs=2,3 rcu_nocb_poll irqaffinity=0,1 skew_tick=1 nowatchdog" \
  > "$LOG_OUT" 2>&1 || true

echo "== 5. Serial log verification ($LOG_OUT) =="
grep -E "CLAIM-PASS|CLAIM-FAIL|REJECTED|FALLBACK|SUMMARY|ALL PASSED" "$LOG_OUT" || true
if grep -q "=== MONARCHY RISCV64 CLAIM BOOT TEST: ALL PASSED ===" "$LOG_OUT"; then
  echo "PASS: RISC-V 64-bit boot proof succeeded! Full log: $LOG_OUT"
  exit 0
else
  echo "FAIL: RISC-V boot proof did not reach ALL PASSED. Tail of $LOG_OUT:" >&2
  tail -n 40 "$LOG_OUT" >&2
  exit 1
fi
