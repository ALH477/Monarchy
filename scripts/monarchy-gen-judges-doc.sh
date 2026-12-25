#!/usr/bin/env bash
# shellcheck disable=SC2016
# scripts/monarchy-gen-judges-doc.sh -- generate docs/JUDGES.md from the live
# corpus and judge binaries so the published catalog can never drift.
# Usage: scripts/monarchy-gen-judges-doc.sh [--check]
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/docs/JUDGES.md"
CHECK=0
[ "${1:-}" = "--check" ] && CHECK=1

for d in tools/monarchy-confcheck tools/monarchy-fwcheck tools/monarchy-judges; do
  make -C "$REPO_ROOT/$d" build-from-c >/dev/null
done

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
  esac
}

cfg_for() {
  case "$1" in
    conf)           printf "/etc/monarchy/monarchy.conf" ;;
    firewall)       printf "/etc/monarchy/firewall.conf" ;;
    sshd)           printf "/etc/ssh/sshd_config.d/99-monarchy.conf" ;;
    sshd-firstboot) printf "/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf" ;;
    sysctl)         printf "/etc/sysctl.d/99-monarchy-security.conf" ;;
    doas)           printf "/etc/doas.conf" ;;
    cmdline)        printf "boards/framework13-riscv/extlinux.conf" ;;
    demod)          printf "/etc/monarchy/demod.conf" ;;
    rtaudio)        printf "/etc/monarchy/rtaudio.conf" ;;
    limits)         printf "/etc/security/limits.d/99-monarchy-audio.conf" ;;
    board)          printf "/etc/monarchy/board.conf" ;;
    audio)          printf "/etc/monarchy/audio.conf" ;;
  esac
}

tmp="$(mktemp /tmp/monarchy-judges-doc.XXXXXX)"
trap 'rm -f "$tmp"' EXIT

{
  cat <<'HDR'
# MonarchyOS Config Judges — Rejected-Case Catalog

> **Auto-generated** from `tests/judges/<kind>/{accept,reject}/*` by
> `scripts/monarchy-gen-judges-doc.sh`. Do not edit by hand; CI verifies
> this document matches the live corpus with `--check`.

Every security-relevant configuration file in MonarchyOS is validated before
it is applied by a dedicated pure-Exsecutor judge binary. Each judge:

- Reads only standard input (`< config`) and writes its verdict to standard output.
- Enforces a closed allowlist of keys/directives, strict value bounds, and a 64 KiB size cap.
- Makes **only three Linux syscalls** (`read`, `write`, `exit_group`) in its freestanding `fasmg` build.
- Cross-compiles to static `riscv64` from committed portable C11 (`.gen.c`) with byte-identical output.
- Exits `0` on accept, `1` on reject, `2` on oversize input (`> 65536` bytes).

## Summary

| Judge | Config | Accept cases | Reject cases |
|---|---|---:|---:|
HDR

  for kind in conf firewall sshd sshd-firstboot sysctl doas cmdline demod rtaudio limits board audio; do
    bin="$(bin_for "$kind")"
    bname="$(basename "$bin")"
    ac=$(find "$REPO_ROOT/tests/judges/$kind/accept" -maxdepth 1 -type f | wc -l | tr -d " ")
    rc=$(find "$REPO_ROOT/tests/judges/$kind/reject" -maxdepth 1 -type f | wc -l | tr -d " ")
    printf '| `%s` | `%s` | %s | %s |\n' "$bname" "$(cfg_for "$kind")" "$ac" "$rc"
  done

  for kind in conf firewall sshd sshd-firstboot sysctl doas cmdline demod rtaudio limits board audio; do
    bin="$(bin_for "$kind")"
    bname="$(basename "$bin")"
    printf '\n## `%s` (`%s`)\n\n' "$bname" "$(cfg_for "$kind")"
    for f in "$REPO_ROOT/tests/judges/$kind/reject"/*; do
      [ -f "$f" ] || continue
      cname="$(basename "$f" .conf)"
      out="$("$bin" < "$f" 2>&1 || true)"
      printf '### Reject: `%s`\n\n' "$cname"
      printf 'Input:\n```text\n'
      cat "$f"
      printf '```\n\nJudge output (exit 1):\n```text\n%s\n```\n\n' "$out"
    done
  done
} > "$tmp"

if [ "$CHECK" -eq 1 ]; then
  if ! diff -u "$OUT" "$tmp"; then
    echo "docs/JUDGES.md is out of date; run scripts/monarchy-gen-judges-doc.sh" >&2
    exit 1
  fi
  echo "docs/JUDGES.md is up to date."
else
  cp "$tmp" "$OUT"
  echo "Wrote $OUT ($(wc -l < "$OUT") lines)."
fi
