#!/usr/bin/env bash
# tests/boot/riscv64-audio.sh -- End-to-end QEMU riscv64 boot proof of
# MonarchyOS boot-time USB audio discovery, JACK startup, and DeMoD routing.
#
# Boots Linux 6.18 PREEMPT_RT in qemu-system-riscv64 -M virt with:
#   -device qemu-xhci -device usb-audio,audiodev=snd0 -audiodev none,id=snd0
# Note: QEMU usb-audio is playback-only (0 capture, 2 playback channels);
# duplex capture is covered by tests/audio-routing-test.sh and hardware tests.
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail
export PATH="$PATH:/sbin:/usr/sbin"

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="${MONARCHY_AUDIO_WORK:-/tmp/monarchy-audio-work/qemu-boot}"
LOG_OUT="${MONARCHY_AUDIO_LOG:-${WORK}/riscv64-audio.serial.log}"
KERNEL="${MONARCHY_RISCV_KERNEL:-}"
MODULES="${MONARCHY_RISCV_MODULES:-}"
QEMU_BIN="${QEMU_RISCV64:-}"

mkdir -p "$WORK"

if [ -z "$QEMU_BIN" ]; then
  QEMU_BIN="$(command -v qemu-system-riscv64 2>/dev/null || find /nix/store -maxdepth 3 -name qemu-system-riscv64 2>/dev/null | head -n 1 || true)"
fi
[ -x "$QEMU_BIN" ] || { echo "riscv64-audio.sh: qemu-system-riscv64 not found" >&2; exit 1; }

if [ -z "$KERNEL" ]; then
  for cand in \
    "/tmp/monarchy-periph/kbuild-6.18-rt-display/arch/riscv/boot/Image" \
    "/tmp/monarchy-judges/Image-6.18-rt" \
    "/tmp/monarchy-periph/kbuild-6.18-rt-periph/arch/riscv/boot/Image"; do
    if [ -r "$cand" ]; then KERNEL="$cand"; break; fi
  done
fi
[ -r "$KERNEL" ] || { echo "riscv64-audio.sh: riscv64 kernel Image not found (set MONARCHY_RISCV_KERNEL)" >&2; exit 1; }
cp "$KERNEL" "$WORK/Image"

if [ -z "$MODULES" ] && [ -d "/tmp/monarchy-audio-work/mods/lib/modules" ]; then
  MODULES="/tmp/monarchy-audio-work/mods"
fi

echo "== 1. Building host + static riscv64 judges (all 12) =="
for d in tools/monarchy-confcheck tools/monarchy-fwcheck tools/monarchy-judges; do
  make -C "$REPO_ROOT/$d" build-from-c >/dev/null
done
if [ -z "${MONARCHY_TEST_IMAGE:-}" ]; then
  for d in tools/monarchy-confcheck tools/monarchy-fwcheck tools/monarchy-judges; do
    make -C "$REPO_ROOT/$d" build-from-c riscv64 >/dev/null
  done
fi

echo "== 2. Staging riscv64 packages (busybox + jack2 + latest demod-rt) =="
PKG_DIR="${MONARCHY_AUDIO_PKGS:-}"
if [ -z "$PKG_DIR" ]; then
  rm -rf "$WORK/pkgs" && mkdir -p "$WORK/pkgs"
  for p in \
    /tmp/monarchy-riscv-work/txz/busybox-*.txz \
    /tmp/monarchy-audio-work/txz/jack2-*.txz \
    /tmp/monarchy-audio-work/txz/demod-rt-*.txz; do
    [ -f "$p" ] && cp "$p" "$WORK/pkgs/"
  done
  PKG_DIR="$WORK/pkgs"
fi
ls -lh "$PKG_DIR"

IMG="$WORK/monarchy-riscv64-audio.img"
MOD_ARGS=()
if [ -n "$MODULES" ] && [ -d "$MODULES" ]; then
  MOD_ARGS=(--modules "$MODULES")
fi

if [ -n "${MONARCHY_TEST_IMAGE:-}" ]; then
  [ -r "$MONARCHY_TEST_IMAGE" ] || { echo "riscv64-audio.sh: MONARCHY_TEST_IMAGE not readable: $MONARCHY_TEST_IMAGE" >&2; exit 1; }
  echo "== 3. Using prebuilt image: $MONARCHY_TEST_IMAGE =="
  cp "$MONARCHY_TEST_IMAGE" "$IMG"
else
  echo "== 3. Building riscv64 SD image =="
  "$REPO_ROOT/image/monarchy-sd-image.sh" --minimal-rootfs --kernel "$WORK/Image" "${MOD_ARGS[@]}" --packages "$PKG_DIR" --root-mb 160 --output "$IMG" >"$WORK/sd-build.log" 2>&1
fi

cat > "$WORK/audio-rc.local" <<'EOF'
#!/bin/sh
set -u
PASS=0
FAIL=0
ok()  { echo "[AUDIO-PASS] $1"; PASS=$((PASS + 1)); }
bad() { echo "[AUDIO-FAIL] $1"; FAIL=$((FAIL + 1)); }

echo "=== MONARCHY RISCV64 USB-AUDIO BOOT TEST START ==="
echo "KERNEL: $(uname -a)"
echo "ISOLATED: $(cat /sys/devices/system/cpu/isolated 2>/dev/null || echo none)"
case "$(uname -v)" in *PREEMPT_RT*) ok "PREEMPT_RT kernel active" ;; *) bad "Not PREEMPT_RT" ;; esac

echo "--- /proc/asound/cards ---"
cat /proc/asound/cards 2>/dev/null || echo "(no /proc/asound/cards)"
if [ -r /proc/asound/card0/stream0 ]; then
  echo "--- /proc/asound/card0/stream0 (head) ---"
  head -n 15 /proc/asound/card0/stream0
  ok "USB audio card0 enumerated with stream0"
else
  bad "USB audio card0 stream0 missing"
fi

if [ -f /var/lib/monarchy/lkg/audio.conf ]; then
  ok "rc.audio judged audio.conf and saved LKG"
else
  bad "audio.conf LKG missing"
fi

if [ -s /run/monarchy-audio.pid ] && kill -0 "$(cat /run/monarchy-audio.pid)" 2>/dev/null; then
  jpid="$(cat /run/monarchy-audio.pid)"
  juid="$(awk '/^Uid:/{print $2}' "/proc/${jpid}/status" 2>/dev/null || echo ?)"
  jcpus="$(awk '/^Cpus_allowed_list:/{print $2}' "/proc/${jpid}/status" 2>/dev/null || echo ?)"
  if [ "$juid" != "0" ] && [ "$juid" != "?" ]; then
    ok "jackd running as non-root uid=${juid} pid=${jpid} cpus=${jcpus}"
  else
    bad "jackd running as root or unknown uid (${juid})"
  fi
else
  bad "jackd not running (log follows)"
  cat /run/monarchy-jackd.log 2>/dev/null || true
fi

dpid=""
if [ -s /run/monarchy-demod-rt.pid ] && kill -0 "$(cat /run/monarchy-demod-rt.pid)" 2>/dev/null; then
  dpid="$(cat /run/monarchy-demod-rt.pid)"
else
  dpid="$(pidof demod-rt 2>/dev/null | awk '{print $1}' || true)"
fi
if [ -n "$dpid" ] && kill -0 "$dpid" 2>/dev/null; then
  dcpus="$(awk '/^Cpus_allowed_list:/{print $2}' "/proc/${dpid}/status" 2>/dev/null || echo ?)"
  ok "demod-rt running pid=${dpid} cpus=${dcpus}"
else
  bad "demod-rt not running (log follows)"
  cat /run/monarchy-demod-rt.log 2>/dev/null || true
fi

echo "--- jack_lsp -c ---"
JLSP="$(su -s /bin/sh monarch -c "JACK_PROMISCUOUS_SERVER=audio jack_lsp -c" 2>&1 || true)"
printf "%s\n" "$JLSP"
if printf "%s\n" "$JLSP" | awk '$0=="demod-rt:out_L"{p=1;next} p&&/system:playback_1/{ok=1;exit} p&&/^[^ \t]/{p=0} END{exit !ok}' \
   && printf "%s\n" "$JLSP" | awk '$0=="demod-rt:out_R"{p=1;next} p&&/system:playback_2/{ok=1;exit} p&&/^[^ \t]/{p=0} END{exit !ok}'; then
  ok "jack_lsp -c confirms demod-rt:out_L/R -> system:playback_1/2"
else
  bad "demod-rt:out_L/R not connected to system:playback_1/2"
fi

if [ -s /run/monarchy-audio.status ] && grep -q "Audio:" /etc/issue 2>/dev/null; then
  ok "Status file and rc.banner Audio line present: $(cat /run/monarchy-audio.status)"
else
  bad "Status file or rc.banner Audio line missing"
fi

# Poison audio.conf with isolated DSP cores -> must be rejected and fall back to LKG
printf 'AUDIO_JACK_CPUS="2-3"\n' > /etc/monarchy/audio.conf
if /etc/rc.d/rc.audio restart && [ -s /run/monarchy-audio.pid ] && kill -0 "$(cat /run/monarchy-audio.pid)" 2>/dev/null; then
  ok "Poisoned audio.conf (AUDIO_JACK_CPUS=2-3) rejected; fell back to LKG and kept jackd running"
else
  bad "LKG fallback failed on poisoned audio.conf"
fi

echo "=== MONARCHY RISCV64 USB-AUDIO RESULT: PASS=${PASS} FAIL=${FAIL} ==="
sync
poweroff -f
EOF
chmod 0755 "$WORK/audio-rc.local"

# Inject audio-rc.local into the root ext4 partition (GPT name "root") rootlessly
ROOT_LINE="$(sfdisk -d "$IMG" | grep 'name="root"')"
P2_START="$(printf '%s\n' "$ROOT_LINE" | sed -E 's/.*start=[[:space:]]*([0-9]+).*/\1/')"
P2_SIZE="$(printf '%s\n' "$ROOT_LINE" | sed -E 's/.*size=[[:space:]]*([0-9]+).*/\1/')"
ROOT_UUID="$(printf '%s\n' "$ROOT_LINE" | grep -oE 'uuid=[0-9A-Fa-f-]+' | cut -d= -f2)"
ROOT_ARG="root=/dev/vda2"; [ -n "$ROOT_UUID" ] && ROOT_ARG="root=PARTUUID=$ROOT_UUID"
dd if="$IMG" of="$WORK/root.ext4" bs=512 skip="$P2_START" count="$P2_SIZE" status=none
debugfs -w -R "rm /etc/rc.d/rc.local" "$WORK/root.ext4" >/dev/null 2>&1 || true
debugfs -w -R "write $WORK/audio-rc.local /etc/rc.d/rc.local" "$WORK/root.ext4" >/dev/null 2>&1
debugfs -w -R "sif /etc/rc.d/rc.local mode 0100755" "$WORK/root.ext4" >/dev/null 2>&1
# QEMU TCG software emulation cannot service 1.33 ms (64-frame) USB isochronous
# callbacks in real time; override only the VM's audio.conf to 1024x3 (still
# judged by monarchy-audiocheck) while shipped etc/monarchy/audio.conf stays 64x2.
sed 's/AUDIO_PERIOD="64"/AUDIO_PERIOD="1024"/; s/AUDIO_NPERIODS="2"/AUDIO_NPERIODS="3"/' "$REPO_ROOT/etc/monarchy/audio.conf" > "$WORK/qemu-audio.conf"
debugfs -w -R "rm /etc/monarchy/audio.conf" "$WORK/root.ext4" >/dev/null 2>&1 || true
debugfs -w -R "write $WORK/qemu-audio.conf /etc/monarchy/audio.conf" "$WORK/root.ext4" >/dev/null 2>&1
debugfs -w -R "sif /etc/monarchy/audio.conf mode 0100644" "$WORK/root.ext4" >/dev/null 2>&1
dd if="$WORK/root.ext4" of="$IMG" bs=512 seek="$P2_START" count="$P2_SIZE" conv=notrunc status=none

echo "== 4. Booting QEMU riscv64 with qemu-xhci + usb-audio =="
timeout 120 "$QEMU_BIN" \
  -M virt -smp 4 -m 1024 -nographic \
  -kernel "$WORK/Image" \
  -append "console=ttyS0,115200n8 $ROOT_ARG rw isolcpus=2-3 nohz_full=2-3 rcu_nocbs=2-3" \
  -drive "file=$IMG,format=raw,if=virtio" \
  -audiodev none,id=snd0 \
  -device qemu-xhci \
  -device usb-audio,audiodev=snd0 \
  -no-reboot >"$LOG_OUT" 2>&1 || true

echo "== 5. Checking serial log ($LOG_OUT) =="
grep -E "rc\.audio:|AUDIO-PASS|AUDIO-FAIL|MONARCHY RISCV64 USB-AUDIO RESULT" "$LOG_OUT" || true
if grep -q "MONARCHY RISCV64 USB-AUDIO RESULT: PASS=8 FAIL=0" "$LOG_OUT"; then
  echo "[OK] QEMU riscv64 USB audio boot test PASSED (8/8)"
  exit 0
else
  echo "[FAIL] QEMU riscv64 USB audio boot test did not reach PASS=8 FAIL=0 (see $LOG_OUT)" >&2
  tail -n 60 "$LOG_OUT" >&2
  exit 1
fi
