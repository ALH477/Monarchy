# Monarchy installer helpers

Plain Bash helpers around Slackware's native installer. Nothing here
replaces `setup`; the scripts only prepare Slackware tagfiles, add a
`/monarchy` directory to a stock Slackware ISO, and apply the Monarchy
baseline after installation.

| File | Purpose |
|---|---|
| `monarchy-gen-tagfiles.sh` | Turn `packages/*.list` into Slackware tagfiles |
| `monarchy-iso-build.sh` | Add a `/monarchy` overlay to a Slackware ISO (needs `xorriso`) |
| `monarchy-postinstall.sh` | Apply the baseline to a fresh Slackware root |
| `slackware64-15.0.series` | Package-to-series map generated from Slackware 15.0 `PACKAGES.TXT` |

## 1. Generate tagfiles

```sh
installer/monarchy-gen-tagfiles.sh --sets base,security --output-dir /tmp/tagfiles
installer/monarchy-gen-tagfiles.sh --sets base,security,x11-minimal,desktop-deps,dev-exsecutor --stdout
```

Output layout, one directory per series, as Slackware `setup` expects for
its **tagpath** prompt mode:

```
/tmp/tagfiles/a/tagfile
/tmp/tagfiles/ap/tagfile
...
/tmp/tagfiles/monarchy/tagfile    packages not in Slackware (SlackBuilds.org)
/tmp/tagfiles/SUMMARY.txt
```

Every package of every series is listed: `pkg:ADD` if it is in a selected
set, `pkg:SKP` otherwise. `installpkg` reads `pkg:ADD` as "install without
asking" and `pkg:SKP` as "skip". Packages from the lists that Slackware does
not ship (`opendoas`, `mpv`, `xautolock`, `shellcheck`) go to
`monarchy/tagfile` as `ADD`; build them from SlackBuilds.org and install
them afterwards with `installpkg`.

Series you leave unselected in setup's series menu are not installed at all,
whatever their tagfile says. For the default sets, select at least **A**,
**AP** and **N**.

Using the tagfiles during installation:

1. Copy the generated directory to a place the installer can read, for
   example a USB stick, or use `/monarchy/tagfiles` from the overlay ISO.
2. In `setup`, at **SELECT PROMPTING MODE**, choose **tagpath**.
3. Enter the directory that *contains* the series subdirectories, for
   example `/cdrom/monarchy/tagfiles`.

### Package closure

The lists name what Monarchy wants, and Slackware has no dependency
resolver, so the libraries those packages need must be listed explicitly.
Otherwise a tagpath install skips them (`libX11`, `mesa`, fonts, ...).

| Set | Adds |
|---|---|
| `base` | Also runtime data and hardware support: `aaa_terminfo`, `glibc-zoneinfo`, `kernel-firmware`, `pam`, `utempter`, `acpid`, `slackpkg`, UEFI boot (`elilo`, `grub`, `efibootmgr`, `efivar`), Wi-Fi (`wpa_supplicant`, `iw`, `libnl3`), ALSA (`alsa-lib`, `alsa-utils`). |
| `desktop-deps` | X client and server libraries, input libraries, core fonts, cursor theme, and the toolkit libraries used by Openbox, tint2, rofi, dunst and feh (`glib2`, `pango`, `cairo`, ...). Always select it together with `x11-minimal`. |

All listed packages are written as `ADD`, so the choice stays visible in the
tagfiles. The closure was checked by following the shared-library
dependencies (`DT_NEEDED`) of the executables and X modules in the stock
Slackware 15.0 packages, plus the libraries the SlackBuilds.org builds of the
desktop programs link against. SlackBuilds.org dependencies that Slackware
does not ship (`imlib2` for tint2/feh, `giblib` for scrot, `xcb-util-xrm` for
rofi, `libass` for mpv) are not in any list; build them yourself first.

## 2. Build an overlay ISO

```sh
installer/monarchy-iso-build.sh \
    --slackware-iso slackware64-15.0-install-dvd.iso \
    --output monarchy-slackware64-15.0.iso \
    --sets base,security \
    --dry-run
```

Remove `--dry-run` for the real build. It needs `xorriso` (and optionally
`bsdtar` for extraction). The script:

1. checks that the input is an ISO 9660 image and that the output does not
   already exist;
2. extracts the stock ISO into the work directory;
3. generates tagfiles into `monarchy/tagfiles/`;
4. copies `etc/`, `scripts/`, `packages/`, `installer/`, `kernel/`,
   `screensavers/`, `tools/`, `docs/`, `desktop/` and `slackbuilds/`, plus
   `README.md` and `LICENSE`, into `monarchy/`;
5. repacks with `xorriso -indev ... -outdev ... -boot_image any replay`,
   which keeps the original BIOS and UEFI boot setup.

Verify the download of the stock ISO against the mirror's checksums first.
After building, check that the overlay is present and the boot entries are
unchanged:

```sh
xorriso -indev monarchy-slackware64-15.0.iso -find /monarchy -maxdepth 2
xorriso -indev slackware64-15.0-install-dvd.iso -report_el_torito plain
xorriso -indev monarchy-slackware64-15.0.iso -report_el_torito plain
```

Status: the repack was tested only on a small synthetic El Torito ISO built
with `xorriso -as mkisofs` (overlay present, boot entry and system area
unchanged). No real Slackware ISO has been processed or booted yet.

## 3. Post-install

From the installed system, or from the installer shell with the target
mounted on `/mnt`:

```sh
# preview
installer/monarchy-postinstall.sh --dry-run --root /mnt

# apply
installer/monarchy-postinstall.sh --apply --root /mnt
```

On the running system, omit `--root` (default `/`).

The script:

1. runs `scripts/monarchy-harden.sh` against the root;
2. installs `/etc/monarchy/monarchy.conf` if it is missing. An existing
   different file (for example one written by `monarchy-setup`) is kept, and
   the shipped version is written as `monarchy.conf.new` for review. The
   same rule applies to `/etc/monarchy/firewall.conf` in the hardening step;
3. writes `/etc/HOSTNAME` from `MONARCHY_HOSTNAME` in the config that is in
   effect, if set;
4. appends the boot block to `/etc/rc.d/rc.local` between
   `# BEGIN MONARCHY` and `# END MONARCHY`, and makes `rc.local`
   executable. Existing content is kept and backed up. Running it again
   does not add the block twice;
5. installs the desktop system files and default user files into
   `/etc/skel`, the same way `monarchy desktop install` does;
6. prints a checklist for LUKS2/initrd, the bootloader and SSH lockout.

Use `--config FILE` to choose a different settings file. It is still only
installed when `/etc/monarchy/monarchy.conf` is missing.

To install Monarchy itself (`monarchy` on `PATH`, the setup wizard, and the
desktop defaults), build `slackbuilds/monarchy-desktop/`.

`tests/install-path-test.sh` checks that setup followed by post-install keeps
the chosen hostname, timezone, keymap and firewall ports.

## 4. In the NixOS laptop QEMU VM

See [vm/README.md](../vm/README.md) for the VM itself.

```sh
# host: optional overlay ISO
installer/monarchy-iso-build.sh --slackware-iso slackware64-15.0-install-dvd.iso \
    --output monarchy.iso
vm/monarchy-vm.sh install --iso monarchy.iso
```

In the installer, before `setup`, check where the media is:

```sh
ls /cdrom/monarchy /mnt/cdrom/monarchy 2>/dev/null
```

Then install with **tagpath** pointing at that `tagfiles` directory. After
`setup` finishes and before rebooting, the target is still mounted on
`/mnt`:

```sh
# from the host, after the install and enabling SSH in the guest:
vm/monarchy-vm.sh boot
vm/monarchy-vm.sh sync-repo
vm/monarchy-vm.sh smoke-test
# in the guest:
cd /root/Monarchy && installer/monarchy-postinstall.sh --dry-run
cd /root/Monarchy && installer/monarchy-postinstall.sh --apply
reboot
```

To run post-install from the installer shell instead, before rebooting,
copy this repository to `/mnt/root/Monarchy` and run it with `--root /mnt`.
The installer environment is minimal, so the installed system after the
first boot is the simpler place to run it.
