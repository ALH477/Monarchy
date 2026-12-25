# MonarchyOS Boot-Time USB Audio Auto-Routing

Plug in a USB audio interface, power on, and DeMoD's real-time engine (`demod-rt`)
is wired to its inputs and outputs immediately — with zero hidden daemons, zero
D-Bus/PulseAudio bloat, and every setting checked fail-closed by an Exsecutor judge.

## How it works

Boot order in `/etc/rc.d/rc.M`:

```text
rc.rtaudio  ->  rc.audio  ->  rc.demod  ->  rc.banner
```

1. **`rc.rtaudio`** tunes the kernel and CPUs: pins all 4 JH7110 cores to the
   `performance` governor, confines workqueues and `rcuo*` threads to housekeeping
   CPUs `0-1`, keeps `sched_rt_runtime_us=950000`, and elevates threaded USB/audio
   IRQ priorities to `SCHED_FIFO` 75 / 72 on CPUs `0-1`.
2. **`rc.audio`** validates `/etc/monarchy/audio.conf` through `monarchy-audiocheck`
   (fail-closed to last-known-good in `/var/lib/monarchy/lkg/audio.conf`, then
   `/usr/share/monarchy/defaults/audio.conf`), enforces cross-file priority and CPU
   disjointness against `demod.conf` and `rtaudio.conf`, waits (bounded) for a USB
   audio card in `/proc/asound/cards`, parses `/proc/asound/cardN/stream0` for
   capture/playback direction and supported sample rates, and starts `jackd` as
   the non-root audio user on housekeeping CPUs `0-1`.
3. **`demod-rt` & `demod-autolink`**: `rc.audio` waits for JACK (`jack_wait -w`),
   initializes DeMoD's POSIX shared-memory IPC if `demod-orchestrator` is not
   running (`demod-ipc-init`), starts `demod-rt-pinned` on isolated DSP core 2
   (`SCHED_FIFO` 80), and runs `demod-autolink --backend jack --once` to wire:
   - `system:capture_1` -> `demod-rt:in_L`
   - `system:capture_2` -> `demod-rt:in_R`
   - `demod-rt:out_L`   -> `system:playback_1`
   - `demod-rt:out_R`   -> `system:playback_2`
   Only ports with **zero existing connections** are wired; manual routing is never
   overridden.
4. **`rc.demod`** sees `/run/monarchy-demod-rt.pid` and does not spawn a duplicate
   engine.
5. **`rc.banner`** prints the one-line audio summary from `/run/monarchy-audio.status`
   on `/etc/issue`, `tty1`, and the serial console.

If no USB audio interface is attached at boot, `rc.audio` logs
`no USB audio device found; skipping jackd` and exits `0` so boot continues
normally.

## Configuration (`/etc/monarchy/audio.conf`)

Plain `KEY="value"` syntax, validated by `monarchy-audiocheck`:

| Key | Default | Allowed values | Notes |
|---|---|---|---|
| `AUDIO_AUTO` | `"yes"` | `yes` \| `no` | Enable automatic discovery & JACK startup |
| `AUDIO_DEVICE_MATCH` | `""` | `""`, ALSA card id, or `"usbid VID:PID"` | Empty picks first USB card |
| `AUDIO_RATE` | `"48000"` | `44100`, `48000`, `88200`, `96000`, `176400`, `192000` | Falls back to a device-supported rate from `stream0` if unsupported |
| `AUDIO_PERIOD` | `"64"` | Power of two in `16..1024` | Frames per JACK period |
| `AUDIO_NPERIODS` | `"2"` | `2` \| `3` | Periods per ALSA buffer |
| `AUDIO_JACK_PRIO` | `"70"` | `1..79` | Must be strictly below `DEMOD_RT_PRIO` (cross-file checked) |
| `AUDIO_JACK_CPUS` | `"0-1"` | Subset of housekeeping CPUs `0-1` | Disjoint from isolated DSP cores `2-3` |
| `AUDIO_USER` | `""` | Empty or non-root POSIX username | Empty auto-selects `DEMOD_USER` or first-boot user; `root` is rejected |
| `AUDIO_AUTOCONNECT` | `"yes"` | `yes` \| `no` | Wire unconnected `demod-rt` ports automatically |
| `AUDIO_WAIT_SECS` | `"5"` | `0..30` | Bounded boot wait for USB enumeration |

## Latency math & defaults

Nominal JACK buffer latency is:

```text
latency_ms = (AUDIO_PERIOD * AUDIO_NPERIODS * 1000) / AUDIO_RATE
```

| Rate | Period | Nperiods | Nominal buffer latency | Use case |
|---:|---:|---:|---:|---|
| 48000 Hz | 64 | 2 | **2.67 ms** | Shipped default for real hardware (FML13V01 `PREEMPT_RT`) |
| 48000 Hz | 64 | 3 | 4.00 ms | USB interfaces needing an extra isochronous frame |
| 48000 Hz | 128 | 2 | 5.33 ms | Conservative low-latency fallback |
| 96000 Hz | 128 | 2 | 2.67 ms | High-rate USB Audio Class 2 interfaces |
| 48000 Hz | 1024 | 3 | 64.00 ms | QEMU TCG software-emulated RISC-V boot test only |

## Real-time priority bands

Strict ordering keeps DSP callbacks deterministic without starving USB DMA:

| Band | `SCHED_FIFO` prio | CPUs | Owner |
|---|---:|---|---|
| `demod-rt` DSP engine | **80** | `2-3` (isolated, core `2`) | `demod.conf` (`DEMOD_RT_PRIO`) |
| Threaded USB host IRQs (`xhci`, `cdns`) | **75** | `0-1` (housekeeping) | `rtaudio.conf` (`RTAUDIO_IRQ_USB_PRIO`) |
| Threaded audio IRQs (`snd`, DMA) | **72** | `0-1` (housekeeping) | `rtaudio.conf` (`RTAUDIO_IRQ_AUDIO_PRIO`) |
| `jackd` ALSA server | **70** | `0-1` (housekeeping) | `audio.conf` (`AUDIO_JACK_PRIO`) |
| Default kernel RT IRQ threads | **50** | `0-1` | Linux `PREEMPT_RT` default |

## Hotplug

- **RISC-V (BusyBox `mdev`):** `rc.S` registers `/sbin/mdev` as
  `/proc/sys/kernel/hotplug`, and `/etc/mdev.conf` sets `/dev/snd/*` to
  `0:audio 0660` and runs `/etc/rc.d/rc.audio hotplug` on `controlC[0-9]+`
  add/remove events.
- **Slackware x86-64 (`udev`):** `/etc/udev/rules.d/99-monarchy-audio.rules`
  calls `/etc/rc.d/rc.audio hotplug add` / `remove` on USB sound card events.
- **Idempotence & debouncing:** `rc.audio` holds an atomic lock directory
  (`/run/monarchy-audio.lock`). Duplicate `add` events for the active card do
  not restart `jackd`; `remove` events stop `jackd` and `demod-rt` cleanly.

## Manual routing

`scripts/demod-autolink` inspects `jack_lsp -c` before calling `jack_connect`.
If you disconnect `demod-rt:out_L` and connect it to another JACK client (for
example `jack_disconnect demod-rt:out_L system:playback_1 && jack_connect demod-rt:out_L myfx:in_L`),
subsequent `demod-autolink` runs see that `demod-rt:out_L` already has a
connection and leave your routing intact. To disable automatic wiring
altogether, set `AUDIO_AUTOCONNECT="no"` in `/etc/monarchy/audio.conf`.

On desktop Slackware systems running PipeWire instead of classic `jackd`,
`demod-autolink` automatically falls back to `pw-link` / `wpctl`.

## Kernel support

- `kernel/riscv64/jh7110-rt.config` and `kernel/riscv64/fml13v01-display-6.6.config`
  both build `CONFIG_SND_USB_AUDIO=y` (and `CONFIG_SND_PCM=y`, `CONFIG_SND_HRTIMER=y`)
  so USB audio works even in minimal images without `/lib/modules`.
- `rc.audio` also runs `modprobe snd-usb-audio` if no USB card is visible yet,
  so kernels with `CONFIG_SND_USB_AUDIO=m` and installed modules work identically.
- **Onboard JH7110 codec:** `AUDIO_FALLBACK` is intentionally omitted because
  the FML13V01 onboard codec path is not yet verified on mainline 6.18.

## Troubleshooting

- **Check status:** `/etc/rc.d/rc.audio status`
- **Check connected ports:** `JACK_PROMISCUOUS_SERVER=audio jack_lsp -c`
- **Check DSP load / xruns:** `JACK_PROMISCUOUS_SERVER=audio jack_cpu_load` and `cat /run/monarchy-jackd.log`
- **Check DeMoD engine log:** `cat /run/monarchy-demod-rt.log`
- **Check USB enumeration:** `cat /proc/asound/cards` and `cat /proc/asound/card0/stream0`
- **Playback-only USB DACs:** `rc.audio` detects `Playback:` without `Capture:` in
  `stream0` and automatically passes `-P hw:<N>` to `jackd`.
- **Xruns on a picky USB interface:** raise `AUDIO_NPERIODS="3"` (4.00 ms) or
  `AUDIO_PERIOD="128"` (5.33 ms) in `/etc/monarchy/audio.conf`, then run
  `/etc/rc.d/rc.audio restart`.
