<p align="center"><img src="artwork/icons/monarchyos.svg" width="160" alt="MonarchyOS"></p>

# Monarchy Linux

<p align="center">
  <a href="https://github.com/ALH477/Monarchy/releases/download/v0.1.0-rc6/monarchy-explainer.mp4">
    <img src="docs/media/monarchy-explainer-poster.png" width="760" alt="Watch the Monarchy Linux explainer video (1:32)">
  </a>
  <br>
  <em><a href="https://github.com/ALH477/Monarchy/releases/download/v0.1.0-rc6/monarchy-explainer.mp4">Watch the Monarchy Linux explainer video (1:32, 720p MP4)</a> — built with <a href="https://github.com/Vincentwei1021/anything2explainer">anything2explainer</a></em>
</p>

Monarchy is a Slackware-based Linux distribution built around absolute
single-user sovereignty, simplicity, and direct imperative control. It is the
deliberate antithesis of declarative, immutable systems: one crown, one
machine, and an administrator who can read every moving part.

## The Monarchy claim

> **Every security-relevant config Monarchy ships is checked by a small,
> auditable Exsecutor judge before it is applied; a config the judge rejects is
> never applied, and the last config that passed stays in force (fail closed
> to last-known-good).**

RISC-V (`riscv64`, Framework 13 DC-ROMA FML13V01 / JH7110) is Monarchy's
primary target; x86-64 Slackware64 15.0 is our secondary reference platform.

- **Threat model & inventory:** [`docs/THREAT-MODEL.md`](docs/THREAT-MODEL.md)
- **Generated catalog of rejected cases (12 judges, 143 tests):** [`docs/JUDGES.md`](docs/JUDGES.md)
- **RISC-V 64-bit `PREEMPT_RT` boot proof (PASS=14 FAIL=0):** [`tests/boot/evidence/riscv64-claim.log`](tests/boot/evidence/riscv64-claim.log)
- **Real Slackware64 15.0 x86-64 boot proof (PASS=9 FAIL=0):** [`tests/boot/evidence/slackware64-15.0-claim.log`](tests/boot/evidence/slackware64-15.0-claim.log)
- **Physical FML13V01 hardware validation (v0.1.0-rc7):** `riscv64-hardware-validation.log` release asset (display, USB-Ethernet, audio, loopback, hotplug, cyclictest); agent workflow in [`AGENTS.md`](AGENTS.md)

## Get Monarchy

The current release is **[`v0.1.0-rc7`](https://github.com/ALH477/Monarchy/releases/tag/v0.1.0-rc7)**
(pre-release, hardware-validated), an SD-card image for the **Framework Laptop 13 DC-ROMA
RISC-V Mainboard (FML13V01, StarFive JH7110)**:

- Linux 6.18.71 LTS `PREEMPT_RT` with forward-ported DC8200/HDMI display
  drivers (default), plus DeepComputing's official 6.6.20 kernel as a boot-menu
  fallback; CPUs 2–3 isolated for DSP.
- The full **DeMoD** real-time audio stack: the Exsecutor `demod-orchestrator`
  supervising `demod-rt` on core 2 at `SCHED_FIFO` 80, JACK, and automatic
  USB audio routing at boot and hotplug.
- All 12 Exsecutor judges, nftables default-deny firewall, first-boot SSH
  (forced password change, no root login), and the shield boot splash.

Every release is proven in QEMU against the exact published image (claim
14/14, USB audio 8/8, full DeMoD stack 11/11, Slackware64 9/9). **v0.1.0-rc7
has also run on physical FML13V01 silicon**: HDMI display up (DC8200/Inno HDMI
with the JH7110 VOUT clock, non-strict HPD pinmux and 64 MB CMA), USB-Ethernet
DHCP on boot, Komplete Audio 2 at 48 kHz / 64x2 (2.67 ms) with 0 xruns, live
pitch detection, 7.33 ms measured loopback latency, USB hotplug re-route, and
cyclictest 10-13 us average (max 61-64 us) idle and under load. See the
`riscv64-hardware-validation.log` asset and
[hardware test prompt](boards/framework13-riscv/HARDWARE-TEST-PROMPT.md). Flash and verify:

```sh
gh release download v0.1.0-rc7 -R ALH477/Monarchy \
  -p 'monarchy-v0.1.0-rc7-fml13v01-riscv64.img.xz' -p SHA256SUMS -p GPG-KEY
# rc7 SHA256SUMS is not yet signed (SHA256SUMS.asc pending); verify checksums:
sha256sum -c SHA256SUMS --ignore-missing
xz -dc monarchy-v0.1.0-rc7-fml13v01-riscv64.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync   # check sdX first!
# optional kiosk flavor (DeMoD TERMINUS UI on the DRM framebuffer, no X):
#   monarchy-v0.1.0-rc7-kiosk-fml13v01-riscv64.img.xz
```

On x86-64, use the official Slackware64 15.0 DVD with the release's tagfiles
and static judges (see [installer/README.md](installer/README.md)).

## Philosophy

<p align="center">
  <img src="artwork/mascot/regina.png" width="280" alt="Regina, mascot of Monarchy Linux">
  <br>
  <em>Regina — mascot of Monarchy Linux</em>
</p>

- **Slackware-based, KISS-first, UNIX-traditional.** Plain-text configs in
  `/etc`, POSIX/Bash scripts, transparent plumbing, zero magic.
- **No systemd.** Classic BSD-style rc scripts in `/etc/rc.d`.
- **No automatic dependency resolution.** Explicit, hand-vetted SlackBuilds,
  tarballs and Slackware packages; the administrator owns every dependency
  and build flag.
- **Mutable, inspectable, sovereign.** No immutable store, no generations,
  no declarative DSL.
- **Minimalism.** Lean C/shell tooling, traditional X11 and lightweight
  window managers.
- **Security without compromises** on ease of use *or* security: secure by
  default, transparent to inspect, effortless to apply, audit, or revert.

## Repository layout

```
AGENTS.md                               Agent operating standard: golden path, guardrails, release gate
docs/agents/bringup-runbook.md          Full FML13V01 bring-up runbook (kernel/image/flash/test/release)
docs/agents/flash-and-verify.sh         Idempotent SD flash + read-back verification helper
docs/agents/gc-roots.sh                 Recreate/verify the permanent Nix GC roots for builds
docs/agents/release-notes-template.md   Release note skeleton
docs/HANDBOOK.md                         New-user guide (start here) with a hacker appendix
docs/ARCHITECTURE.md                     System architecture overview
docs/ROADMAP.md                          What is built, what awaits Slackware VM testing, what is next
desktop/                                 Openbox + Crown Bar (tint2) + rofi/dmenu + touchpad & ACPI defaults
docs/EXSECUTOR.md                        Exsecutor toolchain, backends & integrated systems
docs/SECURITY.md                         Security architecture and guidance
docs/THREAT-MODEL.md                     Config-judge claim, threat model & inventory
docs/JUDGES.md                           Generated catalog of cases rejected by all 12 judges
docs/customization.md                    Customization commands and the Ave Christus Rex cornerstone
etc/monarchy/monarchy.conf               Central plain-text Monarchy settings
etc/monarchy/firewall.conf               Plain-text firewall configuration
etc/rc.d/rc.firewall                     nftables stateful firewall (start|stop|restart|status)
etc/rc.d/rc.sysctl-monarchy              Applies the kernel hardening sysctls
etc/rc.d/rc.local.monarchy.example       rc.local snippet that starts both at boot
etc/sysctl.d/99-monarchy-security.conf   Kernel and network hardening settings
etc/ssh/sshd_config.d/99-monarchy.conf   Hardened OpenSSH server drop-in
etc/doas.conf.example                    Minimal OpenDoas configuration
installer/                               Tagfile generator, ISO overlay builder, post-install script
kernel/                                  Kernel hardening Kconfig fragment and .config auditor
packages/                                Curated Slackware package lists and audit usage
screensavers/                            Exsecutor SOM1 screensavers (corona, imperium + 13 somnium via launcher), SlackBuild, Makefile
scripts/monarchy                         Unified control CLI & dialog(1) Control Center TUI
scripts/monarchy-setup.sh                First-boot setup wizard (interactive dialog or --non-interactive)
scripts/monarchy-harden.sh               Audit / dry-run / apply the baseline with backups
scripts/monarchy-safe-extract.sh         Tarball extraction gated by exsecutor-arca
scripts/monarchy-sb-verify.sh            SlackBuild checksum, signature, arca tar-header, and script audit
scripts/monarchy-pkg-audit.sh            Validate package lists and compare with installed packages
slackbuilds/                             SlackBuilds for monarchy-desktop, exsecutor, exsecutor-arca, exsecutor-potestas, exsecutor-somnium, exsecutor-for-linux
tests/install-path-test.sh               Regression test: setup choices survive post-install; package staging; tagfile closure
LICENSE                                  BSD-2-Clause (third-party components keep their own licenses)
tools/monarchy-confcheck/                Exsecutor syntax validator for /etc/monarchy/*.conf files
tools/monarchy-fwcheck/                  Exsecutor semantic judge for /etc/monarchy/firewall.conf
tools/monarchy-handbook/                 Exsecutor-based handbook reader with 24-bit heraldic TUI
vm/                                      Plain QEMU/KVM Slackware test harness
.github/workflows/ci.yml                 Shell syntax, ShellCheck, and smoke tests
```

Also: `boards/` (FML13V01 support, latency and hardware-test guides), `image/`
(rootless SD-image builder), `tools/monarchy-judges/` (the Exsecutor config
judges), `tests/boot/` (boot proofs and evidence), `artwork/` (logo, icons,
wallpapers and their generators), `GPG-KEY` (release signing key).

Exsecutor (`github:ALH477/exsecutor`) is the main language of Monarchy.

## New users start here

Read the [Monarchy Handbook](docs/HANDBOOK.md): a plain-language guide to
installing Monarchy, the desktop, Wi-Fi, adding apps (AppImages first,
Flatpak only if you opt in), updates, security, backups and help. On an
installed system it is at `/usr/share/monarchy/docs/HANDBOOK.md`, and the
launcher's **Welcome Guide** entry opens it.

## Quickstart

Audit what is installed (read-only, exit 0 only when fully compliant):

```sh
scripts/monarchy-harden.sh --check
```

Preview changes without writing anything:

```sh
scripts/monarchy-harden.sh --dry-run
```

Install the baseline (requires root on a real system). Existing files that
differ are backed up first to `/var/backups/monarchy/<timestamp>/`:

```sh
doas scripts/monarchy-harden.sh --apply     # or: su -c 'scripts/monarchy-harden.sh --apply'
```

Try it safely against a staging directory:

```sh
scripts/monarchy-harden.sh --apply --root /tmp/monarchy-test-root
scripts/monarchy-harden.sh --check --root /tmp/monarchy-test-root
```

Revert a file from a backup:

```sh
ls /var/backups/monarchy/
cp -p /var/backups/monarchy/<timestamp>/etc/monarchy/firewall.conf /etc/monarchy/firewall.conf
```

Activate after applying (see [docs/SECURITY.md](docs/SECURITY.md) for the
SSH key checklist before disabling password logins):

```sh
/etc/rc.d/rc.sysctl-monarchy start
/etc/rc.d/rc.firewall start
```

Audit a SlackBuild directory before building it:

```sh
scripts/monarchy-sb-verify.sh /usr/sbo/repo/system/foo
```

## More

- Screensavers: [screensavers/README.md](screensavers/README.md) — build with
  `make -C screensavers EXSECUTOR_DIR=/path/to/exsecutor`, verify with
  `make -C screensavers check`.
- Package lists: [packages/README.md](packages/README.md) — audit with
  `scripts/monarchy-pkg-audit.sh`.
- Slackware VM testing: [vm/README.md](vm/README.md) — `vm/monarchy-vm.sh help`.
- Installer helpers: [installer/README.md](installer/README.md) — tagfiles for
  Slackware setup, the /monarchy ISO overlay, and post-install.
- Kernel hardening: [kernel/README.md](kernel/README.md) — merge
  kernel/monarchy-hardening.config and audit with
  kernel/monarchy-kernel-audit.sh.
- Config validator: [tools/monarchy-confcheck/README.md](tools/monarchy-confcheck/README.md) —
  monarchy-confcheck < /etc/monarchy/firewall.conf.
- Architecture and roadmap: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
  [docs/ROADMAP.md](docs/ROADMAP.md).

## Apps: AppImage first, Flatpak opt-in

- **AppImage (`monarchy app add|remove|list|run`):** per-user apps in
  `~/Applications`. `add` takes a local `.AppImage` or an `https://` URL,
  makes it executable, prints its SHA256, extracts its icon when it can,
  and writes `~/.local/share/applications/monarchy-app-<name>.desktop` so
  the launcher's Applications view (rofi `drun`) shows it. Nothing is run
  automatically and no daemon watches the folder. `fuse`, `fuse3` and
  `curl` are in `packages/base.list`. If FUSE is unavailable, run the file
  with `--appimage-extract-and-run`.
- **Flatpak (`monarchy flatpak enable|status|disable`):** not installed by
  default. `enable` prints the SlackBuilds.org chain (bubblewrap, ostree,
  gcab, appstream-glib, xdg-desktop-portal-gtk, flatpak), asks for
  confirmation, and, only if `flatpak` is installed, adds Flathub with
  `--user`. It never builds packages. The chain is listed in
  `packages/flatpak-optional.list`, which no default set uses. Flatpak is
  opt-in because it brings OSTree, portal services, polkit checks and
  remote runtimes.

## Status

Pre-release (`v0.1.0-rc7`). Proven in emulation and on physical FML13V01
hardware: the RISC-V image boots the 6.18 `PREEMPT_RT` kernel with HDMI
display, enforces all 12 judges fail-closed, routes USB audio and runs the
full DeMoD stack; Monarchy applied to real Slackware64 15.0 packages passes
the same claim. The `kiosk` flavor boots straight into the DeMoD TERMINUS UI
on the DRM framebuffer. Not yet available: a standalone x86-64 installer ISO
and an X11 desktop in the RISC-V image. See [docs/ROADMAP.md](docs/ROADMAP.md).

## Screenshots & wallpapers

<p align="center">
  <img src="docs/images/desktop-crownbar.png" width="900" alt="Openbox desktop with the Crown Bar and the launcher open on the manuscript wallpaper">
  <br><sub>Openbox desktop with the Crown Bar (tint2) and the launcher, on the <code>manuscript</code> wallpaper.</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center"><img src="docs/images/handbook.png" alt="Exsecutor Handbook reader showing the contents and the first sections"></td>
    <td width="50%" align="center"><img src="docs/images/boot-splash.png" alt="MonarchyOS boot splash with the shield logo"></td>
  </tr>
  <tr>
    <td align="center"><sub>The <a href="docs/HANDBOOK.md">Handbook</a> in the Exsecutor handbook reader.</sub></td>
    <td align="center"><sub>Boot splash (<code>artwork/splash/</code>, shown by <code>rc.splash</code>).</sub></td>
  </tr>
</table>

Four of the mathematical Christendom wallpapers. All wallpapers are in
[`desktop/wallpaper/`](desktop/wallpaper/) and are described in
[`artwork/README.md`](artwork/README.md#wallpapers); switch between them with
`monarchy wallpaper list|set <name>|next|random`.

<table>
  <tr>
    <td width="50%" align="center"><a href="desktop/wallpaper/west-east-roses.png"><img src="desktop/wallpaper/west-east-roses.png" alt="west-east-roses wallpaper"></a></td>
    <td width="50%" align="center"><a href="desktop/wallpaper/cosmati.png"><img src="desktop/wallpaper/cosmati.png" alt="cosmati wallpaper"></a></td>
  </tr>
  <tr>
    <td align="center"><sub><code>west-east-roses</code>: Gothic rose window and Byzantine gold rosette, split at 1054.</sub></td>
    <td align="center"><sub><code>cosmati</code>: Cosmatesque quincunx pavement with Sierpinski-triangle fill.</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center"><a href="desktop/wallpaper/dome-and-arch.png"><img src="desktop/wallpaper/dome-and-arch.png" alt="dome-and-arch wallpaper"></a></td>
    <td width="50%" align="center"><a href="desktop/wallpaper/sinai-voronoi.png"><img src="desktop/wallpaper/sinai-voronoi.png" alt="sinai-voronoi wallpaper"></a></td>
  </tr>
  <tr>
    <td align="center"><sub><code>dome-and-arch</code>: Gothic arch and perspective dome in gold lines.</sub></td>
    <td align="center"><sub><code>sinai-voronoi</code>: Voronoi mosaic of the Sinai Christ Pantocrator.</sub></td>
  </tr>
</table>

## Desktop & Control CLI

Monarchy aims for macOS-level daily ease of use while keeping every moving part
plain-text and Slackware-native:

- **Unified CLI & TUI (`scripts/monarchy`):** One command for `status`,
  `security`, `wifi`, `audio`, `display`, `power`, `screensaver`,
  `desktop`, `exsecutor`, `app`, `flatpak`, and `setup`. Running `monarchy` interactively with `dialog`
  opens the Monarchy Control Center TUI.
- **First-boot wizard (`scripts/monarchy-setup.sh`):** Configures hostname,
  timezone, keymap, HiDPI display scale, Exsecutor screensaver, and firewall
  ports into `/etc/monarchy/*.conf` (validated by `monarchy-confcheck` when
  available). It also applies them to the system: `/etc/HOSTNAME`,
  `/etc/localtime` (symlink into `/usr/share/zoneinfo`), and
  `/etc/rc.d/rc.keymap`. Later runs of `monarchy-harden.sh --apply` or
  `monarchy-postinstall.sh --apply` keep these admin-owned files and write
  differing shipped defaults as `.new`.
- **`monarchy-desktop` package (`slackbuilds/monarchy-desktop/`):** installs
  `/usr/bin/monarchy`, `/usr/sbin/monarchy-setup`, the launcher, desktop
  system files, and default user files in `/etc/skel`.
- **Openbox + Crown Bar (`desktop/`):** Christendom heraldic styling (Sable,
  Or, Gules, Argent, Azure tinctures; arched cross-crown wallpaper), 30px `tint2` Crown Bar,
  unified `Super+Space` `monarchy-launcher` (`rofi` with `dmenu`
  fallback), natural `libinput` touchpad defaults, and ACPI brightness/volume/lid
  handling. See [desktop/README.md](desktop/README.md).
- **Customization & the cornerstone:** `monarchy menu`, `session`, `theme`,
  `audio profile`, `keys`, `dwm edit`, and `backup`/`restore` personalize the
  machine through plain-text files. `Ave Christus Rex` is the coconut.jpg of
  Monarchy: themes and sessions are yours to change, but clearing Christ's name
  breaks the extlinux judge, boot services, the `monarchy` CLI, and the desktop
  session by design. See [docs/customization.md](docs/customization.md).

## Framework 13 RISC-V (PREEMPT_RT) & DeMoD

- **Board support & RT kernel (`boards/framework13-riscv/`, `kernel/riscv64/`, `vm/monarchy-riscv-virt.sh`):** Linux 6.18.71 LTS tuned for the DeepComputing FML13V01 (StarFive JH7110, 4 cores, 8 GB RAM): `PREEMPT_RT`, `NO_HZ_FULL`, RCU offload and CPU isolation for cores 2–3, performance governor, forward-ported DC8200/Innosilicon HDMI display drivers (`kernel/riscv64/patches/display/`), and `rc.rtaudio` runtime tuning; audited by `rt-audit.sh` (132 RT, 43 peripheral, 7 display checks). A dual-kernel `extlinux.conf` adds DeepComputing's official 6.6.20 kernel as a fallback. See [`LATENCY.md`](boards/framework13-riscv/LATENCY.md) for the hardware latency procedure; physical testing is pending.
- **Rootless SD-card image (`image/monarchy-sd-image.sh`):** Builds a GPT SD image (FAT32 boot + ext4 root) in seconds without root privileges (with `--packages <dir>` to install Slackware `.txz` packages rootlessly), plus `scripts/monarchy-cross.sh` for explicit `riscv64` cross-compilation.
- **Nix-to-Slackware `.txz` converter (`scripts/monarchy-nix2txz.sh`, [`docs/NIX2TXZ.md`](docs/NIX2TXZ.md)):** Converts `riscv64` (or `x86_64`) Nix store closures into relocated, `/nix/store`-free Slackware `.txz` packages with ELF arch checks, cross-triple libdirs, secondary-bin wrapper staging, `$ORIGIN` rpaths, SPA/PipeWire/JACK/Lua wrappers, and a hard `/nix/store` leak gate. Verified on real `riscv64` DeMoD closures (`demod-orchestrator`, `demod-rt`, `dsp-ctl`, `demod-quanta`, `demod-ui`, `demod-mixer`).
- **Boot-time USB audio auto-routing (`docs/AUDIO.md`, `/etc/rc.d/rc.audio`, `/etc/monarchy/audio.conf`, `monarchy-audiocheck`):** automatic USB audio discovery at boot and hotplug (`mdev`/`udev`), non-root `jackd` on housekeeping CPUs `0-1`, `demod-rt` on isolated core 2, and non-destructive `demod-autolink` port wiring.
- **DeMoD audio suite (`docs/DEMOD.md`, `slackbuilds/demod-*`, `slackbuilds/dsp-ctl/`):** SlackBuilds, `/etc/monarchy/demod.conf`, `/etc/rc.d/rc.demod`, `/etc/security/limits.d/99-monarchy-audio.conf`, Exsecutor `demod-orchestrator` supervision (`--rt-core 2`, `SCHED_FIFO` 80, AF_UNIX JSON control socket), standalone `demod-rt-pinned` fallback, `demod-user-start`, and optional `demod-autolink`.

## Verifying releases

Release downloads are signed with the **MonarchyOS Release Signing Key**
(ed25519). The public key is [`GPG-KEY`](GPG-KEY) at the repository root, the
Slackware convention, and is also attached to each release. Its fingerprint is:

```text
FC50 4EA7 C7CF 756B D2D1  AE21 BC87 9AD5 6DCC D5D0
```

Download the release files together with `SHA256SUMS`, `SHA256SUMS.asc` and
`GPG-KEY`, then, in that directory:

```sh
gpg --import GPG-KEY
gpg --verify SHA256SUMS.asc SHA256SUMS
sha256sum -c SHA256SUMS --ignore-missing
```

> **Note (v0.1.0-rc7):** `SHA256SUMS.asc` is not attached yet; the release is
> published with an unsigned `SHA256SUMS` (to be signed within a week). Until
> then run only `sha256sum -c SHA256SUMS`. Never install a `SHA256SUMS` whose
> signature you have not verified once `.asc` is available.

`gpg --verify` must report a **Good signature** from
`MonarchyOS Release Signing Key (ALH477/Monarchy)`, and the fingerprint it
prints must match the one above. Compare it yourself; a key file downloaded
from the same place as the release cannot vouch for itself. Then every file
checked by `sha256sum -c` must report `OK`.

The repository script does the same checks against the committed `GPG-KEY`
and the pinned fingerprint in `etc/monarchy/release-key.fpr`, using a
temporary keyring so your own GnuPG keyring is not changed:

```sh
scripts/monarchy-sign.sh verify /path/to/download-dir --ignore-missing
```

On an installed system the public key is also at
`/usr/share/monarchy/GPG-KEY`. Key policy and the release procedure are in
[docs/SECURITY.md](docs/SECURITY.md#release-signing-key) and
[docs/RELEASING.md](docs/RELEASING.md).
