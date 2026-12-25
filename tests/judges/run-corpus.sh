#!/usr/bin/env bash
# tests/judges/run-corpus.sh -- run the full Monarchy config-judge corpus.
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CORPUS_DIR="$REPO_ROOT/tests/judges"
QEMU_RV64="${QEMU_RISCV64:-$(command -v qemu-riscv64 2>/dev/null || true)}"

bin_for() {
  case "$1" in
    conf)           printf "%s/tools/monarchy-confcheck/build/monarchy-confcheck" "$REPO_ROOT" ;;
    firewall)       printf "%s/tools/monarchy-fwcheck/build/monarchy-fwcheck" "$REPO_ROOT" ;;
    sshd)           printf "%s/tools/monarchy-judges/build/monarchy-sshdcheck" "$REPO_ROOT" ;;
    sshd-firstboot) printf "%s/tools/monarchy-judges/build/monarchy-sshd-firstboot-check" "$REPO_ROOT" ;;
    sysctl)         printf "%s/tools/monarchy-judges/build/monarchy-sysctlcheck" "$REPO_ROOT" ;;
    doas)           printf "%s/tools/monarchy-judges/build/monarchy-doascheck" "$REPO_ROOT" ;;
    cmdline)        printf "%s/tools/monarchy-judges/build/monarchy-cmdlinecheck" "$REPO_ROOT" ;;
    demod)          printf "%s/tools/monarchy-judges/build/monarchy-demodcheck" "$REPO_ROOT" ;;
    rtaudio)        printf "%s/tools/monarchy-judges/build/monarchy-rtaudiocheck" "$REPO_ROOT" ;;
    limits)         printf "%s/tools/monarchy-judges/build/monarchy-limitscheck" "$REPO_ROOT" ;;
    board)          printf "%s/tools/monarchy-judges/build/monarchy-boardcheck" "$REPO_ROOT" ;;
    audio)          printf "%s/tools/monarchy-judges/build/monarchy-audiocheck" "$REPO_ROOT" ;;
    *) echo "unknown kind: $1" >&2; exit 2 ;;
  esac
}

rvbin_for() {
  local b
  b="$(bin_for "$1")"
  printf "%s/riscv64/%s" "$(dirname "$b")" "$(basename "$b")"
}

for d in tools/monarchy-confcheck tools/monarchy-fwcheck tools/monarchy-judges; do
  make -C "$REPO_ROOT/$d" build-from-c >/dev/null
done

total_pass=0
total_fail=0
parity_ref=0
parity_rv64=0

tmp_big64="$(mktemp /tmp/monarchy-judge-big64.XXXXXX)"
tmp_big1m="$(mktemp /tmp/monarchy-judge-big1m.XXXXXX)"
trap 'rm -f "$tmp_big64" "$tmp_big1m"' EXIT
dd if=/dev/zero bs=1 count=65537 2>/dev/null | tr '\0' '\n' > "$tmp_big64"
dd if=/dev/zero bs=1024 count=1025 2>/dev/null | tr '\0' '\n' > "$tmp_big1m"

check_one() {
  local bin="$1" ref="$2" rv="$3" file="$4" want="$5" label="$6"
  local out rc=0
  out="$("$bin" < "$file" 2>&1)" || rc=$?
  if [ "$rc" -ne "$want" ]; then
    printf "  [FAIL] %s: expected exit %d, got %d (%s)\n" "$label" "$want" "$rc" "$out" >&2
    total_fail=$((total_fail + 1))
    return
  fi
  if [ -n "$ref" ] && [ -x "$ref" ]; then
    local rout rrc=0
    rout="$("$ref" < "$file" 2>&1)" || rrc=$?
    if [ "$rrc" -ne "$rc" ] || [ "$rout" != "$out" ]; then
      printf "  [FAIL] %s: fasmg .ref parity mismatch (rc %d vs %d)\n" "$label" "$rrc" "$rc" >&2
      total_fail=$((total_fail + 1))
      return
    fi
    parity_ref=$((parity_ref + 1))
  fi
  if [ -n "$QEMU_RV64" ] && [ -n "$rv" ] && [ -x "$rv" ]; then
    local qout qrc=0
    qout="$("$QEMU_RV64" "$rv" < "$file" 2>&1)" || qrc=$?
    if [ "$qrc" -ne "$rc" ] || [ "$qout" != "$out" ]; then
      printf "  [FAIL] %s: riscv64 parity mismatch (rc %d vs %d)\n" "$label" "$qrc" "$rc" >&2
      total_fail=$((total_fail + 1))
      return
    fi
    parity_rv64=$((parity_rv64 + 1))
  fi
  total_pass=$((total_pass + 1))
}

for kind in conf firewall sshd sshd-firstboot sysctl doas cmdline demod rtaudio limits board audio; do
  bin="$(bin_for "$kind")"
  ref="${bin}.ref"
  rv="$(rvbin_for "$kind")"
  [ -x "$ref" ] || ref=""
  [ -x "$rv" ] || rv=""
  a_cnt=0
  r_cnt=0
  for f in "$CORPUS_DIR/$kind/accept"/*; do
    [ -f "$f" ] || continue
    check_one "$bin" "$ref" "$rv" "$f" 0 "$kind/accept/$(basename "$f")"
    a_cnt=$((a_cnt + 1))
  done
  for f in "$CORPUS_DIR/$kind/reject"/*; do
    [ -f "$f" ] || continue
    check_one "$bin" "$ref" "$rv" "$f" 1 "$kind/reject/$(basename "$f")"
    r_cnt=$((r_cnt + 1))
  done
  if [ "$kind" = "conf" ]; then
    check_one "$bin" "$ref" "$rv" "$tmp_big1m" 2 "$kind/size-limit-1m+1"
  else
    check_one "$bin" "$ref" "$rv" "$tmp_big64" 2 "$kind/size-limit-64k+1"
  fi
  printf "  [OK] %-15s accept=%-2d reject=%-2d +size-limit (ref=%s rv64=%s)\n" \
    "$kind" "$a_cnt" "$r_cnt" "$([ -n "$ref" ] && echo yes || echo no)" "$([ -n "$rv" ] && [ -n "$QEMU_RV64" ] && echo yes || echo no)"
done

shipped_checks=(
  "conf:etc/monarchy/monarchy.conf"
  "firewall:etc/monarchy/firewall.conf"
  "sshd:etc/ssh/sshd_config.d/99-monarchy.conf"
  "sysctl:etc/sysctl.d/99-monarchy-security.conf"
  "doas:etc/doas.conf.example"
  "cmdline:boards/framework13-riscv/extlinux.conf"
  "demod:etc/monarchy/demod.conf"
  "rtaudio:etc/monarchy/rtaudio.conf"
  "limits:etc/security/limits.d/99-monarchy-audio.conf"
  "board:etc/monarchy/board.conf"
  "audio:etc/monarchy/audio.conf"
  "sshd-firstboot:etc/ssh/sshd_config.d/50-monarchy-firstboot.conf"
)
for pair in "${shipped_checks[@]}"; do
  kind="${pair%%:*}"
  rel="${pair#*:}"
  bin="$(bin_for "$kind")"
  ref="${bin}.ref"; [ -x "$ref" ] || ref=""
  rv="$(rvbin_for "$kind")"; [ -x "$rv" ] || rv=""
  check_one "$bin" "$ref" "$rv" "$REPO_ROOT/$rel" 0 "shipped:$rel"
done
echo "  [OK] All ${#shipped_checks[@]} shipped repository configs accepted by their judges."
echo "Summary: passed=$total_pass failed=$total_fail ref_parity=$parity_ref rv64_parity=$parity_rv64"
[ "$total_fail" -eq 0 ]
