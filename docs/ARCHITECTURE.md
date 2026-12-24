# Monarchy architecture

Monarchy is a Slackware-based system for one administrator and one machine.
Every layer is a plain file or a plain script that can be read top to
bottom. This document describes how the pieces in this repository fit
together.

## Layers

```
+--------------------------------------------------------------+
| User session: traditional X11, lightweight window manager,    |
| xautolock -> monarchy-screensaver -> Exsecutor effect -> mpv  |
+--------------------------------------------------------------+
| Native language: Exsecutor (ALH477/exsecutor)                 |
|   .exsc -> exsc -> C11 (+ hospes.c) or freestanding fasmg     |
+--------------------------------------------------------------+
| Security baseline: nftables rc.firewall, sysctl rc script,    |
|   OpenSSH drop-in, OpenDoas example, monarchy-harden.sh       |
+--------------------------------------------------------------+
| Packages: Slackware pkgtools + hand-vetted SlackBuilds,       |
|   curated lists in packages/, audited by monarchy-sb-verify  |
+--------------------------------------------------------------+
| Base: Slackware, BSD-style SysV init in /etc/rc.d, no systemd |
+--------------------------------------------------------------+
```

## Base system and init

- **Primary target:** RISC-V 64-bit (`riscv64`, Framework 13 DC-ROMA FML13V01 / StarFive JH7110, Linux 6.18 LTS `PREEMPT_RT`).
- **Secondary reference base:** Slackware64 15.0 / `x86_64`.
- **Security gate:** All 11 security-relevant configs are judged before apply by pure-Exsecutor judges (`docs/THREAT-MODEL.md`, `docs/JUDGES.md`).
- Init is Slackware's BSD-style rc system: `/etc/inittab` runs
  `/etc/rc.d/rc.S`, then `rc.M`, then `rc.local`.
- Monarchy services are ordinary rc scripts with
  `start|stop|restart|status`, started from `rc.local`. See
  [`etc/rc.d/rc.local.monarchy.example`](../etc/rc.d/rc.local.monarchy.example).
- No systemd units, no generated configuration, no background supervisors.

## Configuration

All configuration is plain text under `/etc`:

| File | Purpose |
|---|---|
| `/etc/monarchy/monarchy.conf` | Central settings: hostname, timezone, keymap, screensaver defaults, Exsecutor source path. Parsed, never executed. |
| `/etc/monarchy/firewall.conf` | Firewall policy for `rc.firewall`. Parsed line by line, never executed. |
| `/etc/sysctl.d/99-monarchy-security.conf` | Kernel and network hardening. |
| `/etc/ssh/sshd_config.d/99-monarchy.conf` | OpenSSH server hardening drop-in. |
| `/etc/doas.conf.example` | Minimal OpenDoas policy. |

## Security layers

Detailed in [SECURITY.md](SECURITY.md).

1. **Boot and disk:** LUKS2 full-disk encryption, bootloader guidance.
2. **Kernel:** sysctls applied by `rc.sysctl-monarchy`, with a `status` view.
3. **Network:** `rc.firewall` manages only its own `inet monarchy` nftables
   table, default-deny inbound, validates with `nft -c` before replacing
   rules.
4. **Access:** key-only SSH without root login; `doas` for privilege.
5. **Supply chain:** `monarchy-sb-verify.sh` checks SlackBuild checksums and
   signatures and flags risky build-script patterns.
6. **Application:** `monarchy-harden.sh` installs the baseline idempotently
   with timestamped backups, and can audit with `--check`.

## Packages

- Slackware `pkgtools` (`installpkg`, `upgradepkg`, `removepkg`, `makepkg`).
- No automatic dependency resolution. Dependencies are listed by hand in
  SlackBuild `.info` files and READMEs.
- [`packages/`](../packages/README.md) holds curated lists; `monarchy-pkg-audit.sh`
  checks their syntax and compares them with `/var/log/packages`.

## Exsecutor as the primary native language

Exsecutor (`github:ALH477/exsecutor`) is the main language of Monarchy, as it
is of Oligarchy. It compiles to C11 or to freestanding x86_64 assembly
(assembled by fasmg, no libc). Monarchy uses it for native utilities and
for the screensavers. The Exsecutor compiler's own build closure is just
fasmg plus its vendored x86 includes, which fits Monarchy's small-toolchain
rule. Native SlackBuilds for `exsecutor`, `exsecutor-arca` (tar-header
security judge), `exsecutor-somnium` (13 upstream SOM1 screensavers), and
`exsecutor-for-linux` (out-of-tree kernel module prep) live under
[`slackbuilds/`](../slackbuilds/README.md); see
[`docs/EXSECUTOR.md`](EXSECUTOR.md).

## X11 and SOM1 screensavers

- Traditional X11 with a lightweight window manager (fluxbox, twm, or
  similar). No compositor stack by default.
- Each screensaver is an Exsecutor program that reads a 17-byte `SOM1`
  request on stdin and writes deterministic 160x100 `rgb24` frames to
  stdout.
- `monarchy-screensaver` builds the request in Bash and pipes frames into
  `mpv` fullscreen (`--scale=nearest`), or renders PNG/MP4 with `ffmpeg`.
- Idle detection uses `xautolock` or `xss-lock` from `~/.xinitrc`.
- See [`screensavers/README.md`](../screensavers/README.md).

## Testing

- CI runs syntax checks, ShellCheck and smoke tests on every push.
- [`vm/`](../vm/README.md) runs a Slackware guest under plain QEMU/KVM for
  live verification.

## Desktop UX & Control Layer (`desktop/`, `scripts/monarchy`, `scripts/monarchy-setup.sh`)

To make Monarchy effortless to use daily without introducing systemd, hidden
daemons, or declarative abstraction:

- **Single control surface (`scripts/monarchy`):** Wraps standard Slackware
  tools (`wpa_supplicant`/`dhcpcd`, PipeWire `wpctl` / ALSA `amixer`,
  `xrandr`/`xrdb`, `/sys/class/power_supply`, `monarchy-harden.sh`,
  `monarchy-screensaver`) behind one consistent CLI and optional `dialog` TUI.
- **Apps (`monarchy app`, `monarchy flatpak`):** AppImages are the
  first-class way to add third-party apps: one file per app in
  `~/Applications`, made executable, with a `.desktop` entry in
  `~/.local/share/applications` for rofi `drun` and an icon copied to
  `~/.local/share/icons/monarchy-apps/`. Entries change only on `add` and
  `remove`; nothing runs in the background. Flatpak is opt-in
  (`monarchy flatpak enable`): it is built by hand from SlackBuilds.org
  (see `packages/flatpak-optional.list`), and Flathub is added with
  `--user` only. It stays optional because it brings OSTree, portal
  services, polkit and remote runtimes.
- **Handbook:** [HANDBOOK.md](HANDBOOK.md) is the new-user guide,
  installed at `/usr/share/monarchy/docs/HANDBOOK.md` and opened by the
  launcher and menu **Welcome Guide** entries.
- **First-boot wizard (`scripts/monarchy-setup.sh`):** Writes clean quoted
  `KEY="value"` files to `/etc/monarchy/monarchy.conf` and
  `/etc/monarchy/firewall.conf`, validated with `monarchy-confcheck`.
- **Openbox + Crown Bar (`desktop/`):** Flat Christendom heraldic theme
  (Sable surfaces, Or gold-leaf accents, Gules only for critical states), left-aligned geometric `CIML` controls, 30px `tint2` top bar,
  `Super+Space` `monarchy-launcher` (`rofi` with `dmenu` fallback),
  `libinput` touchpad config, and ACPI backlight/audio/lid handler.
  The palette follows the heraldic tinctures of Christendom (*Sable*,
  *Or*, *Gules*, *Argent*, *Azure*); the wallpaper carries a faint
  *Reichskrone*-style arched cross-crown with Cross Pattee finial above a
  *Globus Cruciger*. See [desktop/README.md](../desktop/README.md).

## RISC-V (`riscv64`) & Real-Time Audio Layout

Because Slackware has no official `riscv64` port (and unofficial `slarm64` mirrors stopped updating in late 2023), Monarchy targets the Framework Laptop 13 RISC-V (`DeepComputing FML13V01`, StarFive JH7110) with a lean, rootless SD-card image (`image/monarchy-sd-image.sh`) and explicit cross-compilation (`scripts/monarchy-cross.sh`). Exsecutor tools (`monarchy-handbook`, `corona`) emit portable C11 on x86-64 (`exsc --emitte c`) and cross-compile cleanly with `riscv64-linux-gnu-gcc`. Local DeMoD real-time audio uses mainline `PREEMPT_RT` + `NO_HZ_FULL` + `RCU_NOCB_CPU` with CPUs 2–3 isolated for `demod-rt` (`taskset` + `chrt -f`) and CPUs 0–1 reserved for OS housekeeping, IRQs, UI, and orchestrator.
