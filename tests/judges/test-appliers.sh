#!/usr/bin/env bash
# tests/judges/test-appliers.sh -- verify fail-closed LKG appliers and MD-20 (--rt-core).
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d /tmp/monarchy-applier-test.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
ok()   { printf '  [PASS] %s\n' "$1"; pass=$((pass + 1)); }
bad()  { printf '  [FAIL] %s\n' "$1" >&2; fail=$((fail + 1)); }

# Ensure x86-64 judge binaries exist
for d in tools/monarchy-confcheck tools/monarchy-fwcheck tools/monarchy-judges; do
  make -C "$REPO_ROOT/$d" build-from-c >/dev/null
done

JBIN="$WORK/jbin"
mkdir -p "$JBIN" "$WORK/lkg" "$WORK/defaults"
cp "$REPO_ROOT"/tools/monarchy-judges/build/monarchy-* "$JBIN/"
cp "$REPO_ROOT"/tools/monarchy-confcheck/build/monarchy-confcheck "$JBIN/"
cp "$REPO_ROOT"/tools/monarchy-fwcheck/build/monarchy-fwcheck "$JBIN/"
rm -f "$JBIN"/*.ref "$JBIN"/*.asm

export MONARCHY_JUDGE_LIB="$REPO_ROOT/scripts/monarchy-judge-lib.sh"
export MONARCHY_LKG_DIR="$WORK/lkg"
export MONARCHY_DEFAULTS_DIR="$WORK/defaults"

# 1. MD-20: demod-user-start passes --rt-core 2 and --control-socket to orchestrator
mock_orch="$WORK/mock-orch"
args_log="$WORK/state/demod/orchestrator.log"
cat > "$mock_orch" <<'EOF'
#!/bin/sh
printf '%s\n' "$*"
sleep 2
EOF
chmod +x "$mock_orch"

cp "$REPO_ROOT/etc/monarchy/demod.conf" "$WORK/demod.conf"
if MONARCHY_JUDGE_DIR="$JBIN" MONARCHY_DEMOD_CONF="$WORK/demod.conf"    DEMOD_ORCHESTRATOR_BIN="$mock_orch" XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="$WORK/state"    "$REPO_ROOT/scripts/demod-user-start" start >/dev/null 2>&1; then
  sleep 0.2
  if grep -q -- '--rt-core 2' "$args_log" && grep -q -- '--control-socket ' "$args_log"; then
    ok "MD-20: demod-user-start passes --rt-core 2 and --control-socket"
  else
    bad "MD-20: unexpected orchestrator args: $(cat "$args_log" 2>/dev/null || true)"
  fi
  MONARCHY_JUDGE_DIR="$JBIN" MONARCHY_DEMOD_CONF="$WORK/demod.conf"     XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="$WORK/state"     "$REPO_ROOT/scripts/demod-user-start" stop >/dev/null 2>&1 || true
else
  bad "MD-20: demod-user-start failed on valid demod.conf"
fi

# 2. MD-20: demod-user-start rejects DEMOD_RT_CORE=4 outside DEMOD_RT_CPUS=2-3 (uses LKG if present; refuses if no LKG)
rm -f "$WORK/lkg/demod.conf"
printf 'DEMOD_RT_CPUS="2-3"\nDEMOD_RT_CORE="4"\n' > "$WORK/bad-demod.conf"
if MONARCHY_JUDGE_DIR="$JBIN" MONARCHY_DEMOD_CONF="$WORK/bad-demod.conf"    DEMOD_ORCHESTRATOR_BIN="$mock_orch" XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="$WORK/state"    "$REPO_ROOT/scripts/demod-user-start" start >/dev/null 2>&1; then
  bad "MD-20: demod-user-start should refuse DEMOD_RT_CORE=4 with no LKG"
else
  ok "MD-20: demod-user-start refuses DEMOD_RT_CORE=4 outside DEMOD_RT_CPUS (no LKG)"
fi

# 3. Missing judge binary -> rc.rtaudio refuses (fail closed)
mkdir -p "$WORK/sys/devices/system/cpu/cpu0/cpufreq" "$WORK/proc/sys/kernel" "$WORK/proc/sys/vm" "$WORK/emptybin"
if PATH="/usr/bin:/bin" MONARCHY_JUDGE_DIR="$WORK/emptybin"    MONARCHY_RTAUDIO_CONF="$REPO_ROOT/etc/monarchy/rtaudio.conf"    MONARCHY_SYSFS_ROOT="$WORK/sys" MONARCHY_PROC_ROOT="$WORK/proc"    "$REPO_ROOT/etc/rc.d/rc.rtaudio" start >/dev/null 2>&1; then
  bad "rc.rtaudio should refuse when monarchy-rtaudiocheck is missing"
else
  ok "rc.rtaudio refuses when mandatory judge binary is missing"
fi

# 4. Valid rtaudio.conf -> applies & saves LKG; then poisoned rtaudio.conf -> rejected, falls back to LKG
if MONARCHY_JUDGE_DIR="$JBIN" MONARCHY_RTAUDIO_CONF="$REPO_ROOT/etc/monarchy/rtaudio.conf"    MONARCHY_SYSFS_ROOT="$WORK/sys" MONARCHY_PROC_ROOT="$WORK/proc"    "$REPO_ROOT/etc/rc.d/rc.rtaudio" start >/dev/null 2>&1 && [ -f "$WORK/lkg/rtaudio.conf" ]; then
  ok "rc.rtaudio applies valid config and records LKG"
else
  bad "rc.rtaudio did not apply valid config or record LKG"
fi

printf 'RTAUDIO_SCHED_RT_RUNTIME_US="-1"\n' > "$WORK/bad-rtaudio.conf"
if MONARCHY_JUDGE_DIR="$JBIN" MONARCHY_RTAUDIO_CONF="$WORK/bad-rtaudio.conf"    MONARCHY_SYSFS_ROOT="$WORK/sys" MONARCHY_PROC_ROOT="$WORK/proc"    "$REPO_ROOT/etc/rc.d/rc.rtaudio" start >"$WORK/rt.out" 2>&1; then
  bad "rc.rtaudio should exit non-zero on rejected live config even after LKG fallback"
else
  if grep -q 'REJECTED' "$WORK/rt.out" && grep -q 'FALLBACK: keeping last-known-good' "$WORK/rt.out"; then
    ok "rc.rtaudio rejects sched_rt_runtime_us=-1 and falls back to LKG"
  else
    bad "rc.rtaudio unexpected output: $(cat "$WORK/rt.out")"
  fi
fi

# 5. rc.sshd-monarchy: valid drop-in -> saves LKG; poisoned drop-in -> reverted to LKG
mkdir -p "$WORK/sshd.d"
cp "$REPO_ROOT/etc/ssh/sshd_config.d/99-monarchy.conf" "$WORK/sshd.d/99-monarchy.conf"
if MONARCHY_JUDGE_DIR="$JBIN" MONARCHY_SSHD_DROPIN_DIR="$WORK/sshd.d"    "$REPO_ROOT/etc/rc.d/rc.sshd-monarchy" check >/dev/null 2>&1; then
  ok "rc.sshd-monarchy accepts shipped 99-monarchy.conf and saves LKG"
else
  bad "rc.sshd-monarchy failed on shipped 99-monarchy.conf"
fi

printf 'PermitRootLogin yes\n' > "$WORK/sshd.d/99-monarchy.conf"
if MONARCHY_JUDGE_DIR="$JBIN" MONARCHY_SSHD_DROPIN_DIR="$WORK/sshd.d"    "$REPO_ROOT/etc/rc.d/rc.sshd-monarchy" check >"$WORK/sshd.out" 2>&1; then
  if grep -q '^PermitRootLogin no$' "$WORK/sshd.d/99-monarchy.conf"; then
    ok "rc.sshd-monarchy rejected PermitRootLogin yes and restored LKG (PermitRootLogin no)"
  else
    bad "rc.sshd-monarchy did not restore LKG"
  fi
else
  bad "rc.sshd-monarchy failed to fall back to LKG"
fi

# 6. rc.sshd-monarchy with NO LKG and NO default -> refuses to start sshd
rm -f "$WORK/lkg/sshd-99-monarchy.conf"
printf 'PermitRootLogin yes\n' > "$WORK/sshd.d/99-monarchy.conf"
if MONARCHY_JUDGE_DIR="$JBIN" MONARCHY_SSHD_DROPIN_DIR="$WORK/sshd.d"    "$REPO_ROOT/etc/rc.d/rc.sshd-monarchy" check >/dev/null 2>&1; then
  bad "rc.sshd-monarchy should refuse when no valid LKG/default exists"
else
  ok "rc.sshd-monarchy refuses to start sshd when drop-in is rejected and no LKG exists"
fi


# 4. rc.firewall broken-nft detection + rc.inet1 fail-closed refusal
mkdir -p "$WORK/broken-nft-bin" "$WORK/fw-run"
cat > "$WORK/broken-nft-bin/nft" <<'EOF'
#!/bin/sh
echo "nft: error while loading shared libraries: libxtables.so.12: cannot open shared object file" >&2
exit 127
EOF
chmod 0755 "$WORK/broken-nft-bin/nft"
fw_broken_out="$(PATH="$WORK/broken-nft-bin:$PATH" \
  MONARCHY_FIREWALL_CONF="$REPO_ROOT/etc/monarchy/firewall.conf" \
  MONARCHY_FW_MARKER="$WORK/fw-run/fw.loaded" \
  MONARCHY_FW_FAIL_MARKER="$WORK/fw-run/fw.failed" \
  "$REPO_ROOT/etc/rc.d/rc.firewall" start 2>&1 || true)"
if printf '%s' "$fw_broken_out" | grep -q 'nft binary is unusable' && [ -f "$WORK/fw-run/fw.failed" ]; then
  ok "rc.firewall detects unusable nft (missing libxtables) and writes fail marker"
else
  bad "rc.firewall broken-nft detection failed: $fw_broken_out"
fi

inet_refused_out="$(MONARCHY_BOARD_CONF="$REPO_ROOT/boards/framework13-riscv/board.conf" \
  MONARCHY_FW_FAIL_MARKER="$WORK/fw-run/fw.failed" \
  "$REPO_ROOT/etc/rc.d/rc.inet1" start 2>&1 || true)"
if printf '%s' "$inet_refused_out" | grep -q 'REFUSED: firewall failed to load'; then
  ok "rc.inet1 refuses external interfaces when firewall fail marker is present"
else
  bad "rc.inet1 did not refuse when firewall fail marker present: $inet_refused_out"
fi

# 5. rc.firewall missing-nft detection + rc.inet1 fail-closed refusal
mkdir -p "$WORK/empty-bin" "$WORK/fw-missing-run"
for cmd in sh dirname rm printf mkdir cat; do
  cpath="$(command -v "$cmd" 2>/dev/null || true)"
  [ -n "$cpath" ] && ln -sf "$cpath" "$WORK/empty-bin/$cmd"
done
fw_missing_out="$(PATH="$WORK/empty-bin" \
  MONARCHY_FIREWALL_CONF="$REPO_ROOT/etc/monarchy/firewall.conf" \
  MONARCHY_FW_MARKER="$WORK/fw-missing-run/fw.loaded" \
  MONARCHY_FW_FAIL_MARKER="$WORK/fw-missing-run/fw.failed" \
  "$REPO_ROOT/etc/rc.d/rc.firewall" start 2>&1 || true)"
if printf '%s' "$fw_missing_out" | grep -q "nftables ('nft') not found" && [ -f "$WORK/fw-missing-run/fw.failed" ]; then
  ok "rc.firewall fails closed when nft is missing and writes fail marker"
else
  bad "rc.firewall missing-nft detection failed: $fw_missing_out"
fi

inet_missing_out="$(MONARCHY_BOARD_CONF="$REPO_ROOT/boards/framework13-riscv/board.conf" \
  MONARCHY_FW_FAIL_MARKER="$WORK/fw-missing-run/fw.failed" \
  "$REPO_ROOT/etc/rc.d/rc.inet1" start 2>&1 || true)"
if printf '%s' "$inet_missing_out" | grep -q 'REFUSED: firewall failed to load'; then
  ok "rc.inet1 refuses external interfaces when nft is missing (fail closed)"
else
  bad "rc.inet1 did not refuse when nft was missing: $inet_missing_out"
fi

echo "Summary: passed=$pass failed=$fail"
[ "$fail" -eq 0 ]
