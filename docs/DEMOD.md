# DeMoD on MonarchyOS (`docs/DEMOD.md`)

MonarchyOS integrates the **DeMoD** audio/DSP suite ([ALH477/DeMoD](https://github.com/ALH477/DeMoD) + `dsp-ctl`) the Slackware-native way: explicit SlackBuilds, plain-text `/etc/monarchy/demod.conf`, a BSD-style `/etc/rc.d/rc.demod` (or per-user `demod-user-start`), and **no systemd user units or Nix store paths**.

## Local core-pinned engine (default)

On Monarchy — including the 4-core **Framework Laptop 13 RISC-V** (DeepComputing FML13V01 / StarFive JH7110) — DeMoD runs as a **local real-time engine pinned to dedicated CPU cores**:

- **CPUs 0–1 (housekeeping):** OS, hardware IRQs (`irqaffinity=0,1`), `demod-orchestrator`, `demod-ui` (TERMINUS), and `demod-mixer`.
- **CPUs 2–3 (isolated real-time):** `isolcpus=2,3 nohz_full=2,3 rcu_nocbs=2,3` on the kernel command line (`boards/framework13-riscv/extlinux.conf`), matched by `DEMOD_RT_CPUS="2-3"` and `DEMOD_RT_PRIO="80"` in `/etc/monarchy/demod.conf`.
- **`scripts/demod-rt-pinned`:** Passed to `demod-orchestrator` as `--rt-binary /usr/bin/demod-rt-pinned`. Wraps `demod-rt` with `taskset -c "$DEMOD_RT_CPUS"` and `chrt -f "$DEMOD_RT_PRIO"`.
- **RT scheduling limits:** `/etc/security/limits.d/99-monarchy-audio.conf` grants the `audio` group `rtprio 95`, `memlock unlimited`, and `nice -19`.
- **Optional PipeWire autolink:** `scripts/demod-autolink` (enable with `DEMOD_AUTOLINK="yes"`) links `demod-rt:out_L/R` to `@DEFAULT_AUDIO_SINK@` via `pw-link` only when `demod-rt:out_L` has no outgoing link, never overriding manual routing.
- **Optional remote mode:** Setting `DEMOD_ENGINE="remote"` and `DEMOD_REMOTE_ADDRESS="<host:port>"` in `/etc/monarchy/demod.conf` points `demod-ui` and `demod-mixer` at a remote DCF engine instead of starting a local engine.

## Components & `riscv64` build status

| Component | Language / Build | SlackBuild | `riscv64` Status |
| --- | --- | --- | --- |
| `demod-quanta` | Pure C11 + Make (libc + libm only) | `slackbuilds/demod-quanta/` | **Verified:** all 14 CLIs cross-compiled with `riscv64-linux-gnu-gcc` and smoke-tested under `qemu-riscv64`. |
| `dsp-ctl` | Rust (`clap`, `ratatui`, `crossterm`, `sysinfo`) | `slackbuilds/dsp-ctl/` | **Verified:** cross-compiled to `riscv64gc-unknown-linux-gnu` (1.2 MiB stripped) and smoke-tested under `qemu-riscv64`. |
| `demod-mixer` | Pure Lua (`apps/mixer/`) | `slackbuilds/demod-mixer/` | **Ready (`noarch`):** architecture-independent Lua run by `demod-ui`. |
| `demod-rt` | C11 + CMake + JACK / `pipewire-jack` | `slackbuilds/demod-rt/` | **IPC verified (21/21 tests pass under `qemu-riscv64`); full binary blocked on `riscv64` JACK/`pipewire-jack` sysroot.** |
| `demod-ui` | C11 + Make + `SDL2` + `lua5.4` | `slackbuilds/demod-ui/` | **Blocked on `riscv64` `SDL2` + `lua5.4` sysroot.** |
| `demod-orchestrator` | Haskell (Cabal + GHC) + C FFI helpers | `slackbuilds/demod-orchestrator/` | **C FFI (`demod_ffi_helpers.c`) cross-compiles to `riscv64`; Haskell binary needs GHC >= 9.12 (`riscv64` NCG) natively on the 8 GB board or a GHC cross-compiler.** |

### Notes on `demod-orchestrator` (Haskell) on `riscv64`

GHC 9.12 (merged in GHC MR !13105) added a native `riscv64` code generator (NCG), and Debian `riscv64` ships a native `ghc` package. Because the Framework 13 RISC-V board has 8 GB of RAM, building `demod-orchestrator` natively on the board with GHC >= 9.12 + `cabal-install >= 3.14` (`--flag=-bt-midi`) is a viable path alongside building a GHC cross-compiler on x86-64. The control socket (`DeMoD/Control.hs`) speaks a stateful JSON-lines + STM + OSC + single-writer shared-memory protocol, so Monarchy does **not** ship a fake partial replacement.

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
- Real audio I/O (JACK/PipeWire) and physical FML13V01 hardware remain untested until booted on the actual board.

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

## Boot-time USB audio auto-routing & latest DeMoD build (`ef0506c`)

- **Upstream DeMoD commit:** `ALH477/DeMoD` `main` at `ef0506c38867b72db5abaed2cab5ec0eb9d2e2b4` (includes merged PR #7 golden capture harness and PR #10 pure-Exsecutor JSON codec; Exsecutor orchestrator PRs 3–9 are still in progress, so no standalone Exsecutor orchestrator binary exists yet).
- **RISC-V `jack2` server package:** cross-built lean `jack2-1.9.22` (ALSA driver + `jackd`, `jack_connect`, `jack_lsp`, `jack_wait`, `jack_cpu_load`, `alsa.conf`; no D-Bus, no FireWire, no PulseAudio) with zero `/nix/store` leaks.
- **Standalone IPC init:** until `demod-orchestrator` is available on `riscv64`, `demod-rt` ships a small `demod-ipc-init` helper (built from upstream `audio-stack/ipc/include/demod_shm.h`) that `rc.audio` runs before `demod-rt-pinned` when `/dev/shm/demod-params` does not yet exist.
- **Automatic routing (`rc.audio` + `demod-autolink`):** at boot and on USB hotplug (`mdev` / `udev`), `/etc/rc.d/rc.audio` discovers the USB interface, launches `jackd` as the non-root audio user on housekeeping CPUs `0-1` at `SCHED_FIFO` 70, starts `demod-rt` on isolated core 2, and runs `demod-autolink --backend jack --once` to connect `system:capture_1/2 -> demod-rt:in_L/R` and `demod-rt:out_L/R -> system:playback_1/2` without overriding manual routing. See [`docs/AUDIO.md`](AUDIO.md).
