# Monarchy roadmap

Honest status. **RISC-V (`riscv64`, FML13V01 / JH7110) is the primary target**;
x86-64 Slackware64 15.0 is our secondary reference platform. New feature work
is paused while the config-judge claim is kept green and proven on real
hardware.

## Proven in boot tests (QEMU)

- **Config-judge claim** ([`docs/THREAT-MODEL.md`](THREAT-MODEL.md),
  [`docs/JUDGES.md`](JUDGES.md)): 12 pure-Exsecutor judges, 143/143 corpus
  tests with byte-identical C11 / freestanding `fasmg` / static `riscv64`
  parity, 3-syscall audit (`read`, `write`, `exit_group`), fail-closed LKG
  gates across all rc scripts and installers.
- **RISC-V 64-bit `PREEMPT_RT` boot proof** (`tests/boot/riscv64-claim.sh`,
  [`tests/boot/evidence/riscv64-claim.log`](../tests/boot/evidence/riscv64-claim.log)):
  Linux 6.18.71 `PREEMPT_RT`, build-time `extlinux.conf` rejection of
  `mitigations=off`, runtime good-config apply and poisoned-config rejection
  with LKG fallback (`PASS=12 FAIL=0`).
- **Real Slackware64 15.0 x86-64 boot proof** (`tests/boot/slackware64-claim.sh`,
  [`tests/boot/evidence/slackware64-15.0-claim.log`](../tests/boot/evidence/slackware64-15.0-claim.log)):
  official MD5 + GPG-verified Slackware64 15.0 DVD packages + `huge.s`
  5.15.19 kernel, real `nftables` (`iptables` providing `libxtables.so.12`),
  real `sysctl`, real OpenSSH, and all 12 freestanding zero-libc judges
  (`PASS=9 FAIL=0` in ~15s under QEMU TCG).
- **RISC-V full DeMoD stack with Exsecutor orchestrator** (`tests/boot/riscv64-demod-stack.sh`, [`tests/boot/evidence/riscv64-demod-stack.log`](../tests/boot/evidence/riscv64-demod-stack.log), [`docs/DEMOD.md`](DEMOD.md)): Exsecutor `demod-orchestrator` cross-built from `ALH477/DeMoD` `main` (`f08c414`, 1.4 MiB `.txz`, 0 `/nix/store` leaks) supervises `demod-rt` (`--core 2`, affinity `2`, `SCHED_FIFO` 80) alongside non-root `jackd` on Linux 6.18.71 `PREEMPT_RT`, with live AF_UNIX JSON-lines `ping`/`get_health`, `jack_lsp -c` wiring, fail-closed `demod.conf` LKG fallback, and clean shutdown (`PASS=11 FAIL=0`). Verified on physical FML13V01 hardware in v0.1.0-rc7 (Komplete Audio 2, 48 kHz/64x2, 7.33 ms loopback, 0 xruns).
- **RISC-V boot-time USB audio auto-routing** (`tests/boot/riscv64-audio.sh`, [`tests/boot/evidence/riscv64-audio.log`](../tests/boot/evidence/riscv64-audio.log), [`docs/AUDIO.md`](AUDIO.md)): QEMU `qemu-xhci` + `usb-audio` on Linux 6.18.71 `PREEMPT_RT`, non-root `jack2` 1.9.22 on CPUs `0-1`, latest DeMoD (`ef0506c`) `demod-rt` on isolated core `2`, `jack_lsp -c` verified playback wiring, `monarchy-audiocheck` LKG fallback (`PASS=8 FAIL=0`). Verified on physical FML13V01 hardware in v0.1.0-rc7 (duplex capture+playback, hotplug re-route).
- **FML13V01 dual-kernel SD image**: 6.18.71 `PREEMPT_RT` + ported DC8200
  display & Innosilicon HDMI default kernel, official 6.6.20 fallback kernel,
  USB enumeration and first-boot SSH verified in QEMU. Physical board run
  (built-in display, USB-C HDMI, live USB audio, `cyclictest` latency) is
  the next milestone.

## Built and locally verified

- **Security baseline** (`etc/`, `scripts/monarchy-harden.sh`,
  `scripts/monarchy-sb-verify.sh`): shell syntax, ShellCheck, staged-root
  apply/check, `sshd -t`/`-T` with OpenSSH 10.0, and `nft` tests in an
  isolated network namespace.
- **Exsecutor ecosystem SlackBuilds** (`slackbuilds/`, `docs/EXSECUTOR.md`,
  `monarchy exsecutor`): SlackBuilds for `exsecutor` (`exsc` built with
  `fasmg` and verified with `tools/syscall-audit.sh`), `exsecutor-arca`
  (pure tar-header security judge, tested on clean and hostile symlink
  archives), `exsecutor-somnium` (13 upstream SOM1 effects, verified frame
  size), and `exsecutor-for-linux` (passed upstream `tests/kbuild-shape.sh`
  against freshly built `exsc`; real Kbuild against Slackware kernel headers
  awaits the VM).
- **Exsecutor screensavers** (`screensavers/`): `corona` and `imperium`
  build with `make` on the C11 backend; `make ref` builds the freestanding
  fasmg backend; `make check` confirms 60 frames x 48,000 bytes,
  determinism for a fixed seed, and byte-identical C/reference output.
- **Package lists** (`packages/`): names checked against the Slackware 15.0
  and SlackBuilds.org 15.0 indexes. `monarchy-pkg-audit.sh` tested against a
  mock package directory.
- **VM harness** (`vm/`): syntax, ShellCheck, argument validation,
  `create-disk`, `--dry-run` for BIOS/UEFI; QEMU accepted the generated
  arguments and opened the SSH forward. `sync-repo` and `smoke-test` ran
  over SSH against a local non-Slackware sshd.
- **Boot templates**: `etc/monarchy/monarchy.conf`,
  `etc/rc.d/rc.local.monarchy.example`.
- **Installer helpers** (`installer/`): `monarchy-gen-tagfiles.sh` writes
  Slackware `pkg:ADD`/`pkg:SKP` tagfiles from `packages/*.list`; every
  generated series lists exactly the package names of the stock Slackware
  15.0 tagfiles. `monarchy-postinstall.sh` was tested with `--dry-run`,
  `--apply` on a temporary root, and a second run (no changes, no duplicate
  rc.local block, backups on overwrite). `monarchy-iso-build.sh` passed
  `--dry-run` and input-validation tests, and a real repack of a small
  synthetic El Torito ISO made with xorriso (overlay present, boot entry and
  system area unchanged). No real Slackware ISO was used.
- **Kernel hardening** (`kernel/`): the fragment's symbols were compared
  with Slackware 15.0 `config-generic-5.15.19.x64`. The auditor handles
  plain and gzip configs, `=y`, `=m` and "is not set", and returns 0 for a
  compliant mock config and 1 for a non-compliant one. Stock Slackware
  config-generic fails 7 of the 28 checks, as expected before merging.
  `merge_config.sh` was not run; no kernel was built.
- **Exsecutor config validator** (`tools/monarchy-confcheck/`): builds on
  the C11 and freestanding fasmg backends. 31 tests pass, including the
  repository's `firewall.conf` and `monarchy.conf`, with identical stdout,
  stderr and exit status on both backends. The fasmg build passed
  exsecutor's syscall audit (read, write, exit_group only).

- **Exsecutor security gates & tools** (`scripts/monarchy-safe-extract.sh`, `tools/monarchy-fwcheck/`, `slackbuilds/exsecutor-potestas/`, 15-effect `monarchy-screensaver`):
  `exsecutor-arca` tar-header defense wired into `monarchy-safe-extract.sh` and `monarchy-sb-verify.sh --require-arca`; `monarchy-fwcheck` semantic firewall judge verified on C11 and freestanding `fasmg` (31 tests + `read`/`write`/`exit_group` syscall audit) and wired into `rc.firewall`; `exsecutor-potestas` SlackBuild verified against all 129 upstream anchor tests; `monarchy-screensaver` unified across all 15 `SOM1` effects.

- **Desktop UX & Control CLI** (`desktop/`, `scripts/monarchy`, `scripts/monarchy-setup.sh`):
  Openbox + 30px `tint2` Crown Bar + `rofi`/`dmenu` `monarchy-launcher` +
  `libinput` touchpad + ACPI handler, unified `monarchy` CLI/TUI, and
  first-boot `monarchy-setup.sh` wizard. Verified with `bash -n`/`sh -n`,
  ShellCheck, XML parsing, idempotent desktop install/check, non-interactive
  setup smoke tests, and `monarchy-confcheck` validation. Not yet rendered on a
  live X11 Slackware display.

- **Install-path fixes** (`packages/base.list`, `packages/desktop-deps.list`,
  `scripts/monarchy-setup.sh`, `scripts/monarchy-harden.sh`,
  `installer/monarchy-postinstall.sh`, `slackbuilds/monarchy-desktop/`,
  `installer/monarchy-iso-build.sh`, `LICENSE`, `tests/install-path-test.sh`):
  base now includes firmware, zoneinfo, terminfo, `slackpkg`, UEFI boot,
  Wi-Fi and ALSA packages, and `desktop-deps` lists the X/toolkit libraries
  and fonts (closure checked against `DT_NEEDED` of the stock Slackware 15.0
  packages). Setup applies hostname, timezone and keymap. Hardening and
  post-install keep admin-owned `/etc/monarchy/*.conf` files (`.new`
  convention). The `monarchy-desktop` SlackBuild stages the CLI, wizard and
  desktop files (`.txz` not packed: no `/sbin/makepkg` here). The ISO overlay
  now includes `desktop/`, `slackbuilds/` and `LICENSE` (tested on a small
  synthetic ISO).

- **New-user guide, AppImage and opt-in Flatpak** (`docs/HANDBOOK.md`,
  `monarchy app`, `monarchy flatpak`, `packages/base.list`,
  `packages/flatpak-optional.list`, `tests/apps-flatpak-test.sh`):
  AppImage add/list/run/remove tested in a temporary HOME with a dummy
  file and with the real appimagetool AppImage (https download, SHA256
  match, icon extracted). Flatpak `enable`/`disable` tested with a stub
  `flatpak`; the SBo chain was read from the SBo 15.0 `.info` files. Not
  yet tried on Slackware: FUSE mounting of AppImages, rofi listing the
  entries, and building the Flatpak chain.

- **Exsecutor handbook reader (`tools/monarchy-handbook/`, `monarchy handbook`):**
  Markdown parser, TOC extractor, UTF-8 word-wrapping layout engine,
  search, navigation state machine, and 24-bit ANSI heraldic renderer
  written in Exsecutor, paired with a portable POSIX C11 host. Verified
  byte-identical across C11 and freestanding `fasmg` builds (19/19 tests,
  `syscall-audit.sh` PASS on `read`, `write`, `exit_group` only) and in a
  live PTY. Wired into `monarchy handbook`, `monarchy-launcher`, and
  Openbox `menu.xml` with fallback to `less`.

## Ready for live Slackware VM testing (NixOS laptop)

Follow [vm/README.md](../vm/README.md):

1. Install Slackware in QEMU/KVM and enable SSH.
2. `vm/monarchy-vm.sh sync-repo && vm/monarchy-vm.sh smoke-test`.
3. Apply the baseline on the live guest root and confirm `rc.firewall` and
   `rc.sysctl-monarchy` start from `rc.local` after reboot.
4. Confirm key-only SSH still works after the SSH drop-in is active.
5. Build `monarchy-screensavers` with its SlackBuild and play it under X11.
6. Boot both BIOS and UEFI installs.
7. Generate tagfiles and install with setup's **tagpath** mode; run
   `installer/monarchy-postinstall.sh --apply` on the guest.
8. Build the overlay ISO from a real Slackware ISO with
   `installer/monarchy-iso-build.sh`, and boot it in BIOS and UEFI.
9. Merge `kernel/monarchy-hardening.config`, build the kernel, boot it and
   audit the running kernel.
10. Build `monarchy-confcheck` with its SlackBuild.

## Next

- Test the installer helpers, overlay ISO and kernel fragment on real
  Slackware (see above).
- More Exsecutor system utilities.
- A Monarchy SlackBuild repository with checksums and signatures.
- Package-list driven install helper, if it stays explicit and inspectable.
- Opt-in gaming profile: multilib, Vulkan, and Steam, installed explicitly
  and documented, never part of the default sets.

### Framework 13 RISC-V (PREEMPT_RT), SD Image, and DeMoD Foundation
- [x] `boards/framework13-riscv/` hardware matrix, U-Boot/SPI boot notes, and core-isolated `extlinux.conf` (`isolcpus=2,3 nohz_full=2,3 rcu_nocbs=2,3 irqaffinity=0,1`).
- [x] `kernel/riscv64/jh7110-rt.config` + `merge-jh7110-rt.sh` verified against mainline Linux 6.13 (`PREEMPT_RT`, `NO_HZ_FULL`, `RCU_NOCB_CPU`, `CPU_ISOLATION`) and `jh7110-deepcomputing-fml13v01.dtb` compiled.
- [x] Rootless SD-card image builder (`image/monarchy-sd-image.sh`) and explicit cross-toolchain helper (`scripts/monarchy-cross.sh`).
- [x] DeMoD local core-pinned runtime (`etc/monarchy/demod.conf`, `etc/rc.d/rc.demod`, `etc/security/limits.d/99-monarchy-audio.conf`, `scripts/demod*`), `packages/demod.list`, `docs/DEMOD.md`, and 6 SlackBuilds (`demod-ui`, `demod-mixer`, `demod-quanta`, `demod-rt`, `demod-orchestrator`, `dsp-ctl`).
- [x] Cross-compiled and `qemu-riscv64` smoke-tested: `monarchy-handbook`, `corona` screensaver (byte-identical to x86-64), `dsp-ctl`, all 14 `demod-quanta` CLIs, and 21/21 `audio-stack` IPC tests.
- [x] Nix-to-Slackware `.txz` converter (`scripts/monarchy-nix2txz.sh`, `docs/NIX2TXZ.md`, `tests/nix2txz-test.sh`) and `image/monarchy-sd-image.sh --packages` rootless `.txz` installer, verified end-to-end on real `riscv64` and `x86_64` Nix closures (`qemu-riscv64` execution, 0 `/nix/store` leaks).
- [x] Real `riscv64` DeMoD Nix closures (`demod-rt`, `dsp-ctl`, `demod-quanta`, `demod-ui`, `demod-mixer`) converted via `monarchy-nix2txz.sh` (0 `/nix/store` leaks), verified under `qemu-riscv64`, and booted under mainline Linux 6.13 `PREEMPT_RT` in QEMU `-M virt` (`vm/monarchy-riscv-virt.sh`, `isolated=2-3`, `nohz_full=2-3`, `taskset -c 2-3 chrt -f 80`).
- [ ] Convert prebuilt `riscv64` `demod-orchestrator` closure (skipped on build box due to uncached `riscv64` GHC 9.10.3).
- [ ] Real hardware boot test on physical DeepComputing FML13V01 mainboard (UART console, microSD boot, PREEMPT_RT `cyclictest`, and live local DeMoD audio).

### Completed — JH7110 Ultra-Low-Latency RT DSP Tuning
- Pinned **Linux 6.18.71 LTS** `PREEMPT_RT` baseline in `kernel/riscv64/jh7110-rt.config` with full 127-symbol `kernel/riscv64/rt-audit.sh` verification (`Image` 26.2 MiB + `jh7110-deepcomputing-fml13v01.dtb` built in 238 s).
- Tuned `boards/framework13-riscv/extlinux.conf` (`isolcpus=domain,managed_irq,2,3 nohz_full=2,3 rcu_nocbs=2,3 rcu_nocb_poll irqaffinity=0,1 skew_tick=1 nowatchdog`).
- Added Slackware-style `/etc/rc.d/rc.rtaudio` + `/etc/monarchy/rtaudio.conf` runtime tuner (cpufreq, cpuidle, workqueue cpumask, sysctls, rtirq-style USB/audio IRQ priorities, `rcuo*` pinning).
- Fixed `demod-rt` core-4 default via `DEMOD_RT_CORE="2"` and POSIX `/bin/sh` `scripts/demod-rt-pinned`, verified in QEMU `virt` alongside `cyclictest` and `timerlat`/`osnoise` tracers.
- Added physical board benchmark procedure in `boards/framework13-riscv/LATENCY.md`.

### Completed — FML13V01 Display, USB & First-Boot SSH
- Forward-ported DeepComputing's VeriSilicon DC8200 + Innosilicon HDMI TX display drivers and FML13V01 DT nodes (`DC-DeepComputing/fml13v01-linux@97c64fe28`) onto **Linux 6.18.71 LTS `PREEMPT_RT`** in `kernel/riscv64/patches/display/` (29 MiB `Image`, 35 KiB DTB, `rt-audit.sh` 127/127, peripherals 43/43).
- Added official DeepComputing **6.6.20** display fallback kernel builder (`kernel/riscv64/build-fml13v01-display.sh`, `CONFIG_DRM_IMG_ROGUE=n`) and dual-kernel `extlinux.conf` + per-kernel `/lib/modules/<ver>` support in `image/monarchy-sd-image.sh` (484 MiB dual-kernel image built rootlessly in 6 s).
- Folded generic PAM module relocation (`lib/security/*.so`, `unix_chkpwd`, `/run/wrappers/bin/` scrubbing) and host-runnable `patchelf` detection into `scripts/monarchy-nix2txz.sh`.
- Added first-boot SSH (`rc.sshd`, `rc.inet1`, `rc.banner`, `50-monarchy-firstboot.conf`, SHA-512 hashed expired password, `PermitRootLogin no`, firewall TCP 22) and verified USB xHCI/HID/storage, forced SSH password change, root refusal, and framebuffer banner end-to-end in QEMU `virt`.
- Hardware-validated in v0.1.0-rc7: DC8200/HDMI over the USB-C expansion card, USB-Ethernet DHCP, real `cyclictest` latency (10-13 us avg, max 61-64 us), K2 duplex audio. Remaining: internal-panel/backlight, PWM backlight, U-Boot menu (serial-only).
