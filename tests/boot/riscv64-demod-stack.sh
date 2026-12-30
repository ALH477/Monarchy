#!/usr/bin/env bash
# tests/boot/riscv64-demod-stack.sh -- End-to-end QEMU riscv64 boot proof of the
# full MonarchyOS DeMoD audio stack:
#   Linux 6.18 PREEMPT_RT + USB audio + jackd (non-root)
#   + Exsecutor demod-orchestrator (control socket + JSON ping/get_health)
#   + supervised demod-rt (--core 2, affinity 2, SCHED_FIFO 80)
#   + jack_lsp -c wiring + poisoned demod.conf fail-closed LKG + clean shutdown.
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail
export PATH="$PATH:/sbin:/usr/sbin"

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="${MONARCHY_STACK_WORK:-/tmp/monarchy-audio-work/qemu-demod-stack}"
LOG_OUT="${MONARCHY_STACK_LOG:-${WORK}/riscv64-demod-stack.serial.log}"
KERNEL="${MONARCHY_RISCV_KERNEL:-}"
MODULES="${MONARCHY_RISCV_MODULES:-}"
QEMU_BIN="${QEMU_RISCV64:-}"
RV_CC="${RISCV64_CC:-riscv64-linux-gnu-gcc}"

mkdir -p "$WORK"

if [ -z "$QEMU_BIN" ]; then
  QEMU_BIN="$(command -v qemu-system-riscv64 2>/dev/null || find /nix/store -maxdepth 3 -name qemu-system-riscv64 2>/dev/null | head -n 1 || true)"
fi
[ -x "$QEMU_BIN" ] || { echo "riscv64-demod-stack.sh: qemu-system-riscv64 not found" >&2; exit 1; }

if [ -z "$KERNEL" ]; then
  for cand in \
    "/tmp/monarchy-periph/kbuild-6.18-rt-display/arch/riscv/boot/Image" \
    "/tmp/monarchy-judges/Image-6.18-rt" \
    "/tmp/monarchy-periph/kbuild-6.18-rt-periph/arch/riscv/boot/Image"; do
    if [ -r "$cand" ]; then KERNEL="$cand"; break; fi
  done
fi
[ -r "$KERNEL" ] || { echo "riscv64-demod-stack.sh: riscv64 kernel Image not found (set MONARCHY_RISCV_KERNEL)" >&2; exit 1; }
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

echo "== 2. Building tiny static riscv64 AF_UNIX JSON-lines test client (uds-ctl) =="
cat > "$WORK/uds-ctl.c" <<'CEOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 2 || argc > 3) {
        fprintf(stderr, "usage: uds-ctl <sock> [json-line]\n");
        return 2;
    }
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) { perror("socket"); return 1; }
    struct timeval tv = { 15, 0 };
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, argv[1], sizeof(addr.sun_path) - 1);
    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        perror("connect");
        close(fd);
        return 1;
    }
    char req[4096];
    const char *line = NULL;
    size_t len = 0;
    if (argc == 3) {
        line = argv[2];
        len = strlen(line);
    } else {
        if (!fgets(req, sizeof(req), stdin)) {
            fprintf(stderr, "no request on stdin\n");
            close(fd);
            return 1;
        }
        len = strlen(req);
        while (len > 0 && (req[len - 1] == '\n' || req[len - 1] == '\r')) req[--len] = '\0';
        line = req;
    }
    if (write(fd, line, len) != (ssize_t)len || write(fd, "\n", 1) != 1) {
        perror("write");
        close(fd);
        return 1;
    }
    char buf[8192];
    size_t got = 0;
    while (got + 1 < sizeof(buf)) {
        ssize_t n = read(fd, buf + got, 1);
        if (n < 0) { perror("read"); break; }
        if (n == 0) { fprintf(stderr, "uds-ctl: EOF after %zu bytes\n", got); break; }
        got += (size_t)n;
        if (buf[got - 1] == '\n') break;
    }
    buf[got] = '\0';
    fputs(buf, stdout);
    close(fd);
    return got > 0 ? 0 : 1;
}
CEOF
"$RV_CC" -static -Os -Wall -Wextra -o "$WORK/uds-ctl" "$WORK/uds-ctl.c"

echo "== 3. Staging riscv64 packages (busybox + jack2 + demod-rt + demod-orchestrator) =="
PKG_DIR="${MONARCHY_STACK_PKGS:-}"
if [ -z "$PKG_DIR" ]; then
  rm -rf "$WORK/pkgs" && mkdir -p "$WORK/pkgs"
  for p in \
    /tmp/monarchy-riscv-work/txz/busybox-*.txz \
    /tmp/monarchy-audio-work/txz/jack2-*.txz \
    /tmp/monarchy-audio-work/txz/demod-rt-*.txz \
    /tmp/monarchy-audio-work/txz/demod-orchestrator-*.txz; do
    [ -f "$p" ] && cp "$p" "$WORK/pkgs/"
  done
  PKG_DIR="$WORK/pkgs"
fi
ls -lh "$PKG_DIR"

IMG="$WORK/monarchy-riscv64-demod-stack.img"
MOD_ARGS=()
if [ -n "$MODULES" ] && [ -d "$MODULES" ]; then
  MOD_ARGS=(--modules "$MODULES")
fi

if [ -n "${MONARCHY_TEST_IMAGE:-}" ]; then
  [ -r "$MONARCHY_TEST_IMAGE" ] || { echo "riscv64-demod-stack.sh: MONARCHY_TEST_IMAGE not readable: $MONARCHY_TEST_IMAGE" >&2; exit 1; }
  echo "== 4. Using prebuilt image: $MONARCHY_TEST_IMAGE =="
  cp "$MONARCHY_TEST_IMAGE" "$IMG"
else
  echo "== 4. Building riscv64 SD image =="
  "$REPO_ROOT/image/monarchy-sd-image.sh" --minimal-rootfs --kernel "$WORK/Image" "${MOD_ARGS[@]}" --packages "$PKG_DIR" --root-mb 192 --output "$IMG" >"$WORK/sd-build.log" 2>&1
fi

cat > "$WORK/stack-rc.local" <<'EOF'
#!/bin/sh
set -u
PASS=0
FAIL=0
ok()  { echo "[STACK-PASS] $1"; PASS=$((PASS + 1)); }
bad() { echo "[STACK-FAIL] $1"; FAIL=$((FAIL + 1)); }

echo "=== MONARCHY RISCV64 FULL DEMOD STACK BOOT TEST START ==="
echo "KERNEL: $(uname -a)"
echo "ISOLATED: $(cat /sys/devices/system/cpu/isolated 2>/dev/null || echo none)"
case "$(uname -v)" in *PREEMPT_RT*) ok "PREEMPT_RT kernel active" ;; *) bad "Not PREEMPT_RT" ;; esac

if [ -r /proc/asound/card0/stream0 ]; then
  ok "USB audio card0 enumerated with stream0"
else
  bad "USB audio card0 stream0 missing"
fi

# 1. jackd running as non-root monarch on CPUs 0-1
if [ -s /run/monarchy-audio.pid ] && kill -0 "$(cat /run/monarchy-audio.pid)" 2>/dev/null; then
  jpid="$(cat /run/monarchy-audio.pid)"
  juid="$(awk '/^Uid:/{print $2}' "/proc/${jpid}/status" 2>/dev/null || echo ?)"
  jcpus="$(awk '/^Cpus_allowed_list:/{print $2}' "/proc/${jpid}/status" 2>/dev/null || echo ?)"
  jchrt="$(chrt -p "$jpid" 2>&1 | tr '\n' ' ')"
  if [ "$juid" != "0" ] && [ "$juid" != "?" ]; then
    ok "jackd running non-root uid=${juid} pid=${jpid} cpus=${jcpus} (${jchrt})"
  else
    bad "jackd running as root or unknown uid (${juid})"
  fi
else
  bad "jackd not running"
  cat /run/monarchy-jackd.log 2>/dev/null || true
fi

# 2. demod-orchestrator running as non-root with control socket present
MUID="$(id -u monarch 2>/dev/null || echo 1000)"
ORCH_PIDFILE="/run/user/${MUID}/demod/orchestrator.pid"
SOCK="/run/user/${MUID}/demod/control.sock"
ORCH_LOG="/home/monarch/.local/state/demod/orchestrator.log"

OPID=""
if [ -s "$ORCH_PIDFILE" ] && kill -0 "$(cat "$ORCH_PIDFILE")" 2>/dev/null; then
  OPID="$(cat "$ORCH_PIDFILE")"
fi
if [ -n "$OPID" ] && [ -S "$SOCK" ]; then
  ouid="$(awk '/^Uid:/{print $2}' "/proc/${OPID}/status" 2>/dev/null || echo ?)"
  ocpus="$(awk '/^Cpus_allowed_list:/{print $2}' "/proc/${OPID}/status" 2>/dev/null || echo ?)"
  ok "demod-orchestrator running uid=${ouid} pid=${OPID} cpus=${ocpus} sock=${SOCK}"
else
  bad "demod-orchestrator not running or control socket missing (pidfile=${ORCH_PIDFILE} sock=${SOCK})"
  cat "$ORCH_LOG" 2>/dev/null || true
fi

# 3. JSON control replies for ping and get_health
if [ -S "$SOCK" ]; then
  echo "CTL start: $(cat /proc/uptime)"
  PING_OUT="$(/usr/bin/uds-ctl "$SOCK" '{"v":1,"id":"ping","op":"ping"}' 2>&1 || true)"
  echo "CTL after ping: $(cat /proc/uptime)"
  HEALTH_OUT="$(/usr/bin/uds-ctl "$SOCK" '{"v":1,"id":"health","op":"get_health"}' 2>&1 || true)"
  echo "CTL after health: $(cat /proc/uptime)"
  echo "CTL ping:   ${PING_OUT}"
  echo "CTL health: ${HEALTH_OUT}"
  if printf '%s' "$PING_OUT" | grep -q '"id":"ping"' && printf '%s' "$PING_OUT" | grep -q '"ok":true'      && printf '%s' "$HEALTH_OUT" | grep -q '"id":"health"' && printf '%s' "$HEALTH_OUT" | grep -q '"ok":true'; then
    ok "JSON control socket replied ok:true to ping and get_health"
  else
    bad "Unexpected JSON control replies"
  fi
else
  bad "Skipping control socket queries (socket missing)"
fi

# 4. demod-rt supervised by demod-orchestrator, --core 2, affinity 2, SCHED_FIFO 80
DPID="$(pidof demod-rt 2>/dev/null || true)"
DPID="${DPID%% *}"
if [ -n "$DPID" ] && [ -r "/proc/${DPID}/status" ]; then
  dppid="$(awk '/^PPid:/{print $2}' "/proc/${DPID}/status" 2>/dev/null || echo ?)"
  dcpus="$(awk '/^Cpus_allowed_list:/{print $2}' "/proc/${DPID}/status" 2>/dev/null || echo ?)"
  dcmd="$(tr '\0' ' ' < "/proc/${DPID}/cmdline" 2>/dev/null || echo ?)"
  dchrt="$(chrt -p "$DPID" 2>&1 | tr '\n' ' ')"
  echo "demod-rt pid=${DPID} ppid=${dppid} (orch=${OPID}) cpus=${dcpus} cmd=[${dcmd}] chrt=[${dchrt}]"
  if [ "$dppid" = "$OPID" ]      && printf '%s' "$dcmd" | grep -q -- '--core 2'      && [ "$dcpus" = "2" ]      && printf '%s' "$dchrt" | grep -q 'SCHED_FIFO'      && printf '%s' "$dchrt" | grep -q '80'; then
    ok "demod-rt supervised (ppid=${dppid}), --core 2, affinity=2, SCHED_FIFO prio 80"
  else
    bad "demod-rt supervision/RT mismatch"
  fi
else
  bad "demod-rt not running"
  cat "$ORCH_LOG" 2>/dev/null || true
fi

# 5. Only one demod-rt and one demod-orchestrator (no duplicate from rc.demod)
dcount="$(pidof demod-rt 2>/dev/null | wc -w)"
ocount="$(pidof demod-orchestrator 2>/dev/null | wc -w)"
if [ "$dcount" -eq 1 ] && [ "$ocount" -eq 1 ]; then
  ok "Single demod-orchestrator and single demod-rt (no duplicate engines)"
else
  bad "Unexpected process counts: demod-orchestrator=${ocount} demod-rt=${dcount}"
fi

# 6. jack_lsp -c confirms demod-rt wired to system:playback_1/2
echo "--- jack_lsp -c ---"
JLSP="$(su -s /bin/sh monarch -c "JACK_PROMISCUOUS_SERVER=audio jack_lsp -c" 2>&1 || true)"
printf "%s\n" "$JLSP"
if printf "%s\n" "$JLSP" | awk '$0=="demod-rt:out_L"{p=1;next} p&&/system:playback_1/{ok=1;exit} p&&/^[^ \t]/{p=0} END{exit !ok}'    && printf "%s\n" "$JLSP" | awk '$0=="demod-rt:out_R"{p=1;next} p&&/system:playback_2/{ok=1;exit} p&&/^[^ \t]/{p=0} END{exit !ok}'; then
  ok "jack_lsp -c confirms demod-rt:out_L/R -> system:playback_1/2"
else
  bad "demod-rt:out_L/R not connected to system:playback_1/2"
fi

# 7. Poisoned demod.conf (DEMOD_RT_CORE=4) rejected, LKG kept
if [ -f /var/lib/monarchy/lkg/demod.conf ]; then
  ok "demod.conf judged and LKG saved"
else
  bad "demod.conf LKG missing"
fi
printf 'DEMOD_RT_CPUS="2-3"\nDEMOD_RT_CORE="4"\n' > /etc/monarchy/demod.conf
if /etc/rc.d/rc.demod restart; then
  sleep 2
  DPID2="$(pidof demod-rt 2>/dev/null || true)"
  DPID2="${DPID2%% *}"
  dcmd2="$(tr '\0' ' ' < "/proc/${DPID2}/cmdline" 2>/dev/null || echo ?)"
  dcpus2="$(awk '/^Cpus_allowed_list:/{print $2}' "/proc/${DPID2}/status" 2>/dev/null || echo ?)"
  if [ -n "$DPID2" ] && printf '%s' "$dcmd2" | grep -q -- '--core 2' && [ "$dcpus2" = "2" ]; then
    ok "Poisoned demod.conf (DEMOD_RT_CORE=4) rejected; LKG kept demod-rt on core 2"
  else
    bad "Poisoned demod.conf fallback did not keep demod-rt on core 2 (pid=${DPID2} cmd=${dcmd2} cpus=${dcpus2})"
  fi
else
  bad "rc.demod restart failed to fall back to LKG on poisoned demod.conf"
fi

# 8. Clean shutdown of orchestrator + supervised demod-rt
if /etc/rc.d/rc.demod stop; then
  if ! pidof demod-orchestrator >/dev/null 2>&1 && ! pidof demod-rt >/dev/null 2>&1 && [ ! -S "$SOCK" ]; then
    ok "Clean shutdown: demod-orchestrator and demod-rt exited and control socket removed"
  else
    bad "Processes or socket lingered after rc.demod stop"
  fi
else
  bad "rc.demod stop returned non-zero"
fi

echo "--- orchestrator.log (tail) ---"
tail -n 25 "$ORCH_LOG" 2>/dev/null || true
echo "=== MONARCHY RISCV64 FULL DEMOD STACK RESULT: PASS=${PASS} FAIL=${FAIL} ==="
sync
poweroff -f
EOF
chmod 0755 "$WORK/stack-rc.local"

# Inject stack-rc.local, uds-ctl, and VM-only audio.conf into root ext4 (partition 2) rootlessly
ROOT_LINE="$(sfdisk -d "$IMG" | grep 'name="root"')"
P2_START="$(printf '%s\n' "$ROOT_LINE" | sed -E 's/.*start=[[:space:]]*([0-9]+).*/\1/')"
P2_SIZE="$(printf '%s\n' "$ROOT_LINE" | sed -E 's/.*size=[[:space:]]*([0-9]+).*/\1/')"
ROOT_UUID="$(printf '%s\n' "$ROOT_LINE" | grep -oE 'uuid=[0-9A-Fa-f-]+' | cut -d= -f2)"
ROOT_ARG="root=/dev/vda2"; [ -n "$ROOT_UUID" ] && ROOT_ARG="root=PARTUUID=$ROOT_UUID"
dd if="$IMG" of="$WORK/root.ext4" bs=512 skip="$P2_START" count="$P2_SIZE" status=none
debugfs -w -R "rm /etc/rc.d/rc.local" "$WORK/root.ext4" >/dev/null 2>&1 || true
debugfs -w -R "write $WORK/stack-rc.local /etc/rc.d/rc.local" "$WORK/root.ext4" >/dev/null 2>&1
debugfs -w -R "sif /etc/rc.d/rc.local mode 0100755" "$WORK/root.ext4" >/dev/null 2>&1
debugfs -w -R "rm /usr/bin/uds-ctl" "$WORK/root.ext4" >/dev/null 2>&1 || true
debugfs -w -R "write $WORK/uds-ctl /usr/bin/uds-ctl" "$WORK/root.ext4" >/dev/null 2>&1
debugfs -w -R "sif /usr/bin/uds-ctl mode 0100755" "$WORK/root.ext4" >/dev/null 2>&1
sed 's/AUDIO_PERIOD="64"/AUDIO_PERIOD="1024"/; s/AUDIO_NPERIODS="2"/AUDIO_NPERIODS="3"/' "$REPO_ROOT/etc/monarchy/audio.conf" > "$WORK/qemu-audio.conf"
debugfs -w -R "rm /etc/monarchy/audio.conf" "$WORK/root.ext4" >/dev/null 2>&1 || true
debugfs -w -R "write $WORK/qemu-audio.conf /etc/monarchy/audio.conf" "$WORK/root.ext4" >/dev/null 2>&1
debugfs -w -R "sif /etc/monarchy/audio.conf mode 0100644" "$WORK/root.ext4" >/dev/null 2>&1
dd if="$WORK/root.ext4" of="$IMG" bs=512 seek="$P2_START" count="$P2_SIZE" conv=notrunc status=none

echo "== 5. Booting QEMU riscv64 with qemu-xhci + usb-audio + full DeMoD stack =="
timeout 150 "$QEMU_BIN" \
  -M virt -smp 4 -m 1024 -nographic \
  -kernel "$WORK/Image" \
  -append "console=ttyS0,115200n8 $ROOT_ARG rw isolcpus=2-3 nohz_full=2-3 rcu_nocbs=2-3" \
  -drive "file=$IMG,format=raw,if=virtio" \
  -audiodev none,id=snd0 \
  -device qemu-xhci \
  -device usb-audio,audiodev=snd0 \
  -no-reboot >"$LOG_OUT" 2>&1 || true

echo "== 6. Checking serial log ($LOG_OUT) =="
grep -E "rc\.audio:|rc\.demod:|CTL |demod-rt pid=|STACK-PASS|STACK-FAIL|MONARCHY RISCV64 FULL DEMOD STACK RESULT" "$LOG_OUT" || true
if grep -q "MONARCHY RISCV64 FULL DEMOD STACK RESULT: PASS=11 FAIL=0" "$LOG_OUT"; then
  echo "[OK] QEMU riscv64 full DeMoD stack boot test PASSED (11/11)"
  exit 0
else
  echo "[FAIL] QEMU riscv64 full DeMoD stack boot test did not reach PASS=11 FAIL=0 (see $LOG_OUT)" >&2
  tail -n 80 "$LOG_OUT" >&2
  exit 1
fi
