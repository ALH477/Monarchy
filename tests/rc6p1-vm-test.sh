#!/bin/sh
# rc6p1 VM auth regression: forced password change, SHA-512 re-login,
# doas escalation, root SSH refusal, and reboot persistence.
# Usage: tests/rc6p1-vm-test.sh <image> <kernel>
# shellcheck disable=SC2086 # SSH_OPTS is intentionally word-split into ssh arguments
set -eu

IMG="${1:?usage: $0 <image> <kernel>}"
KERNEL="${2:?usage: $0 <image> <kernel>}"
PORT="${PORT:-22270}"
PASSWORD="${PASSWORD:-monarchy1}"
WORK="${WORK:-/tmp/monarchy-rc6p1-vmtest}"

rm -rf "$WORK"
mkdir -p "$WORK"
cp "$IMG" "$WORK/disk.img"
LOG="$WORK/qemu.log"

command -v sshpass >/dev/null 2>&1 || {
  echo "rc6p1-vm-test: sshpass is required" >&2
  exit 1
}

if command -v ss >/dev/null 2>&1 && ss -ltn 2>/dev/null | grep -q ":$PORT "; then
  echo "rc6p1-vm-test: port $PORT is in use" >&2
  exit 1
fi

qemu-system-riscv64 -M virt -smp 4 -m 1G -nographic -no-reboot \
  -kernel "$KERNEL" \
  -drive file="$WORK/disk.img",format=raw,id=hd0,if=none \
  -device virtio-blk-device,drive=hd0 \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:"$PORT"-:22 \
  -device virtio-net-device,netdev=net0 \
  -append 'console=ttyS0,115200n8 earlycon=sbi root=PARTUUID=6d696e69-7374-7261-6379-4f53726f6f74 rootwait rw' \
  > "$LOG" 2>&1 &
QPID=$!

cleanup() {
  kill "$QPID" 2>/dev/null || true
  sleep 1
  kill -9 "$QPID" 2>/dev/null || true
  rm -f "$WORK/qemu.pid"
}
trap cleanup EXIT INT TERM

wait_for() {
  _pat="$1"
  _i=0
  while [ "$_i" -lt 60 ]; do
    if grep -q "$_pat" "$LOG" 2>/dev/null; then
      return 0
    fi
    sleep 1
    _i=$((_i + 1))
  done
  return 1
}

wait_for 'rc.sshd: started' || {
  echo "FAIL: sshd did not start" >&2
  tail -n 40 "$LOG" >&2
  exit 1
}
sleep 1

SSH_OPTS="-p $PORT -o StrictHostKeyChecking=no -o PubkeyAuthentication=no"
SSH_OPTS="$SSH_OPTS -o PreferredAuthentications=password -o ConnectTimeout=5"
KH="$WORK/known_hosts"

echo "== forced password change =="
if ! python3 - "$PORT" "$PASSWORD" "$KH" <<'PY'
import os, pty, select, sys, time
port, new, kh = sys.argv[1], sys.argv[2], sys.argv[3]
cmd = ['ssh','-tt','-p',port,
       '-o','StrictHostKeyChecking=no','-o','UserKnownHostsFile='+kh,
       '-o','PreferredAuthentications=password','-o','PubkeyAuthentication=no',
       '-o','ConnectTimeout=5','monarch@127.0.0.1']
pid, fd = pty.fork()
if pid == 0:
    os.execvp(cmd[0], cmd)
buf = b''; state = 'auth'; deadline = time.time() + 60
ok = False
while time.time() < deadline:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try: data = os.read(fd, 4096)
        except OSError: break
        if not data: break
        buf += data; sys.stdout.buffer.write(data); sys.stdout.buffer.flush()
    if os.waitpid(pid, os.WNOHANG)[0]:
        break
    low = buf.lower()
    if state == 'auth' and b"password:" in low:
        os.write(fd, b'monarchy\n'); state = 'current'; buf = b''
    elif state == 'current' and b'current password:' in low:
        os.write(fd, b'monarchy\n'); state = 'new'; buf = b''
    elif state == 'new' and b'new password:' in low and b'retype' not in low:
        os.write(fd, (new + '\n').encode()); state = 'retype'; buf = b''
    elif state == 'retype' and b'retype new password:' in low:
        os.write(fd, (new + '\n').encode()); state = 'done'; buf = b''
    elif state == 'done' and b'password updated successfully' in low:
        ok = True; break
try: os.kill(pid, 15)
except Exception: pass
try: os.waitpid(pid, 0)
except Exception: pass
sys.exit(0 if ok else 1)
PY
then
  echo "FAIL: forced password change" >&2
  exit 1
fi

echo "== login with new password =="
OUT=$(sshpass -p "$PASSWORD" ssh $SSH_OPTS -o UserKnownHostsFile="$KH" \
  monarch@127.0.0.1 'id') || {
  echo "FAIL: login with new password" >&2
  exit 1
}
case "$OUT" in
  *'uid=1000(monarch)'*) echo "PASS: login ($OUT)" ;;
  *) echo "FAIL: unexpected id output: $OUT" >&2; exit 1 ;;
esac

echo "== old password rejected =="
if sshpass -p monarchy ssh $SSH_OPTS -o UserKnownHostsFile="$KH" \
    monarch@127.0.0.1 true 2>/dev/null; then
  echo "FAIL: old password still accepted" >&2
  exit 1
fi
echo "PASS: old password rejected"

echo "== doas escalation =="
if ! python3 - "$PORT" "$PASSWORD" "$KH" <<'PY2'
import os, pty, select, sys, time
port, password, kh = sys.argv[1], sys.argv[2], sys.argv[3]
cmd = ['ssh','-tt','-p',port,
       '-o','StrictHostKeyChecking=no','-o','UserKnownHostsFile='+kh,
       '-o','PreferredAuthentications=password','-o','PubkeyAuthentication=no',
       '-o','ConnectTimeout=5','monarch@127.0.0.1']
pid, fd = pty.fork()
if pid == 0:
    os.execvp(cmd[0], cmd)
buf = b''; state = 'auth'; deadline = time.time() + 60
ok = False; root_seen = False
while time.time() < deadline:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try: data = os.read(fd, 4096)
        except OSError: break
        if not data: break
        buf += data; sys.stdout.buffer.write(data); sys.stdout.buffer.flush()
    if os.waitpid(pid, os.WNOHANG)[0]:
        break
    low = buf.lower()
    if state == 'auth' and b'password:' in low and b'doas' not in low:
        os.write(fd, (password + '\n').encode()); state = 'shell'; buf = b''
    elif state == 'shell' and b'~ $' in buf:
        os.write(fd, b'doas id; echo DOAS_DONE\n'); state = 'doas'; buf = b''
    elif state == 'doas' and b'password:' in low:
        os.write(fd, (password + '\n').encode()); state = 'wait'; buf = b''
    elif state == 'wait' and b'uid=0(root)' in low:
        root_seen = True
    if root_seen and b'doas_done' in low:
        ok = True; break
try: os.kill(pid, 15)
except Exception: pass
try: os.waitpid(pid, 0)
except Exception: pass
sys.exit(0 if ok else 1)
PY2
then
  echo "FAIL: doas escalation" >&2
  exit 1
fi
echo "PASS: doas escalation (uid=0)"

echo "== root SSH refused =="
if sshpass -p "$PASSWORD" ssh $SSH_OPTS -o UserKnownHostsFile="$KH" \
    root@127.0.0.1 true 2>/dev/null; then
  echo "FAIL: root SSH accepted" >&2
  exit 1
fi
echo "PASS: root SSH refused"

echo "== reboot persistence =="
sshpass -p "$PASSWORD" ssh $SSH_OPTS -o UserKnownHostsFile="$KH" \
  monarch@127.0.0.1 'sync' || true
cleanup
trap - EXIT INT TERM

qemu-system-riscv64 -M virt -smp 4 -m 1G -nographic -no-reboot \
  -kernel "$KERNEL" \
  -drive file="$WORK/disk.img",format=raw,id=hd0,if=none \
  -device virtio-blk-device,drive=hd0 \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:"$PORT"-:22 \
  -device virtio-net-device,netdev=net0 \
  -append 'console=ttyS0,115200n8 earlycon=sbi root=PARTUUID=6d696e69-7374-7261-6379-4f53726f6f74 rootwait rw' \
  > "$WORK/qemu-reboot.log" 2>&1 &
QPID=$!
trap cleanup EXIT INT TERM
LOG="$WORK/qemu-reboot.log"
wait_for 'rc.sshd: started' || { echo "FAIL: sshd after reboot" >&2; exit 1; }
sleep 1
OUT=$(sshpass -p "$PASSWORD" ssh $SSH_OPTS -o UserKnownHostsFile="$KH" \
  monarch@127.0.0.1 'id') || {
  echo "FAIL: login after reboot" >&2
  exit 1
}
echo "PASS: reboot persistence ($OUT)"
echo "ALL rc6p1 VM AUTH CHECKS PASSED"
