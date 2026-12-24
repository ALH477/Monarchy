# Framework Laptop 13 RISC-V (FML13V01) — Hardware Latency Test Procedure

Use this procedure on physical **DeepComputing FML13V01** hardware (StarFive JH7110,
4× SiFive U74 @ 1.5 GHz, 8 GB LPDDR4) after flashing the MonarchyOS Linux **6.18.71 LTS**
`PREEMPT_RT` SD image. QEMU TCG emulation cannot measure hardware jitter; only real
silicon validates deterministic audio under load.

---

## 1. Pre-flight verification

Boot the default `monarchy-rt` extlinux entry and confirm every isolation layer took effect:

```sh
uname -a                                       # expect: Linux ... 6.18.71 #... SMP PREEMPT_RT riscv64
cat /proc/cmdline                              # expect: isolcpus=domain,managed_irq,2,3 nohz_full=2,3 rcu_nocbs=2,3 rcu_nocb_poll irqaffinity=0,1 skew_tick=1 nowatchdog
cat /sys/devices/system/cpu/isolated           # expect: 2-3
cat /sys/devices/system/cpu/nohz_full          # expect: 2-3
/etc/rc.d/rc.rtaudio start
/etc/rc.d/rc.rtaudio status                    # expect: governor=performance, workqueue.cpumask=3, timer_migration=0, swappiness=10
cat /sys/kernel/tracing/available_tracers      # expect: timerlat osnoise nop
```

Verify USB audio / DMA IRQs are pinned to housekeeping CPUs `0-1` (`smp_affinity = 3`)
and their `irq/<N>-*` threads are running at `SCHED_FIFO` 75 (USB) / 72 (audio):

```sh
grep -iE "xhci|cdns|usb|pwmdac|tdm|i2s|dma" /proc/interrupts
ps -eo pid,cls,rtprio,psr,comm | grep -E "irq/|rcuo|demod-rt"
```

---

## 2. `cyclictest` under housekeeping load

### Step A — Start background load pinned to housekeeping CPUs `0-1`

Run in a separate SSH/UART shell so the isolated cores (`2-3`) are tested while
CPUs `0-1` hammer memory, shared 2 MiB L2 cache, storage, and interrupts:

```sh
# Option 1: stress-ng on housekeeping CPUs 0-1
taskset -c 0-1 stress-ng --cpu 2 --io 2 --vm 1 --vm-bytes 512M --timeout 30m

# Option 2: hackbench on housekeeping CPUs 0-1
taskset -c 0-1 hackbench -l 10000 -g 4 -f 20
```

### Step B — Run `cyclictest` on isolated CPUs `2-3`

Run for at least 15–30 minutes (or overnight for certification):

```sh
# Isolated DSP cores 2-3 (matches DEMOD_RT_CPUS="2-3")
cyclictest -m -t2 -a 2-3 -p 90 -i 200 -h 400 -D 15m -q

# Full-system comparison across all 4 cores (optional)
cyclictest -m -Sp90 -i200 -h400 -D 5m -q
```

- `-m`: lock memory (`mlockall`, matching `demod-rt`)
- `-t2 -a 2-3`: one RT thread pinned to CPU 2 and one to CPU 3
- `-p 90`: `SCHED_FIFO` priority 90
- `-i 200`: 200 µs base interval (5 kHz wakeup rate)
- `-h 400`: histogram buckets up to 400 µs (shows tail distribution and overflows)

---

## 3. `osnoise` and `timerlat` kernel tracers

Both `CONFIG_OSNOISE_TRACER=y` and `CONFIG_TIMERLAT_TRACER=y` are built into the
MonarchyOS JH7110 RT kernel (with function tracers disabled so idle overhead is zero).

### `timerlat` (kernel-to-user timer wakeup latency on CPUs `2-3`)

```sh
mount -t tracefs tracefs /sys/kernel/tracing 2>/dev/null || true
cd /sys/kernel/tracing
echo 0 > tracing_on
echo timerlat > current_tracer
echo 2-3 > osnoise/cpus
echo 1000 > osnoise/period_us
echo 150 > osnoise/stop_tracing_us    # stop & capture trace if latency > 150 us
echo 1 > tracing_on
sleep 60
echo 0 > tracing_on
cat trace | tail -n 40
echo nop > current_tracer
```

### `osnoise` (detect OpenSBI / IRQ / softirq interference on CPUs `2-3`)

```sh
cd /sys/kernel/tracing
echo 0 > tracing_on
echo osnoise > current_tracer
echo 2-3 > osnoise/cpus
echo 1000000 > osnoise/period_us      # 1 s window
echo 950000 > osnoise/runtime_us      # 950 ms sample
echo 1 > tracing_on
sleep 30
echo 0 > tracing_on
cat trace | tail -n 30
echo nop > current_tracer
```

Look for non-zero `IRQ` or `NMI` counts on CPUs `2-3`. Because JH7110 lacks RISC-V
`Sstc`, any stray timer interrupt traps into M-mode OpenSBI and shows up immediately
in `osnoise`.

---

## 4. JACK / `demod-rt` buffer sizing guidance (48 kHz)

`demod-rt` targets a **1.33 ms** callback budget (`64 frames @ 48 kHz`). Start
conservatively and step down only after 15+ minutes of zero xruns under UI + USB load:

| Step | Sample rate | Frames (`-p`) | Periods (`-n`) | Callback budget | Nominal round-trip | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| 1 (bring-up) | 48 kHz | 128 | 2 | 2.67 ms | 5.33 ms | Safe starting point for USB audio bring-up |
| 2 (target) | 48 kHz | 64 | 2 | 1.33 ms | 2.67 ms | Matches `demod-rt` 1.33 ms callback design target |
| 3 (stretch) | 48 kHz | 32 | 2 | 0.67 ms | 1.33 ms | Requires max `cyclictest` latency < 150 µs and clean USB3 ISO timing |

Example JACK invocation on housekeeping/isolated boundary (USB audio interface `hw:1`):

```sh
taskset -c 3 chrt -f 70 jackd -R -P 70 -d alsa -d hw:1 -r 48000 -p 64 -n 2
# demod-rt-pinned pins demod-rt to core 2 (DEMOD_RT_CORE="2") at SCHED_FIFO 80
```

---

## 5. Measurement log

### Reference: QEMU `virt` TCG emulation (NOT hardware latency)

Measured on `Linux 6.18.71 #1 SMP PREEMPT_RT riscv64` in QEMU 10.1.5 `-M virt -smp 4`
with `cyclictest -m -t2 -p 80 -i 1000 -l 500 -q` (software TCG emulation on a shared
x86-64 host — **not** representative of physical JH7110 silicon):

| Environment | CPUs | Interval | Loops | Min (µs) | Avg (µs) | Max (µs) | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| QEMU `virt` TCG (emulated) | 2–3 (isolated) | 1000 / 1500 µs | 500 | 42 / 52 | 76 / 82 | 815 / 224 | Smoke test only; host scheduling dominates max |
| QEMU `virt` TCG (emulated) | 0–1 (housekeeping) | 1000 / 1500 µs | 500 | 34 / 38 | 55 / 57 | 505 / 324 | Smoke test only |

### Physical FML13V01 hardware results (fill in on board)

| Date | Kernel | Load (`CPUs 0-1`) | Test (`CPUs 2-3`) | Min (µs) | Avg (µs) | Max (µs) | JACK (`p`/`n` @ 48 kHz) | Xruns | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| _YYYY-MM-DD_ | 6.18.71-rt | idle | `cyclictest -m -t2 -a 2-3 -p 90 -i 200 -D 15m` | _TBD_ | _TBD_ | _TBD_ | 64/2 | _TBD_ | |
| _YYYY-MM-DD_ | 6.18.71-rt | `stress-ng` on 0-1 | `cyclictest -m -t2 -a 2-3 -p 90 -i 200 -D 15m` | _TBD_ | _TBD_ | _TBD_ | 64/2 | _TBD_ | |
| _YYYY-MM-DD_ | 6.18.71-rt | `stress-ng` on 0-1 | `cyclictest -m -t2 -a 2-3 -p 90 -i 200 -D 15m` | _TBD_ | _TBD_ | _TBD_ | 32/2 | _TBD_ | |
| _YYYY-MM-DD_ | 6.18.71-rt | `stress-ng` on 0-1 | `timerlat` / `osnoise` (60 s) | _TBD_ | _TBD_ | _TBD_ | — | — | |
