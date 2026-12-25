# Monarchy Handbook

Welcome to Monarchy. This handbook walks you through installing Monarchy,
finding your way around the desktop, adding apps, keeping the system
updated, and getting help. You do not need to be an expert. When a step
asks you to type a command, type it exactly as shown and press Enter.

The last part, [Appendix: for hackers](#appendix-for-hackers), is for
people who want to look under the hood.

> **Pre-release notice.** Monarchy is still being built. No official
> Monarchy ISO has been published yet, and the install path described here
> has not yet been tested on a real Slackware machine. Expect rough edges,
> and please report anything confusing on GitHub (see
> [Troubleshooting and help](#12-troubleshooting-and-help)).

On an installed system this guide lives at
`/usr/share/monarchy/docs/HANDBOOK.md`. You can open it from the launcher
(**Super+Space**, then **Welcome Guide**) or read it in a terminal:

```sh
monarchy handbook
```

This opens the built-in Exsecutor handbook reader (`monarchy-handbook`)
with a Table of Contents sidebar (`Tab` / `t`), search (`/`), section
jumps (`n` / `N`), and keybinding help (`?`). Press `q` to quit. If
`monarchy-handbook` is not installed yet, it falls back to `less`. You
can also pipe plain text with `monarchy-handbook --plain` or list
headings with `monarchy-handbook --toc`.

## Contents

1. [What is Monarchy?](#1-what-is-monarchy)
2. [Getting the ISO and making a USB stick](#2-getting-the-iso-and-making-a-usb-stick)
3. [Installing Monarchy](#3-installing-monarchy)
4. [First boot and the setup wizard](#4-first-boot-and-the-setup-wizard)
5. [A tour of the desktop](#5-a-tour-of-the-desktop)
6. [Wi-Fi, sound, display and power](#6-wi-fi-sound-display-and-power)
7. [Installing apps](#7-installing-apps)
8. [Gaming](#8-gaming)
9. [Updates](#9-updates)
10. [Security basics](#10-security-basics)
11. [Backups](#11-backups)
12. [Troubleshooting and help](#12-troubleshooting-and-help)

- [Appendix: for hackers](#appendix-for-hackers)

## 1. What is Monarchy?

Monarchy is a Linux system built on **Slackware**, one of the oldest and
simplest Linux distributions. Its goal is to be as easy to use day to day
as a Mac, while keeping the honesty and simplicity of Slackware.

What that means for you:

- **Everything is a plain text file.** Settings live in ordinary files
  under `/etc` that you can open and read.
- **No hidden machinery.** Monarchy uses Slackware's classic start-up
  scripts in `/etc/rc.d`. There is no systemd and no background service
  you did not ask for.
- **You are in charge.** Software is installed as explicit packages. Nothing
  installs or updates itself behind your back.
- **One calm desktop.** A top bar called the **Crown Bar**, a quick
  launcher, and simple keyboard shortcuts.

The `monarchy` command is your control panel. Type `monarchy help` to see
what it can do, or just type `monarchy` to open the **Control Center** menu.

## 2. Getting the ISO and making a USB stick

An ISO is a disk image file that you copy onto a USB stick to boot the
installer.

**Today there is no ready-made Monarchy ISO to download.** Until one is
published on the [GitHub releases page](https://github.com/ALH477/Monarchy/releases),
you build it yourself from the official Slackware 15.0 DVD:

1. Download `slackware64-15.0-install-dvd.iso` from a Slackware mirror,
   for example <https://mirrors.slackware.com/slackware/slackware-iso/>,
   together with its checksum file.
2. Check the download:

   ```sh
   sha256sum slackware64-15.0-install-dvd.iso
   ```

   Compare the result with the checksum published next to the ISO.
3. Get the Monarchy repository and add Monarchy to the ISO. This needs
   `xorriso`:

   ```sh
   git clone https://github.com/ALH477/Monarchy.git
   cd Monarchy
   installer/monarchy-iso-build.sh --slackware-iso slackware64-15.0-install-dvd.iso \
       --output monarchy-slackware64-15.0.iso \
       --sets base,security,x11-minimal,desktop-deps
   ```

   The `--sets` list includes the desktop. The resulting ISO contains the
   stock Slackware installer plus a `/monarchy` folder with Monarchy's
   package selections, scripts and this handbook.

**Write the ISO to a USB stick.** Plug in a USB stick of 4 GB or more.
**Everything on the stick will be erased.** Find its device name first:

```sh
lsblk
```

Look for the stick by its size, for example `/dev/sdb`. Be careful: picking
the wrong device can erase another disk. Then, as root:

```sh
dd if=monarchy-slackware64-15.0.iso of=/dev/sdX bs=4M status=progress oflag=sync
```

Replace `/dev/sdX` with your stick's device (not a partition like
`/dev/sdb1`).

## 3. Installing Monarchy

Installing uses Slackware's own installer, `setup`. Take your time; nothing
is written to disk until you confirm.

1. **Boot from the USB stick.** You may need to open your computer's boot
   menu (often F12, F11, Esc or F2) and choose the stick.
2. At the boot prompt, press **Enter**.
3. Choose your keyboard layout when asked, then log in as **root**.
4. **Prepare the disk.** Use `cfdisk` (BIOS/MBR disks) or `cgdisk`
   (UEFI/GPT disks) to create partitions. A simple layout is one Linux
   partition for the system and one swap partition. If you want disk
   encryption, see [docs/SECURITY.md](SECURITY.md).
5. Start the installer:

   ```sh
   setup
   ```

6. In `setup`, work through the menu:
   - **ADDSWAP**: choose your swap partition.
   - **TARGET**: choose the partition for the system and format it.
   - **SOURCE**: install from the USB stick / DVD.
   - **SELECT**: choose which Slackware series to install. For the
     desktop, keep at least **A**, **AP**, **L**, **N** and **X**.
   - **INSTALL**: choose **tagpath** when asked for the prompting mode,
     and enter the folder with Monarchy's package lists:
     `/cdrom/monarchy/tagfiles` (if that does not exist, try
     `/mnt/cdrom/monarchy/tagfiles`). The tagfiles tell the installer
     exactly which packages Monarchy needs, including the libraries the
     desktop depends on.
7. Finish the remaining `setup` questions (bootloader, network, root
   password) and create a normal user account when asked.
8. **Apply Monarchy's settings** before rebooting. Exit to the shell; the
   new system is mounted at `/mnt`:

   ```sh
   /cdrom/monarchy/installer/monarchy-postinstall.sh --dry-run --root /mnt
   /cdrom/monarchy/installer/monarchy-postinstall.sh --apply --root /mnt
   ```

   If you already rebooted, copy the `/monarchy` folder from the stick to
   the installed system and run `installer/monarchy-postinstall.sh --apply`
   there as root.
9. **Install Monarchy itself** (the `monarchy` command, the setup wizard
   and the desktop defaults). From the repository copy on the installed
   system:

   ```sh
   cd slackbuilds/monarchy-desktop
   ./monarchy-desktop.SlackBuild
   installpkg /tmp/monarchy-desktop-*.txz
   ```

10. **Build the desktop programs.** Openbox, tint2, rofi and a few others
    come from SlackBuilds.org, not from Slackware itself. See
    [packages/README.md](../packages/README.md) and
    [Appendix: for hackers](#appendix-for-hackers).
11. Reboot and remove the USB stick.

## 4. First boot and the setup wizard

Log in with the user account you created. Then run the setup wizard as
root (or with `doas`/`sudo`):

```sh
monarchy setup
```

The wizard asks six things:

1. The computer's **hostname** (its name on the network).
2. Your **timezone**, for example `America/Los_Angeles`.
3. Your **keyboard layout**, for example `us`.
4. The **display scale** (1, 1.25, 1.5 or 2) for high-resolution screens.
5. The **screensaver** style and how many idle minutes before it starts.
6. **Inbound network ports** to allow. Leave this blank unless you run a
   server such as SSH.

It saves your answers in `/etc/monarchy/monarchy.conf` and
`/etc/monarchy/firewall.conf`, and applies the hostname, timezone and
keyboard layout to the system.

Start the desktop:

```sh
startx
```

## 5. A tour of the desktop

**The Crown Bar** runs along the top of the screen:

- On the left, the shield logo and **MONARCHY** open the quick launcher. Right-click it to
  open the Control Center.
- In the middle are your open windows. Click a window's name to switch to
  it.
- On the right are the system tray, the battery level (on laptops) and the
  clock.

**The launcher.** Press **Super+Space** (Super is the key with the Windows
or Command logo). Type to search, use the arrow keys, and press Enter:

- **Control Center**, **Security Status**, **Wi-Fi**, **Audio**,
  **Display**, **Screensaver Preview**, **Power**, **System Setup** and
  **Welcome Guide** (this handbook).
- **Terminal (xterm)** opens a terminal window.
- **Applications** shows all installed programs, including AppImages you
  added with `monarchy app`.

**The right-click menu.** Right-click on an empty part of the desktop to
open the Monarchy menu, with the Control Center, Security Check, this
Welcome Guide, and Power options (Suspend, Reboot, Power Off).

**Keyboard shortcuts** (Super is the Windows/Command key):

| Shortcut | What it does |
|---|---|
| `Super+Space` | Open the launcher |
| `Super+Return` | Open a terminal |
| `Alt+Tab` or `Super+Tab` | Switch between windows |
| `Super+Q` or `Alt+F4` | Close the window |
| `Super+M` | Minimize the window |
| `Super+Left` / `Super+Right` | Snap the window to the left / right half |
| `Super+Up` | Maximize or restore the window |
| `Super+Down` | Restore a maximized window |
| `Super+1` … `Super+4` | Switch to workspace 1 to 4 |
| `Super+Shift+1` … `Super+Shift+4` | Move the window to workspace 1 to 4 |
| `Super+L` | Start the screensaver |
| `Super+Shift+S` | Take a screenshot (saved in `~/Pictures`) |
| Volume keys | Louder, quieter, mute |
| Brightness keys | Brighter, dimmer screen |

**Note:** the screensaver does not ask for a password yet, so it is not a
screen lock. Lock your computer another way if others can reach it.

## 6. Wi-Fi, sound, display and power

**Wi-Fi.** Find nearby networks, then connect:

```sh
monarchy wifi scan
doas monarchy wifi connect "My Network"
```

It asks for the Wi-Fi password. Check the connection with
`monarchy wifi status`. If your computer has no Wi-Fi card, it tells you
that no wireless interface was found.

**Sound.** Use the volume keys, or:

```sh
monarchy audio status
monarchy audio up
monarchy audio down
monarchy audio mute
monarchy audio devices
```

If sound is too quiet, `alsamixer` (included with Slackware) lets you
raise each channel.

**USB audio interfaces (plug in and power on).** Plug in a class-compliant USB
audio interface before booting (or hotplug it later) and MonarchyOS discovers it
automatically via `/etc/rc.d/rc.audio`, starts `jackd` at low latency
(`48000 Hz / 64x2 = 2.67 ms` by default), launches `demod-rt` on isolated DSP
core 2, and connects its inputs and outputs without overriding manual routing.
Check the login banner `Audio:` line or run `/etc/rc.d/rc.audio status` and
`JACK_PROMISCUOUS_SERVER=audio jack_lsp -c`. See `docs/AUDIO.md` to pin a
specific interface or adjust buffer size.

**Display.** Make text larger on high-resolution screens, or use a second
monitor:

```sh
monarchy display status
monarchy display scale 1.5
monarchy display mirror
monarchy display extend
```

Scale changes apply fully the next time you start the desktop.

**Power.**

```sh
monarchy power status
monarchy power suspend
monarchy power reboot
monarchy power poweroff
```

You can also use the right-click menu's **Power** submenu.

## 7. Installing apps

### AppImages (the easy way)

An **AppImage** is a program packed into a single file. You download it,
and it runs. There is no store, no background service, and removing the
file removes the app. Monarchy treats AppImages as the first choice for
adding apps.

1. Download an AppImage from the app's official website.
2. Add it:

   ```sh
   monarchy app add ~/Downloads/SomeApp-x86_64.AppImage
   ```

   Or let Monarchy download it (only `https://` addresses are accepted):

   ```sh
   monarchy app add https://example.org/SomeApp-x86_64.AppImage
   ```

3. Monarchy copies it to `~/Applications`, makes it runnable, prints its
   **SHA256** fingerprint (compare it with the one on the download page if
   one is published), and adds a menu entry. It does **not** start the app.
4. Open the app from the launcher (**Super+Space**, then **Applications**),
   or run it:

   ```sh
   monarchy app run SomeApp-x86_64
   ```

See what you have installed, and remove an app:

```sh
monarchy app list
monarchy app remove SomeApp-x86_64
```

Only add AppImages from people and websites you trust: an AppImage is a
program, and it can do anything your user account can do.

If an AppImage says it cannot mount itself, FUSE is not available. Run it
without FUSE like this:

```sh
~/Applications/SomeApp-x86_64.AppImage --appimage-extract-and-run
```

### Flatpak (optional)

[Flathub](https://flathub.org/) offers many apps as Flatpaks. Flatpak is
**not installed by default**. It adds its own storage system (OSTree),
sandboxes, background portal services started over D-Bus, polkit
permission checks, and runtimes downloaded from remote servers that update
on their own schedule. That is more hidden machinery than Monarchy wants
by default, so you turn it on only if you want it.

```sh
monarchy flatpak status
monarchy flatpak enable
```

`enable` shows the exact list of SlackBuilds.org packages to build, asks
you to confirm, and then, if Flatpak is installed, adds Flathub **for your
user account only**. It never builds or installs anything for you. To undo:

```sh
monarchy flatpak disable
```

### Slackware packages and SlackBuilds (for tinkerers)

Slackware's own packages are managed with `installpkg`, `upgradepkg` and
`removepkg`. Extra software comes from
[SlackBuilds.org](https://slackbuilds.org/), as build scripts you read and
run yourself. Check one before building it:

```sh
scripts/monarchy-sb-verify.sh /path/to/slackbuild-directory
```

## 8. Gaming

Yes, you can play games on Slackware, and so on Monarchy. The usual route
is Slackware's **multilib** packages (32-bit libraries that many games
need) plus **Steam** with **Proton**, which runs many Windows games. Steam
is also available as a Flatpak if you enabled Flatpak.

Monarchy does **not** set this up by default. A ready-made, opt-in gaming
profile is on the roadmap. Until then, gaming is a manual setup for
experienced users.

## 9. Updates

Slackware publishes security updates. Install them with `slackpkg`, as
root:

1. Once, choose a mirror: edit `/etc/slackpkg/mirrors` and uncomment one
   Slackware 15.0 mirror line.
2. Then, regularly:

   ```sh
   slackpkg update
   slackpkg upgrade-all
   ```

Read the Slackware security advisories at
<https://www.slackware.com/security/> to see what each update fixes.
When a configuration file you changed has a new version, `slackpkg` offers
to keep yours or install the new one as `.new`; review `.new` files before
replacing anything.

AppImages do not update themselves. Download a newer version and add it
again (remove the old one first).

## 10. Security basics

Monarchy ships a security baseline: a firewall, kernel hardening settings,
and SSH settings.

```sh
monarchy security check       # report what is and is not in place
monarchy security dry-run     # show what applying would change
doas monarchy security apply  # apply it, keeping backups
monarchy security firewall    # show the firewall status
```

The firewall's rules are in `/etc/monarchy/firewall.conf`. By default it
blocks incoming connections unless you list a port. After editing it:

```sh
doas /etc/rc.d/rc.firewall restart
```

Backups of changed files are kept in `/var/backups/monarchy/`. More detail
is in [docs/SECURITY.md](SECURITY.md).

## 11. Backups

Keep a copy of your personal files on an external disk. Plug the disk in,
find where it is mounted (for example `/mnt/backup`), and copy your home
folder with `rsync`:

```sh
rsync -a --info=progress2 "$HOME/" /mnt/backup/home-backup/
```

Run the same command again later to copy only what changed. `rsync` is part
of Slackware; if it is missing, install the `rsync` package from the
Slackware `n` series. If you encrypted your disk, also keep a backup of the
LUKS header as described in [docs/SECURITY.md](SECURITY.md).

## 12. Troubleshooting and help

| Problem | What to try |
|---|---|
| The desktop does not start with `startx` | Check that Openbox and the other desktop programs are installed (step 10 of installing). Look at `~/.xsession-errors`. |
| `monarchy: command not found` | The `monarchy-desktop` package is not installed yet (step 9 of installing). |
| Wi-Fi networks are not listed | Run `monarchy wifi status`. Some cards need firmware from the `kernel-firmware` package. |
| No sound | Run `monarchy audio devices` and `alsamixer`; press `M` in `alsamixer` to unmute a channel. |
| An AppImage will not start | Try `--appimage-extract-and-run` as shown in [Installing apps](#7-installing-apps). |
| An app does not appear in Applications | Run `monarchy app list` and check it has a "menu entry". |
| Text is too small or too large | `monarchy display scale 1.25` (or 1, 1.5, 2). |

For help, or to report a problem, open an issue at
<https://github.com/ALH477/Monarchy/issues>. Please include what you did,
what you expected, and what happened, with the exact error message.

## Appendix: for hackers

- **Layout.** `scripts/monarchy` is the control CLI. Configuration is in
  `/etc/monarchy/`. Start-up hooks are appended to `/etc/rc.d/rc.local`
  between `# BEGIN MONARCHY` and `# END MONARCHY`. See
  [ARCHITECTURE.md](ARCHITECTURE.md).
- **Installer.** `installer/monarchy-gen-tagfiles.sh` turns
  `packages/*.list` into Slackware tagfiles. `installer/monarchy-iso-build.sh`
  adds the `/monarchy` overlay to a stock ISO.
  `installer/monarchy-postinstall.sh` applies the baseline and never
  overwrites admin-owned `/etc/monarchy/*.conf` files; differing defaults
  are written as `.new`.
- **Packages.** `slackbuilds/monarchy-desktop/` installs `/usr/bin/monarchy`,
  `/usr/sbin/monarchy-setup`, the launcher and defaults in `/etc/skel`.
  Desktop programs from SlackBuilds.org are listed in
  `packages/x11-minimal.list`; their own SlackBuilds.org dependencies
  (`imlib2`, `giblib`, `xcb-util-xrm`, `libass`) must be built first.
- **AppImages.** `monarchy app` is per user: files in `~/Applications`,
  entries named `~/.local/share/applications/monarchy-app-<name>.desktop`,
  icons extracted with the AppImage runtime's `--appimage-extract` into
  `~/.local/share/icons/monarchy-apps/`. No daemon watches these folders;
  entries change only on `add` and `remove`. FUSE comes from `fuse` and
  `fuse3` in `packages/base.list`.
- **Flatpak.** The optional chain is in `packages/flatpak-optional.list`
  and is not part of any default set.
- **Security tooling.** `scripts/monarchy-sb-verify.sh`,
  `scripts/monarchy-safe-extract.sh`, `tools/monarchy-confcheck/` and
  `tools/monarchy-fwcheck/`. See [SECURITY.md](SECURITY.md) and
  [EXSECUTOR.md](EXSECUTOR.md).
- **Testing.** `vm/` has a QEMU/KVM harness for Slackware guests.

### Framework 13 RISC-V & Local DeMoD Audio

Monarchy includes a rootless SD-card image builder (`image/monarchy-sd-image.sh`), a mainline Linux >= 6.13 `PREEMPT_RT` kernel fragment (`kernel/riscv64/jh7110-rt.config`), and local core-pinned DeMoD audio support (`/etc/monarchy/demod.conf`, `/etc/rc.d/rc.demod`, `demod-user-start`). The SD image supports dual kernels (default Linux 6.18.71 `PREEMPT_RT` with forward-ported FML13V01 DC8200/HDMI display drivers, plus the official 6.6.20 display fallback), USB peripherals, and first-boot SSH (expired SHA-512 password; remove `/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf` once your SSH key is installed). See `boards/framework13-riscv/README.md`, `docs/SECURITY.md`, and `docs/DEMOD.md`.
