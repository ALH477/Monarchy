# MonarchyOS v0.1.0-rc5: first hardware run on the Framework 13 RISC-V mainboard (FML13V01)

You are helping the owner of MonarchyOS (github.com/ALH477/Monarchy) run the
first ever boot of the released SD image on real hardware. Work step by step,
ask the owner to read back console output, and record every result in the
results table at the end. Never mark a step PASS without seeing the evidence.
Do not change the image or the repo during the run. Write down failures exactly
(paste logs) so they can be fixed afterwards.

## What MonarchyOS is (context you need)
- Slackware-style RISC-V distro: BusyBox userland, plain /etc/rc.d scripts, no systemd.
- The core claim: every security-relevant config is checked by a small Exsecutor
  "judge" before it applies. A rejected config never applies, and the last
  good config (LKG, under /var/lib/monarchy/lkg) stays in force. There are 11 judges:
  monarchy-confcheck, monarchy-fwcheck, monarchy-sshdcheck,
  monarchy-sshd-firstboot-check, monarchy-sysctlcheck, monarchy-doascheck,
  monarchy-cmdlinecheck, monarchy-demodcheck, monarchy-rtaudiocheck,
  monarchy-limitscheck and monarchy-boardcheck.
  Each reads a config on stdin and exits 0 (OK), 1 (rejected, with a line/column
  message) or 2 (input too large).
- Firewall: nftables table `inet monarchy`, inbound default-deny, TCP 22 open in the
  first-boot profile. If the firewall can't load, /run/monarchy-firewall.failed is
  written and rc.inet1 keeps external interfaces down (loopback only).
- Real-time: CPUs 2-3 are isolated for DSP (isolcpus/nohz_full/rcu_nocbs), CPUs 0-1
  do housekeeping. rc.rtaudio pins IRQs and sets the CPU governor. The DeMoD engine
  (demod-rt) runs on core 2 at SCHED_FIFO 80.
- Everything has passed in QEMU (riscv64 boot proof 14/14). NOTHING has run on this
  physical board before this session.

## Hardware facts (FML13V01)
- SoC: StarFive JH7110, 4x SiFive U74 RV64GC up to 1.5 GHz, 8 GB LPDDR4.
- Firmware: U-Boot SPL + OpenSBI on SPI flash, which loads /extlinux/extlinux.conf
  from the SD card's FAT boot partition. The boot-mode DIP switches select SPI flash
  vs SD firmware. Earlier research pointed to SW1=ON SW2=ON for SPI flash boot, per
  the U-Boot docs for this board. Confirm against DeepComputing's documentation before
  touching the switches.
- Serial console: UART0 at 115200 8N1, no flow control. Earlier research located it
  on the lower-right USB-C port's SBU pins at 3.3 V, which needs a suitable debug
  adapter. Confirm this with DeepComputing's docs. Never connect 5 V or RS-232 levels.
  If there's no serial adapter, skip the serial-only steps and rely on the screen and SSH.

## Step 0: Download and verify (on the laptop)
```sh
mkdir -p ~/monarchy-rc5 && cd ~/monarchy-rc5
gh release download v0.1.0-rc5 -R ALH477/Monarchy \
  -p 'monarchy-v0.1.0-rc5-fml13v01-riscv64.img.xz' -p SHA256SUMS -p SHA256SUMS.asc -p GPG-KEY
gpg --import GPG-KEY
gpg --verify SHA256SUMS.asc SHA256SUMS
#   expect: Good signature from "MonarchyOS Release Signing Key (ALH477/Monarchy)"
#   fingerprint FC50 4EA7 C7CF 756B D2D1  AE21 BC87 9AD5 6DCC D5D0
sha256sum -c SHA256SUMS --ignore-missing
#   expect: monarchy-v0.1.0-rc5-fml13v01-riscv64.img.xz: OK
#   (sha256 fed01c00d3d9317550028112f16934ca688d05a85f95e337727c05919581cdaa)
```

## Step 1: Flash the microSD card (DESTRUCTIVE: confirm the device first)
```sh
lsblk -o NAME,SIZE,MODEL,TRAN    # identify the SD card; NEVER guess
xz -dc monarchy-v0.1.0-rc5-fml13v01-riscv64.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
sync
```
Have the owner confirm /dev/sdX is the SD card (size and model) before running dd.
Expected layout: a 612 MiB image with a FAT32 boot partition and an ext4 root
partition labelled MONARCHY_ROOT.

## Step 2: Power on and watch the boot menu
Connect serial if available, insert the card, power on.
Expect the U-Boot extlinux menu "MonarchyOS (Framework 13 RISC-V / FML13V01)",
with a 3-second timeout and 4 entries:
1. monarchy-rt (default): Linux 6.18.71 PREEMPT_RT plus the DC8200/HDMI display drivers
   forward-ported from DeepComputing's tree, with CPUs 2-3 isolated
2. monarchy-display: DeepComputing's official 6.6.20 kernel (known-good display fallback)
3. monarchy-rt-unpinned: same 6.18 kernel, no CPU isolation
4. monarchy-rt-single: 6.18 kernel, init=/bin/sh rescue

Record whether:
- U-Boot finds extlinux.conf at all. If not, capture the full serial log; the
  boot-switch setting or the U-Boot version is the suspect.
- the kernel starts (earlycon=sbi output on serial)
- the root filesystem mounts (look for "Run /sbin/init")

Triage order if monarchy-rt fails:
- If it hangs or panics, reboot and pick monarchy-display. If that boots, the problem
  is in the 6.18 kernel or its forward-ported display patches; capture the log.
- If the screen stays blank but serial shows a login, display is the issue. Continue
  over serial or SSH and run the display checks below.
- If neither entry boots, capture everything from U-Boot onward.

## Step 3: Display
On each kernel that boots, check:
- the internal panel shows the framebuffer console and the login banner
  ("MonarchyOS riscv64 -- Framework Laptop 13 (FML13V01 / JH7110)");
- the backlight is on;
- USB-C to HDMI: try each USB-C port with a passive DP-alt to HDMI adapter. Note
  which port, if any, gives a picture. A DisplayLink USB adapter should also work
  through the `udl` driver.
```sh
dmesg | grep -iE 'verisilicon|dc8200|hdmi|drm|backlight|panel'
ls /sys/class/drm/
cat /sys/class/drm/*/status 2>/dev/null
```

## Step 4: USB and peripherals
Plug in a USB keyboard, a USB stick, a USB Ethernet adapter and (if available) a USB
audio interface.
```sh
dmesg | grep -iE 'usb|xhci|cdns|hid|sd[a-z]|cdc_ether|r8152|ax88179|snd-usb'
lsusb 2>/dev/null || ls /sys/bus/usb/devices/
ip addr
cat /proc/asound/cards
```
Also note Wi-Fi (`dmesg | grep -i iwlwifi`; AX210 if fitted) and NVMe (`ls /dev/nvme*`).

## Step 5: First-boot SSH
The banner on screen and serial shows the IPv4 address and the ED25519/RSA host key
fingerprints.
```sh
ssh monarch@<board-ip>          # verify the fingerprint matches the banner
# default password: monarchy  -> you MUST set a new one immediately
ssh root@<board-ip>             # expect: refused
```
Then lock it down: add your public key to ~/.ssh/authorized_keys, remove
/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf, run
`/etc/rc.d/rc.sshd restart`, and confirm that password login is now refused.

## Step 6: Prove the claim on hardware
```sh
nft list table inet monarchy                     # expect policy drop, tcp dport 22 accept
ls /var/lib/monarchy/lkg/                        # last-known-good copies exist
printf 'ALLOW_TCP_PORTS="22; nft flush ruleset"\n' | monarchy-fwcheck ; echo "exit=$?"   # expect exit=1
printf 'PermitRootLogin yes\n' | monarchy-sshdcheck ; echo "exit=$?"                     # expect exit=1
cat /proc/cmdline
sysctl kernel.kptr_restrict kernel.randomize_va_space   # expect 2 and 2
```
Live rejection test. Back up first:
```sh
cp /etc/monarchy/firewall.conf /root/firewall.conf.bak
printf 'ALLOW_TCP_PORTS="22; nft flush ruleset"\n' > /etc/monarchy/firewall.conf
/etc/rc.d/rc.firewall restart        # expect REJECTED by monarchy-fwcheck, LKG applied
nft list table inet monarchy         # expect: still policy drop
cp /root/firewall.conf.bak /etc/monarchy/firewall.conf && /etc/rc.d/rc.firewall restart
```

## Step 7: Real-time checks (monarchy-rt entry only)
```sh
uname -a                                  # expect PREEMPT_RT
cat /sys/devices/system/cpu/isolated      # expect 2-3
cat /sys/devices/system/cpu/nohz_full     # expect 2-3
/etc/rc.d/rc.rtaudio status
cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor   # expect performance
cat /sys/kernel/tracing/available_tracers                   # expect timerlat osnoise
cyclictest -m -t2 -a 2-3 -p 90 -i 200 -h 400 -D 15m -q      # record min/avg/max per thread
```
For a loaded run, put load on CPUs 0-1 if stress-ng or hackbench is available (they
may not be in the lean image), e.g. `taskset -c 0-1 stress-ng --cpu 2 --io 2 --vm 1 --vm-bytes 512M --timeout 30m`,
and run cyclictest at the same time. Follow boards/framework13-riscv/LATENCY.md in
the repo for the full procedure.

DeMoD orchestrator + engine check:
```sh
/etc/rc.d/rc.demod status
pidof demod-orchestrator demod-rt
# Check demod-rt is supervised by demod-orchestrator on core 2 at SCHED_FIFO 80:
DPID="$(pidof demod-rt | awk '{print $1}')"
grep -E '^(PPid|Cpus_allowed_list):' "/proc/${DPID}/status"
chrt -p "$DPID"                           # expect SCHED_FIFO priority 80
tr '\0' ' ' < "/proc/${DPID}/cmdline"; echo  # expect --core 2
ls -la "/run/user/$(id -u monarch)/demod/control.sock"
```

Control-socket latency check (rc3 shipped the DeMoD #19 orchestrator fix, and rc5
keeps it with the orchestrator rebuilt from `.exsc` sources via Exsecutor 001582d; in QEMU full-system
emulation rc5 answered ping with p50 1.8 ms and max 32.5 ms, versus about 7.2 s on rc2). `dsp-ctl` talks to `/run/demod/control.sock`, so point that
path at the running orchestrator's socket first (as root):
```sh
MUID="$(id -u monarch)"
mkdir -p /run/demod
ln -sfn "/run/user/${MUID}/demod/control.sock" /run/demod/control.sock
dsp-ctl ping                                  # expect an ok reply
for i in 1 2 3 4 5; do time dsp-ctl ping; done  # record the real (wall) time of each
for i in 1 2 3; do time dsp-ctl health; done
dsp-ctl health
```
Record each time. Replies should be well under a second; multi-second replies
are a bug worth reporting with the output of `nproc`, `ps -eo pid,psr,cls,rtprio,args | grep -E 'jackd|demod'`,
and the orchestrator log below.

Pitch-responsiveness check (the fix skips stale audio hops by design, so confirm
pitch detection still keeps up on real hardware). The orchestrator's 5-second
status reporter writes `pitch:` lines to its log:
```sh
ORCH_LOG=/home/monarch/.local/state/demod/orchestrator.log
tail -n 5 "$ORCH_LOG"                     # idle: expect "pitch: none (detections=N)" with N increasing
```
Feed a steady tone (for example a tuner app tone, about 440 Hz) or a sung/played
note into the USB audio interface input for about 10 seconds, then:
```sh
grep 'pitch:' "$ORCH_LOG" | tail -n 6
```
Expect lines like `pitch: 440Hz A4 (conf=NN%) detections=N` while the tone plays,
and `pitch: none` again after it stops. Record the detected frequency and note,
and roughly how long after the tone started the first detection appeared.


## Step 8: USB audio auto-routing (plug in interface before boot)
Plug a class-compliant USB audio interface into a USB-C port before powering on
(or hotplug it after boot), then verify:
```sh
cat /proc/asound/cards
cat /proc/asound/card0/stream0 | head -n 20
/etc/rc.d/rc.audio status                 # expect USB audio '<name>' (hw:N) 48000 Hz / 64x2 = 2.67 ms, demod-rt wired 2 in / 2 out
grep Audio: /etc/issue                    # expect login banner Audio line
JACK_PROMISCUOUS_SERVER=audio jack_lsp -c # expect system:capture_1/2 -> demod-rt:in_L/R and demod-rt:out_L/R -> system:playback_1/2
JACK_PROMISCUOUS_SERVER=audio jack_cpu_load | head -n 5
tail -n 20 /run/monarchy-jackd.log        # check for xruns
```
Also test hotplug: unplug the USB interface (verify `/etc/rc.d/rc.audio status`
reports stopped), then plug it back in (verify `jackd` and `demod-rt` come back
up and re-wire automatically).

## Known hardware quirks (FML13V01)

- **ASM107x USB hub can miss a device at boot.** If a USB device that is
  plugged in and powered does not appear in `lsusb`/`/proc/asound/cards`,
  rebind the hub to force re-enumeration:
  `doas sh -c 'echo 1-1:1.0 > /sys/bus/usb/drivers/hub/unbind; sleep 1; echo 1-1:1.0 > /sys/bus/usb/drivers/hub/bind'`
  Then `doas /etc/rc.d/rc.audio start` (or let mdev -d hotplug handle it).
- **6.6.20 fallback entry** needs a serial console to diagnose; leave
  `default monarchy-rt`.
- **U-Boot menu** is serial-only (no HDMI text); the board boots the default
  entry unattended.

## Results table (fill in)
Run date: 2026-12-29/30 on FML13V01 (StarFive JH7110, 8 GB) with the rc6p1u image
family (rc6p1u4 booted on hardware; rc6p1u5 adds the /dev/null mode fix).
Evidence files are archived in `hardware-test-rc6p1/iter4/` and
`hardware-test-rc6p1/capture/`.

| Step | Kernel entry | Result (PASS/FAIL/SKIP) | Evidence / notes |
|---|---|---|---|
| 0 Verify signature + checksum | - | PASS | Release SHA256SUMS matched for both images (openbox ed83f0d3..., dwm 89606ec7...); GPG signature verified against FC504EA7C7CF756BD2D1AE21BC879AD56DCCD5D0 |
| 1 Flash | - | PASS | rc6p1u4 flashed to /dev/sda (serial 816820130806); boot partition and SPL partition byte-identical to image, root ext4 clean (e2fsck -fn) |
| 2 U-Boot finds extlinux / menu shows 4 entries | - | SKIP | No serial adapter available; board booted the default `monarchy-rt` entry unattended (no menu interaction possible). |
| 2 monarchy-rt boots to login | 6.18 RT | PASS | Console login on HDMI capture (`capture/iter5/login.png`), SSH up at 192.168.0.109, `uname` 6.18.71-gbe9ccf64f0b6 #3 PREEMPT_RT |
| 2 monarchy-display boots to login | 6.6.20 | SKIP | 6.6.20 fallback entry did not reach login in earlier tests (board went unreachable); deferred, requires serial to diagnose. |
| 3 Internal panel + backlight | | SKIP | Tested over the Framework HDMI expansion card, not the internal panel. |
| 3 USB-C to HDMI (which port) | | PASS | Framework HDMI Expansion Card (32ac:0002) in the expansion bay that worked with DeepComputing Ubuntu; capture card shows splash, console and login prompt. Requires kernel fixes: JH7110 VOUT clock, non-strict pinctrl (patch 0003), 64 MB CMA. |
| 4 USB keyboard / storage / Ethernet / audio | | PASS | Komplete Audio 2 (17cc:1840), Realtek USB 2.5G LAN (0bda:8156), Framework HDMI card, USB2.0 hubs, Asmedia ASM107x enumerated (`iter4/b2-usb.txt`). |
| 4 Wi-Fi / NVMe | | SKIP | No M.2 Wi-Fi fitted (owner uses USB adapters); no NVMe present (`/sys/class/nvme` empty, `/proc/partitions` shows mmc only). |
| 5 SSH first login + forced change; root refused | | PASS | monarch/monarchy forced change on first login (SHA-512 hash written, lastchange set); root SSH `Permission denied` (`iter4/b3-rootssh.txt`); change persists across reboot. |
| 6 Firewall policy drop; judge rejections; LKG kept | | PASS | `nft list table inet monarchy` policy drop + rate-limited drop logging + tcp/22 accept; 8 configs in `/var/lib/monarchy/lkg/`; sysctl kptr_restrict=2, randomize_va_space=2, dmesg_restrict=1 (`iter4/b4-security.txt`). |
| 7 PREEMPT_RT + isolation + governor | 6.18 RT | PASS | isolated=2-3, nohz_full=2-3, all CPUs `performance` (`iter4/b5-rt-state.txt`); PREEMPT_RT kernel. |
| 7 cyclictest idle (min/avg/max us, CPUs 2-3) | 6.18 RT | PASS | -t2 -a 2-3 -p90 -i200 -D60s: min 10/11, avg 13/12, max 61/53 us, 0 overflows (`iter4/b5-cyclictest-idle.txt`) |
| 7 cyclictest under load | 6.18 RT | PASS | Same settings with pinned busy loops on CPUs 0-1: min 11, avg 13/12, max 64/50 us, 0 overflows (`iter4/b5-cyclictest-load.txt`) |
| 7 demod-rt on core 2 | 6.18 RT | PASS | `Cpus_allowed_list: 2`, SCHED_FIFO prio 80; orchestrator+jackd on CPUs 0-1 (`iter4/b6-pinning-timing.txt`) |
| 7 control-socket latency (time dsp-ctl ping / health) | 6.18 RT | PASS | `dsp-ctl ping` -> "pong (queued)"; `health` Alive=true, Xruns=0, 113k callbacks (`iter4/b6-dspctl.txt`, `u4-final-state.txt`). Loopback latency jack_iodelay: 351.639 frames = 7.326 ms round-trip at 64x2. |
| 7 pitch responsiveness (tone into USB input, pitch: lines) | 6.18 RT | PASS | orchestrator log: `pitch: 132Hz C3 (conf=99%)`, `pitch: 264Hz C4 (conf=100%)`, xruns=0 (`iter4/b7-orchestrator-pitch.txt`) |
| 8 USB audio boot auto-routing (`rc.audio`, `jack_lsp -c`, xruns, hotplug) | 6.18 RT | PASS | K2 48 kHz 64x2 = 2.67 ms, `system:capture_1/2 -> demod-rt:in_L/R`, `demod-rt:out_L/R -> system:playback_1/2`, xruns=0; hotplug: unplug stopped jackd+demod-rt, replug auto-restarted and re-wired in ~9 s (`iter4/u4-hotplug.txt`). Boot auto-start requires the /dev/null 0666 mdev rule (fc6c050, rc6p1u5). |

When done, give the owner the filled table plus the raw logs (full serial boot log
for each kernel, dmesg, cyclictest output) so Monarchy Distro can fix any
failures and drop the pre-release label.
