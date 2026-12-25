#!/usr/bin/env bash
# tests/audio-routing-test.sh -- unit tests for rc.audio, demod-autolink,
# and monarchy-audiocheck fail-closed + cross-file gates.
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RC_AUDIO="$REPO_ROOT/etc/rc.d/rc.audio"
AUTOLINK="$REPO_ROOT/scripts/demod-autolink"
JUDGE_DIR="$REPO_ROOT/tools/monarchy-judges/build"

make -C "$REPO_ROOT/tools/monarchy-judges" build-from-c >/dev/null

TMP="$(mktemp -d /tmp/monarchy-audio-test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()  { printf "  [PASS] %s\n" "$1"; PASS=$((PASS + 1)); }
bad() { printf "  [FAIL] %s\n" "$1" >&2; FAIL=$((FAIL + 1)); }

# Build fake bin dir with stub jackd, jack_wait, jack_lsp, jack_connect, demod-rt-pinned, taskset
FAKEBIN="$TMP/bin"
mkdir -p "$FAKEBIN"
cp "$AUTOLINK" "$FAKEBIN/demod-autolink"
chmod 0755 "$FAKEBIN/demod-autolink"

cat > "$FAKEBIN/jackd" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE_STATE/jackd.args"
sleep 60
EOF
cat > "$FAKEBIN/jack_wait" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$FAKEBIN/demod-rt-pinned" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE_STATE/demod.args"
sleep 60
EOF
cat > "$FAKEBIN/jack_lsp" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "-c" ]; then
  cat "$FAKE_STATE/jack.conns"
else
  cat "$FAKE_STATE/jack.ports"
fi
EOF
cat > "$FAKEBIN/jack_connect" <<'EOF'
#!/bin/sh
printf "%s -> %s\n" "$1" "$2" >> "$FAKE_STATE/jack.connect.log"
# Record connection into jack.conns so subsequent jack_lsp -c sees it
printf "%s\n   %s\n%s\n   %s\n" "$1" "$2" "$2" "$1" >> "$FAKE_STATE/jack.conns"
EOF
cat > "$FAKEBIN/taskset" <<'EOF'
#!/bin/sh
# Accept taskset -c <cpus> <cmd...>
if [ "${1:-}" = "-c" ]; then shift 2; fi
exec "$@"
EOF
chmod 0755 "$FAKEBIN"/*

setup_case() {
  local name="$1"
  CASE_DIR="$TMP/$name"
  export FAKE_STATE="$CASE_DIR/state"
  export MONARCHY_PROC_ROOT="$CASE_DIR/proc"
  export MONARCHY_SYSFS_ROOT="$CASE_DIR/sys"
  export MONARCHY_RUN_DIR="$CASE_DIR/run"
  export MONARCHY_LKG_DIR="$CASE_DIR/lkg"
  export MONARCHY_DEFAULTS_DIR="$CASE_DIR/defaults"
  export MONARCHY_JUDGE_DIR="$JUDGE_DIR"
  export MONARCHY_JUDGE_LIB="$REPO_ROOT/scripts/monarchy-judge-lib.sh"
  export MONARCHY_AUDIO_CONF="$CASE_DIR/audio.conf"
  export MONARCHY_DEMOD_CONF="$CASE_DIR/demod.conf"
  export MONARCHY_RTAUDIO_CONF="$CASE_DIR/rtaudio.conf"
  export MONARCHY_AUDIO_NO_SU="1"
  mkdir -p "$FAKE_STATE" "$MONARCHY_PROC_ROOT/asound" "$MONARCHY_SYSFS_ROOT/class/sound" "$MONARCHY_RUN_DIR" "$MONARCHY_LKG_DIR" "$MONARCHY_DEFAULTS_DIR"
  cp "$REPO_ROOT/etc/monarchy/audio.conf" "$MONARCHY_AUDIO_CONF"
  cp "$REPO_ROOT/etc/monarchy/audio.conf" "$MONARCHY_DEFAULTS_DIR/audio.conf"
  cp "$REPO_ROOT/etc/monarchy/demod.conf" "$MONARCHY_DEMOD_CONF"
  cp "$REPO_ROOT/etc/monarchy/rtaudio.conf" "$MONARCHY_RTAUDIO_CONF"
  sed -i 's/AUDIO_WAIT_SECS="5"/AUDIO_WAIT_SECS="0"/' "$MONARCHY_AUDIO_CONF"
  printf "system:capture_1\nsystem:capture_2\nsystem:playback_1\nsystem:playback_2\ndemod-rt:in_L\ndemod-rt:in_R\ndemod-rt:out_L\ndemod-rt:out_R\n" > "$FAKE_STATE/jack.ports"
  cp "$FAKE_STATE/jack.ports" "$FAKE_STATE/jack.conns"
}

add_fake_usb_card() {
  local n="$1" id="$2" name="$3" usbid="$4" rates="$5" mode="${6:-duplex}"
  local d="$MONARCHY_PROC_ROOT/asound/card$n"
  mkdir -p "$d"
  printf "%s\n" "$id" > "$d/id"
  printf "%s\n" "$usbid" > "$d/usbid"
  {
    printf "%s at usb-0000:00:01.0-1, high speed : USB Audio\n\n" "$name"
    if [ "$mode" = "duplex" ] || [ "$mode" = "playback" ]; then
      printf "Playback:\n  Status: Stop\n  Interface 1\n    Altset 1\n    Format: S32_LE\n    Channels: 2\n    Rates: %s\n\n" "$rates"
    fi
    if [ "$mode" = "duplex" ] || [ "$mode" = "capture" ]; then
      printf "Capture:\n  Status: Stop\n  Interface 2\n    Altset 1\n    Format: S32_LE\n    Channels: 2\n    Rates: %s\n" "$rates"
    fi
  } > "$d/stream0"
}

echo "=== MonarchyOS USB audio routing unit tests ==="

# Test 1: No USB audio device -> exits 0, does not start jackd
setup_case t1_nodev
out="$(PATH="$FAKEBIN:$PATH" "$RC_AUDIO" start 2>&1)"
if printf "%s" "$out" | grep -q "no USB audio device found" && [ ! -f "$MONARCHY_RUN_DIR/monarchy-audio.pid" ]; then
  ok "No-device: logs cleanly, exits 0, does not start jackd"
else
  bad "No-device unexpected output: $out"
fi

# Test 2: Skip non-USB card0, pick USB card1, wire 2 in / 2 out
setup_case t2_select_first_usb
mkdir -p "$MONARCHY_PROC_ROOT/asound/card0"
printf "Onboard\n" > "$MONARCHY_PROC_ROOT/asound/card0/id"
add_fake_usb_card 1 "Scarlett2i2" "Focusrite Scarlett 2i2" "1235:8210" "44100, 48000, 96000" duplex
out="$(PATH="$FAKEBIN:$PATH" "$RC_AUDIO" start 2>&1)"
if printf "%s" "$out" | grep -q "Focusrite Scarlett 2i2.*hw:1.*48000 Hz / 64x2 = 2.67 ms.*demod-rt wired 2 in / 2 out" && grep -q -- "-d hw:1 -r 48000 -p 64 -n 2" "$FAKE_STATE/jackd.args"; then
  ok "First-USB selection: skipped non-USB card0, started jackd on hw:1, wired 2 in / 2 out"
else
  bad "First-USB selection failed: $out | args=$(cat "$FAKE_STATE/jackd.args" 2>/dev/null || true)"
fi
PATH="$FAKEBIN:$PATH" "$RC_AUDIO" stop >/dev/null 2>&1

# Test 3: Match by usbid (case-insensitive) picks card2 over card1
setup_case t3_usbid_match
add_fake_usb_card 1 "GenericUSB" "Generic USB" "0d8c:0014" "48000" duplex
add_fake_usb_card 2 "Scarlett2i2" "Focusrite Scarlett 2i2" "1235:8210" "48000, 96000" duplex
sed -i 's/AUDIO_DEVICE_MATCH=""/AUDIO_DEVICE_MATCH="usbid 1235:8210"/' "$MONARCHY_AUDIO_CONF"
out="$(PATH="$FAKEBIN:$PATH" "$RC_AUDIO" start 2>&1)"
if printf "%s" "$out" | grep -q "hw:2"; then
  ok "USBID match: selected card2 (usbid 1235:8210) over card1"
else
  bad "USBID match failed: $out"
fi
PATH="$FAKEBIN:$PATH" "$RC_AUDIO" stop >/dev/null 2>&1

# Test 4: Unsupported rate fallback + playback-only (-P hw:N)
setup_case t4_rate_fallback_playback_only
add_fake_usb_card 0 "QemuUSB" "QEMU USB Audio" "46f4:0002" "44100, 48000" playback
printf "system:playback_1\nsystem:playback_2\ndemod-rt:in_L\ndemod-rt:in_R\ndemod-rt:out_L\ndemod-rt:out_R\n" > "$FAKE_STATE/jack.ports"
cp "$FAKE_STATE/jack.ports" "$FAKE_STATE/jack.conns"
sed -i 's/AUDIO_RATE="48000"/AUDIO_RATE="192000"/' "$MONARCHY_AUDIO_CONF"
out="$(PATH="$FAKEBIN:$PATH" "$RC_AUDIO" start 2>&1)"
if printf "%s" "$out" | grep -q "falling back to 48000 Hz" && grep -q -- "-P hw:0 -r 48000" "$FAKE_STATE/jackd.args" && printf "%s" "$out" | grep -q "0 in / 2 out"; then
  ok "Rate fallback + playback-only: fell back 192000->48000 Hz, used -P hw:0, wired 0 in / 2 out"
else
  bad "Rate fallback/playback-only failed: $out | args=$(cat "$FAKE_STATE/jackd.args" 2>/dev/null || true)"
fi
PATH="$FAKEBIN:$PATH" "$RC_AUDIO" stop >/dev/null 2>&1

# Test 5: demod-autolink never overrides existing manual routing
setup_case t5_manual_routing
printf "system:capture_1\nsystem:capture_2\nsystem:playback_1\nsystem:playback_2\ndemod-rt:in_L\ndemod-rt:in_R\ndemod-rt:out_L\n   custom:in_1\ndemod-rt:out_R\n" > "$FAKE_STATE/jack.conns"
PATH="$FAKEBIN:$PATH" "$AUTOLINK" --backend jack --once
if ! grep -q "demod-rt:out_L -> system:playback_1" "$FAKE_STATE/jack.connect.log" && grep -q "demod-rt:out_R -> system:playback_2" "$FAKE_STATE/jack.connect.log" && grep -q "system:capture_1 -> demod-rt:in_L" "$FAKE_STATE/jack.connect.log"; then
  ok "Autolink manual-routing preservation: left demod-rt:out_L untouched, wired remaining 3 ports"
else
  bad "Autolink clobbered manual routing: $(cat "$FAKE_STATE/jack.connect.log" 2>/dev/null || true)"
fi

# Test 6: Hotplug add is idempotent; hotplug remove stops jackd cleanly
setup_case t6_hotplug
add_fake_usb_card 1 "Scarlett2i2" "Focusrite Scarlett 2i2" "1235:8210" "48000" duplex
PATH="$FAKEBIN:$PATH" "$RC_AUDIO" hotplug add >/dev/null 2>&1
pid1="$(cat "$MONARCHY_RUN_DIR/monarchy-audio.pid")"
PATH="$FAKEBIN:$PATH" "$RC_AUDIO" hotplug add >/dev/null 2>&1
pid2="$(cat "$MONARCHY_RUN_DIR/monarchy-audio.pid")"
if [ -n "$pid1" ] && [ "$pid1" = "$pid2" ]; then
  ok "Hotplug idempotence: duplicate add kept same jackd pid ($pid1)"
else
  bad "Hotplug idempotence failed: pid1=$pid1 pid2=$pid2"
fi
rm -rf "$MONARCHY_PROC_ROOT/asound/card1"
out="$(PATH="$FAKEBIN:$PATH" "$RC_AUDIO" hotplug remove 2>&1)"
if [ ! -f "$MONARCHY_RUN_DIR/monarchy-audio.pid" ] && printf "%s" "$out" | grep -q "removed; stopping jackd"; then
  ok "Hotplug remove: stopped jackd cleanly and cleared pid/card files"
else
  bad "Hotplug remove failed: $out"
fi

# Test 7: Fail-closed on poisoned audio.conf (falls back to LKG) and cross-file prio conflict
setup_case t7_failclosed
add_fake_usb_card 1 "Scarlett2i2" "Focusrite Scarlett 2i2" "1235:8210" "48000" duplex
PATH="$FAKEBIN:$PATH" "$RC_AUDIO" start >/dev/null 2>&1
PATH="$FAKEBIN:$PATH" "$RC_AUDIO" stop >/dev/null 2>&1
# Now poison audio.conf with root user; judge rejects and falls back to saved LKG
printf "AUDIO_USER=\"root\"\n" > "$MONARCHY_AUDIO_CONF"
out="$(PATH="$FAKEBIN:$PATH" "$RC_AUDIO" start 2>&1)"
if printf "%s" "$out" | grep -q "REJECTED" && printf "%s" "$out" | grep -q "hw:1"; then
  ok "Fail-closed LKG: rejected AUDIO_USER=root and fell back to saved LKG"
else
  bad "Fail-closed LKG failed: $out"
fi
PATH="$FAKEBIN:$PATH" "$RC_AUDIO" stop >/dev/null 2>&1
# Cross-file priority check: AUDIO_JACK_PRIO=75 >= DEMOD_RT_PRIO=70 -> REFUSED
cp "$REPO_ROOT/etc/monarchy/audio.conf" "$MONARCHY_AUDIO_CONF"
sed -i 's/AUDIO_JACK_PRIO="70"/AUDIO_JACK_PRIO="75"/' "$MONARCHY_AUDIO_CONF"
sed -i 's/DEMOD_RT_PRIO="80"/DEMOD_RT_PRIO="70"/' "$MONARCHY_DEMOD_CONF"
if out="$(PATH="$FAKEBIN:$PATH" "$RC_AUDIO" start 2>&1)"; then
  bad "Cross-file prio check should have refused: $out"
else
  if printf "%s" "$out" | grep -q "must be strictly below DEMOD_RT_PRIO"; then
    ok "Cross-file prio gate: refused AUDIO_JACK_PRIO=75 >= DEMOD_RT_PRIO=70"
  else
    bad "Cross-file prio gate wrong error: $out"
  fi
fi

echo "Summary: passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
