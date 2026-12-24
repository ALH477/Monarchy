# Monarchy kernel hardening baseline

`monarchy-hardening.config` is a Linux Kconfig fragment. It is meant to be
merged on top of Slackware's `config-generic` with the kernel tree's own
`scripts/kconfig/merge_config.sh`. `monarchy-kernel-audit.sh` checks any
kernel `.config` against it.

## What it sets

Access control (Yama ptrace restriction, seccomp), memory safety (hardened
usercopy, zero-on-alloc/free, slab freelist hardening and randomisation,
stack protector, FORTIFY_SOURCE), kernel layout (KASLR, strict RWX, no
vsyscall page), BPF JIT hardening, and leak reduction (restricted dmesg,
strict `/dev/mem`, no `/proc/kcore`, no `/dev/mem`, no `/dev/kmem`).
It also keeps `DM_CRYPT` (LUKS) and `NF_TABLES` (the Monarchy firewall)
available.

It deliberately leaves alone options that would break common setups: user
namespaces, 32-bit support, hibernation, kexec, debugfs and SysRq.

Notes:

- `CONFIG_DEVKMEM` was removed from Linux in 5.13, so it is absent from
  Slackware 15.0's 5.15 kernel. The line is kept for older trees.
- Disabling `CONFIG_DEVMEM` removes `/dev/mem`. `dmidecode` and a few
  old drivers need it. If you need them, remove that line and audit the
  rest.
- `CONFIG_LEGACY_VSYSCALL_NONE=y` selects the "None" vsyscall mode; the
  other mode symbols are left for `olddefconfig` to clear.

## Build a hardened kernel on Slackware

Slackware 15.0 ships kernel 5.15.19 and its configs in
`source/k/kernel-configs/` (`config-generic-5.15.19.x64`).

```sh
# as root, with the k series (kernel-source) and d series installed
cd /usr/src/linux
cp /path/to/config-generic-5.15.19.x64 .config     # or: zcat /proc/config.gz > .config
scripts/kconfig/merge_config.sh -m .config /root/Monarchy/kernel/monarchy-hardening.config
make olddefconfig
/root/Monarchy/kernel/monarchy-kernel-audit.sh --config .config

make -j"$(nproc)" bzImage modules
make modules_install
cp arch/x86/boot/bzImage /boot/vmlinuz-monarchy
```

Then build an initrd for the new kernel (`mkinitrd`, needed for LUKS), add a
bootloader entry for it, keep the old kernel as a fallback entry, and
reboot. Check afterwards:

```sh
kernel/monarchy-kernel-audit.sh
uname -r
```

## Audit

```sh
kernel/monarchy-kernel-audit.sh                          # /proc/config.gz or /boot/config-$(uname -r)
kernel/monarchy-kernel-audit.sh --config .config
kernel/monarchy-kernel-audit.sh --config /boot/config-5.15.19 --strict
kernel/monarchy-kernel-audit.sh --baseline my-baseline.config --config .config
```

The auditor prints one line per baseline setting:

- `PASS`: the setting matches.
- `MISMATCH`: the symbol has a different value.
- `MISSING`: the symbol is not in the kernel config.

Exit status is 0 when everything passes, 1 when there are gaps, and 2 for
usage or input errors. Gzip-compressed configs are detected and
decompressed.

Without `--strict`, a baseline `=m` also passes when the option is built in
(`=y`), and a baseline "is not set" also passes when the symbol does not
exist in that kernel. `--strict` requires exact matches.

## Status

The fragment's symbols were compared with Slackware 15.0's
`config-generic-5.15.19.x64` and with the development box's 6.12 config,
and the auditor was tested on both plus mock configs. `merge_config.sh`
was not run, and no kernel has been built or booted.

## RISC-V PREEMPT_RT DSP profile (`kernel/riscv64/`)

For the Framework Laptop 13 RISC-V mainboard (DeepComputing FML13V01, StarFive
JH7110, 4× SiFive U74 @ 1.5 GHz, 8 GB LPDDR4), Monarchy ships a tuned
ultra-low-latency `PREEMPT_RT` fragment:

- **Pinned kernel baseline:** mainline **Linux 6.18.71 LTS** (compatible with `>= 6.13`).
- **Fragment:** `kernel/riscv64/jh7110-rt.config` (PREEMPT_RT, `NO_HZ_FULL`, `HZ_1000`, `RCU_NOCB_CPU`, `RCU_BOOST`, `RT_GROUP_SCHED=n`, `TRANSPARENT_HUGEPAGE=n`, `MEMCG=n`, `CPU_FREQ_DEFAULT_GOV_PERFORMANCE=y`, `OSNOISE_TRACER` + `TIMERLAT_TRACER` without function-tracer overhead, JH7110 PWMDAC/TDM/I2S + USB audio + AXI DMA, and RT-safe Monarchy hardening).
- **Merge & audit:** `kernel/riscv64/merge-jh7110-rt.sh --kernel-src /path/to/linux-6.18.71 --out /path/to/kbuild` runs `defconfig` + `merge_config.sh` + `olddefconfig` and audits all 127 directives with `kernel/riscv64/rt-audit.sh`.
- **Runtime tuning:** `/etc/rc.d/rc.rtaudio` + `/etc/monarchy/rtaudio.conf` apply cpufreq, cpuidle, workqueue cpumask, sysctls, rtirq-style USB/audio IRQ priorities, and `rcuo*` kthread pinning.
- **Hardware validation:** see `boards/framework13-riscv/LATENCY.md`.
