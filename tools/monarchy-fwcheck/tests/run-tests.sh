#!/usr/bin/env bash
# tools/monarchy-fwcheck/tests/run-tests.sh -- test suite for monarchy-fwcheck.
set -euo pipefail

BIN="${1:?usage: run-tests.sh <monarchy-fwcheck-bin>}"
REF="${REF:-}"
SYSCALL_AUDIT="${SYSCALL_AUDIT:-}"
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/../../.." && pwd)"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/monarchy-fwcheck-tests.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0

case_text() {
  local name="$1" text="$2"
  printf '%b' "$text" > "$WORK/$name"
  printf '%s' "$WORK/$name"
}

check() {
  local desc="$1" want_rc="$2" file="$3" want_sub="$4"
  local out rc=0
  out="$("$BIN" < "$file" 2>&1)" || rc=$?
  if (( rc != want_rc )); then
    printf '  [FAIL] %s: expected exit %d, got %d (out: %s)\n' "$desc" "$want_rc" "$rc" "$out"
    fail=$((fail + 1))
    return 0
  fi
  if [[ -n "$want_sub" ]] && ! grep -Fq -- "$want_sub" <<< "$out"; then
    printf '  [FAIL] %s: missing %r in output: %s\n' "$desc" "$want_sub" "$out"
    fail=$((fail + 1))
    return 0
  fi
  if [[ -n "$REF" && -x "$REF" ]]; then
    local rout rrc=0
    rout="$("$REF" < "$file" 2>&1)" || rrc=$?
    if (( rrc != rc )) || [[ "$rout" != "$out" ]]; then
      printf '  [FAIL] %s: C11 vs fasmg .ref mismatch (rc %d vs %d)\n' "$desc" "$rc" "$rrc"
      fail=$((fail + 1))
      return 0
    fi
  fi
  printf '  [ok]   %s\n' "$desc"
  pass=$((pass + 1))
}

# --- valid configs ---
check "repo etc/monarchy/firewall.conf" 0 "$REPO_ROOT/etc/monarchy/firewall.conf" "OK (7 assignments)"
check "empty file" 0 "$(case_text empty "")" "OK (0 assignments)"
check "custom ports and ranges" 0 "$(case_text ports 'ALLOW_TCP_PORTS="22 80 443 8000-8010"\nALLOW_UDP_PORTS="51820 60000-61000"\nALLOW_ICMP="yes"\nLOG_DROPPED="no"\nSTRICT_OUTBOUND="yes"\nALLOW_OUT_TCP_PORTS="443 65535"\nALLOW_OUT_UDP_PORTS="1-1"\n')" "OK (7 assignments)"
check "trailing comment and whitespace" 0 "$(case_text trail '  ALLOW_TCP_PORTS = "22 443" # ssh + https\n')" "OK (1 assignments)"
check "no trailing newline" 0 "$(case_text nonl 'ALLOW_ICMP="no"')" "OK (1 assignments)"

# --- closed allowlist ---
check "unknown key rejected" 1 "$(case_text unk 'ALLOW_SSH="yes"\n')" "line 1, column 1: unknown key"
check "typo key rejected" 1 "$(case_text typo 'ALLOW_TCP_PORT="22"\n')" "line 1, column 1: unknown key"

# --- boolean validation ---
check "bad bool true" 1 "$(case_text btrue 'ALLOW_ICMP="true"\n')" "invalid boolean value"
check "bad bool 1" 1 "$(case_text b1 'LOG_DROPPED="1"\n')" "invalid boolean value"
check "bad bool empty" 1 "$(case_text bemp 'STRICT_OUTBOUND=""\n')" "invalid boolean value"
check "bad bool YES uppercase" 1 "$(case_text byes 'ALLOW_ICMP="YES"\n')" "invalid boolean value"

# --- port & range validation ---
check "port 0 rejected" 1 "$(case_text p0 'ALLOW_TCP_PORTS="0"\n')" "invalid port"
check "leading zero port 022 rejected" 1 "$(case_text p022 'ALLOW_TCP_PORTS="022"\n')" "invalid port"
check "port 65536 rejected" 1 "$(case_text p65536 'ALLOW_TCP_PORTS="65536"\n')" "invalid port"
check "port 999999 rejected" 1 "$(case_text pbig 'ALLOW_UDP_PORTS="999999"\n')" "invalid port"
check "inverted range 443-80 rejected" 1 "$(case_text pinv 'ALLOW_TCP_PORTS="443-80"\n')" "inverted port range"
check "range with leading zero rejected" 1 "$(case_text pr0 'ALLOW_TCP_PORTS="80-0443"\n')" "invalid port range end"
check "range missing end rejected" 1 "$(case_text prmiss 'ALLOW_TCP_PORTS="80-"\n')" "invalid port range end"
check "range multiple hyphens rejected" 1 "$(case_text pr2 'ALLOW_TCP_PORTS="80-443-8080"\n')" "multiple hyphens"
check "non-numeric port rejected" 1 "$(case_text palpha 'ALLOW_TCP_PORTS="ssh"\n')" "invalid port"
check "comma rejected in strict space list" 1 "$(case_text pcomma 'ALLOW_TCP_PORTS="22,80"\n')" "invalid port"

# --- syntax & injection ---
check "shell injection rejected" 1 "$(case_text inj 'ALLOW_TCP_PORTS="22 }; drop"\n')" "shell metacharacter"
# shellcheck disable=SC2016
check "command substitution rejected" 1 "$(case_text sub 'ALLOW_TCP_PORTS="$(id)"\n')" "shell metacharacter"
check "unquoted value rejected" 1 "$(case_text unq 'ALLOW_ICMP=yes\n')" "unquoted value"
check "unclosed quote rejected" 1 "$(case_text uncl 'ALLOW_ICMP="yes\n')" "unclosed quote"
check "duplicate key rejected" 1 "$(case_text dup 'ALLOW_ICMP="yes"\nALLOW_ICMP="no"\n')" "duplicate key (first set on line 1)"
check "CRLF rejected" 1 "$(case_text crlf 'ALLOW_ICMP="yes"\r\n')" "carriage return"
printf 'ALLOW_ICMP="y\0es"\n' > "$WORK/nul"
check "NUL byte rejected" 1 "$WORK/nul" "NUL byte"

# --- 64 KiB size limit ---
head -c 65536 /dev/zero | tr '\0' '\n' > "$WORK/max64k"
check "exactly 64 KiB blank lines" 0 "$WORK/max64k" "OK (0 assignments)"
head -c 65537 /dev/zero | tr '\0' '\n' > "$WORK/over64k"
check "64 KiB + 1 byte rejected" 2 "$WORK/over64k" "input larger than 65536 bytes"

# --- freestanding syscall audit ---
if [[ -n "$REF" && -x "$REF" && -n "$SYSCALL_AUDIT" && -x "$SYSCALL_AUDIT" ]]; then
  echo "Running syscall-audit on $REF..."
  if "$SYSCALL_AUDIT" "$REF" --allow read,write,exit_group; then
    printf '  [ok]   syscall-audit (.ref uses only read, write, exit_group)\n'
    pass=$((pass + 1))
  else
    printf '  [FAIL] syscall-audit on %s\n' "$REF"
    fail=$((fail + 1))
  fi
fi

echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
