# DeMoD on MonarchyOS (`docs/DEMOD.md`)

MonarchyOS integrates the **DeMoD** audio/DSP suite ([ALH477/DeMoD](https://github.com/ALH477/DeMoD) + `dsp-ctl`) the Slackware-native way: explicit SlackBuilds, plain-text `/etc/monarchy/demod.conf`, a BSD-style `/etc/rc.d/rc.demod` (or per-user `demod-user-start`), and **no systemd user units or Nix store paths**.

## Local core-pinned engine (default)

On Monarchy — including the 4-core **Framework Laptop 13 RISC-V** (DeepComputing FML13V01 / StarFive JH7110) — DeMoD runs as a **local real-time engine pinned to dedicated CPU cores**:

- **CPUs 0–1 (housekeeping):** OS, hardware IRQs (`irqaffinity=0,1`), `demod-orchestrator`, `demod-ui` (TERMINUS), and `demod-mixer`.
- **CPUs 2–3 (isolated real-time):** `isolcpus=2,3 nohz_full=2,3 rcu_nocbs=2,3` on the kernel command line (`boards/framework13-riscv/extlinux.conf`), matched by `DEMOD_RT_CPUS="2-3"` and `DEMOD_RT_PRIO="80"` in `/etc/monarchy/demod.conf`.
- **Orchestrator supervision (`scripts/demod-user-start`):** Launches `demod-orchestrator` on `DEMOD_HOUSEKEEPING_CPUS` (`0-1`) with `--rt-binary /usr/bin/demod-rt`, `--rt-core "$DEMOD_RT_CORE"` (`2`), `--rt-priority "$DEMOD_RT_PRIO"` (`80`), and `--control-socket`. The orchestrator itself applies `sched_setaffinity(2)`, `sched_setscheduler(SCHED_FIFO, 80)`, and `mlockall(MCL_CURRENT|MCL_FUTURE)` before `execvp("demod-rt", ["--core", "2"])`.
- **Standalone fallback (`scripts/demod-rt-pinned`):** Used when `demod-orchestrator` is not installed; wraps `demod-rt` with `taskset -c "$DEMOD_RT_CPUS"`, `chrt -f "$DEMOD_RT_PRIO"`, and `--core "$DEMOD_RT_CORE"`.
- **RT scheduling limits:** `/etc/security/limits.d/99-monarchy-audio.conf` grants the `audio` group `rtprio 95`, `memlock unlimited`, and `nice -19`.
- **Optional PipeWire autolink:** `scripts/demod-autolink` (enable with `DEMOD_AUTOLINK="yes"`) links `demod-rt:out_L/R` to `@DEFAULT_AUDIO_SINK@` via `pw-link` only when `demod-rt:out_L` has no outgoing link, never overriding manual routing.
- **Optional remote mode:** Setting `DEMOD_ENGINE="remote"` and `DEMOD_REMOTE_ADDRESS="<host:port>"` in `/etc/monarchy/demod.conf` points `demod-ui` and `demod-mixer` at a remote DCF engine instead of starting a local engine.

## Components & `riscv64` build status

| Component | Language / Build | SlackBuild | `riscv64` Status |
| --- | --- | --- | --- |
| `demod-quanta` | Pure C11 + Make (libc + libm only) | `slackbuilds/demod-quanta/` | **Verified:** all 14 CLIs cross-compiled with `riscv64-linux-gnu-gcc` and smoke-tested under `qemu-riscv64`. |
| `dsp-ctl` | Rust (`clap`, `ratatui`, `crossterm`, `sysinfo`) | `slackbuilds/dsp-ctl/` | **Verified:** cross-compiled to `riscv64gc-unknown-linux-gnu` (1.2 MiB stripped) and smoke-tested under `qemu-riscv64`. |
| `demod-mixer` | Pure Lua (`apps/mixer/`) | `slackbuilds/demod-mixer/` | **Ready (`noarch`):** architecture-independent Lua run by `demod-ui`. |
| `demod-rt` | C11 + CMake + JACK / `pipewire-jack` | `slackbuilds/demod-rt/` | **Verified:** cross-built via Nix `pkgsCross.riscv64`, relocated `.txz` (0 leaks), boot-tested under QEMU 6.18 `PREEMPT_RT` with real `jack2` + USB audio. |
| `demod-ui` | C11 + Make + `SDL2` + `lua5.4` | `slackbuilds/demod-ui/` | **Verified:** cross-built via Nix `pkgsCross.riscv64`, relocated `.txz` (0 leaks). |
| `demod-orchestrator` | Exsecutor core + portable C11/POSIX host (Haskell fallback on x86-64) | `slackbuilds/demod-orchestrator/` / Nix `demod-orchestrator-exsc-riscv64` | **Verified:** cross-built in 1 Nix derivation (`0` GHC), relocated `.txz` (1.4 MiB, 0 leaks), full-stack QEMU 6.18 `PREEMPT_RT` boot-tested (`PASS=11 FAIL=0`). |

### Exsecutor `demod-orchestrator` on `riscv64` (and x86-64)

As of `ALH477/DeMoD` `main` commit `f08c414a8bc9c3f33e9cf429e3f17b5256a32e32` (merged PR #17), the Exsecutor implementation (`audio-stack/orchestrator-exsc/`: pure Exsecutor state machine + portable C11/POSIX host) is the default `demod-orchestrator` (Haskell moved to `demod-orchestrator-haskell` as a fallback on x86-64). It is feature-complete (Ulation pitch detection, `--synth` note tracker, Marketplace publisher, opt-in `BT_MIDI=1`), passes all 16 differential golden sessions against Haskell, and cross-compiles to `riscv64` in a single C11 derivation with no GHC:

- **Nix attributes:** `packages.x86_64-linux.demod-orchestrator-exsc-riscv64` (cross via `pkgsCross.riscv64`) and `packages.riscv64-linux.demod-orchestrator` (native). Both install `bin/demod-orchestrator` and symlink `bin/demod-orchestrator-exsc`.
- **Relocated `.txz` packaging:** 3 Nix closure paths (`libgcc`, `glibc`, `demod-orchestrator-exsc`, 32.6 MiB) convert via `scripts/monarchy-nix2txz.sh` into `demod-orchestrator-0.1.0-riscv64-1_monarchy.txz` (1.4 MiB, 22 ELFs, **0 `/nix/store` leaks**).
- **Coordination & RT limits:** `rc.audio` and `rc.demod` raise `ulimit -r 95` and `ulimit -l unlimited` before `su` (BusyBox `su` has no PAM), so non-root `monarch` can run `jackd` and `demod-orchestrator` with real `SCHED_FIFO` 80, `sched_setaffinity(2)`, and `mlockall`. When `demod-orchestrator` is installed, `rc.audio` delegates engine startup to `demod-user-start` and `rc.demod` detects the running orchestrator so no duplicate engine is spawned; without an orchestrator installed, `rc.audio` falls back to `demod-ipc-init` + `demod-rt-pinned`.

### Packaging prebuilt NixOS `riscv64` closures into `.txz` (`scripts/monarchy-nix2txz.sh`)

If you have already built `demod-rt`, `demod-ui`, `demod-mixer`, `demod-orchestrator`, or `dsp-ctl` for `riscv64` in a Nix store on another machine, you do **not** need to rebuild PipeWire/SDL2/GHC from scratch on Monarchy. Export the closure as a tarball (`nix-store -qR`) and run `scripts/monarchy-nix2txz.sh` to produce a relocated, `/nix/store`-free Slackware `.txz` that installs straight into the SD image via `image/monarchy-sd-image.sh --packages <dir>`. See [`docs/NIX2TXZ.md`](NIX2TXZ.md) for exact laptop commands and shared-runtime deduplication.

### Notes on PipeWire / JACK for `demod-rt` on `riscv64`

Local mode requires a JACK API provider (`pipewire` with `pipewire-jack`, or `jack2`) in the target `riscv64` sysroot (`SYSROOT=/path/to/sysroot`) when cross-building `demod-rt`, and on the target rootfs at runtime. On Slackware64-15.0 (x86-64), PipeWire is included in the base distribution.

## Quick usage

```sh
# Edit core pinning and RT priority:
vi /etc/monarchy/demod.conf

# Start per-user without systemd:
demod-user-start start
demod-user-start status

# Or launch TERMINUS directly (auto-starts local core-pinned engine if needed):
demod
demod-mixer

# Boot-time start (set DEMOD_USER in /etc/monarchy/demod.conf first):
chmod +x /etc/rc.d/rc.demod
/etc/rc.d/rc.demod start
```

## Verified `riscv64` Packaging & QEMU RT Smoke Test

Five DeMoD components (`demod-rt`, `dsp-ctl`, `demod-quanta`, `demod-ui`, `demod-mixer`) have been cross-built for `riscv64` via Nix `pkgsCross.riscv64`, converted to `/nix/store`-free Slackware `.txz` packages with `scripts/monarchy-nix2txz.sh`, installed into a rootless 228 MiB SD image via `image/monarchy-sd-image.sh --packages`, and booted under mainline Linux 6.13 `PREEMPT_RT` in QEMU `-M virt` (`vm/monarchy-riscv-virt.sh`):

- `demod-rt`, `dsp-ctl`, and `quanta-analyzer` executed inside the booted RT VM under `taskset -c 2-3 chrt -f 80` with `/sys/devices/system/cpu/isolated` = `2-3` and `nohz_full` = `2-3`.
- `demod-orchestrator` (Haskell) was skipped on the build box because `riscv64` GHC 9.10.3 is not cached in `cache.nixos.org`; convert a prebuilt closure from your NixOS laptop with `scripts/monarchy-nix2txz.sh`.
- Real JACK audio I/O and physical FML13V01 hardware are verified in v0.1.0-rc7 (Komplete Audio 2, 48 kHz/64x2, 0 xruns, 7.33 ms loopback, hotplug).

## Real-time kernel tuning & `demod-rt` core pinning

- **Runtime tuning (`/etc/rc.d/rc.rtaudio`, `/etc/monarchy/rtaudio.conf`):**
  Called automatically before `rc.demod` (and in `rc.M` on SD images). Pins all
  four JH7110 cores to the `performance` governor (required because `cpu_opp` is
  `opp-shared` on a single `vdd-cpu` rail), disables any deep cpuidle states on
  CPUs `2-3`, confines `/sys/devices/virtual/workqueue/cpumask` and `rcuo*`
  kthreads to housekeeping CPUs `0-1`, sets `timer_migration=0`, `swappiness=10`,
  `stat_interval=120`, `compaction_proactiveness=0`, keeps `sched_rt_runtime_us=950000`
  as a safety guardrail, and raises threaded USB/audio IRQ priorities to `SCHED_FIFO`
  75 / 72 pinned to CPUs `0-1` (above default IRQs at 50 and JACK at 70, below
  `demod-rt` at 80).
- **`demod-rt` core-4 fix (`DEMOD_RT_CORE`):** Upstream `demod-rt` defaults its
  `--core` argument to `4` (physical core 2, logical thread 4 on x86-64 SMT) and
  calls `pthread_setaffinity_np()` on that core inside `demod_rt_engine_init()`.
  On the 4-core JH7110 (CPUs `0-3`), core `4` does not exist. `scripts/demod-rt-pinned`
  (now POSIX `/bin/sh`) passes `--core "${DEMOD_RT_CORE:-2}"` automatically unless
  the caller already specified `--core`, so `demod-rt` pins cleanly to isolated
  core `2` while `taskset -c 2-3` bounds the process to `DEMOD_RT_CPUS`.
- **Latency verification:** see `boards/framework13-riscv/LATENCY.md`.

## Boot-time USB audio auto-routing & full DeMoD stack (`f08c414`)

- **Upstream DeMoD commit:** `ALH477/DeMoD` `main` at `f08c414a8bc9c3f33e9cf429e3f17b5256a32e32` (Exsecutor `demod-orchestrator` is now the default on `main` via merged PR #17).
- **Full-stack QEMU `riscv64` boot proof (`tests/boot/riscv64-demod-stack.sh`, `tests/boot/evidence/riscv64-demod-stack.log`):** Boots Linux 6.18.71 `PREEMPT_RT` with `qemu-xhci` + `usb-audio` and proves **11/11**: non-root `jackd` on CPUs `0-1`, non-root `demod-orchestrator` on CPUs `0-1` with `control.sock`, live JSON-lines `ping` (`ok:true, pong:true`) and `get_health` (`alive:true, status:"running", xruns:0`) replies, supervised `demod-rt` (`PPid` = orchestrator, `--core 2`, `Cpus_allowed_list=2`, `SCHED_FIFO` priority 80 via `chrt -p`), single engine instance, `jack_lsp -c` playback wiring, fail-closed LKG fallback on poisoned `demod.conf` (`DEMOD_RT_CORE=4`), and clean `rc.demod stop` shutdown.
- **Untested on physical hardware:** Real JH7110 audio latency, duplex USB capture, and 64x2 buffer stability remain untested until run on the physical Framework 13 RISC-V (FML13V01) board (QEMU `usb-audio` is playback-only and uses a VM-only 1024x3 `audio.conf`).
- **RISC-V `jack2` server package:** cross-built lean `jack2-1.9.22` (ALSA driver + `jackd`, `jack_connect`, `jack_lsp`, `jack_wait`, `jack_cpu_load`, `alsa.conf`; no D-Bus, no FireWire, no PulseAudio) with zero `/nix/store` leaks.
- **Standalone IPC init:** until `demod-orchestrator` is available on `riscv64`, `demod-rt` ships a small `demod-ipc-init` helper (built from upstream `audio-stack/ipc/include/demod_shm.h`) that `rc.audio` runs before `demod-rt-pinned` when `/dev/shm/demod-params` does not yet exist.
- **Automatic routing (`rc.audio` + `demod-autolink`):** at boot and on USB hotplug (`mdev` / `udev`), `/etc/rc.d/rc.audio` discovers the USB interface, launches `jackd` as the non-root audio user on housekeeping CPUs `0-1` at `SCHED_FIFO` 70, starts `demod-rt` on isolated core 2, and runs `demod-autolink --backend jack --once` to connect `system:capture_1/2 -> demod-rt:in_L/R` and `demod-rt:out_L/R -> system:playback_1/2` without overriding manual routing. See [`docs/AUDIO.md`](AUDIO.md).
