# Monarchy package lists

Plain-text, curated lists of Slackware packages for a Monarchy system.
There is no dependency resolver: these lists say what the administrator
chose to install, and why. Install packages explicitly with `installpkg`.

## Format

- One Slackware package **name** per line, without version, architecture or
  build suffix (`bash`, not `bash-5.1.016-x86_64-1`).
- `#` starts a comment, on its own line or after a package name.
- Blank lines are ignored.
- A commented-out package name (`# twm`) is an alternative or optional
  choice, not part of the list.

## Lists

| File | Purpose |
|---|---|
| `base.list` | Minimal Slackware base system: SysV init, core userland, pkgtools, boot (BIOS and UEFI), logging, firmware, timezone data, `slackpkg`, Wi-Fi, ALSA, basic networking. |
| `security.list` | nftables, OpenSSH, GnuPG, cryptsetup, CA certificates, and OpenDoas (SlackBuilds.org). |
| `x11-minimal.list` | Traditional X11, `xf86-input-libinput`, `xterm`, `dialog`, the Monarchy Openbox + `tint2` + `rofi`/`dmenu` desktop stack, and the screensaver runtime (`mpv`, `xautolock`). |
| `desktop-deps.list` | Slackware libraries, fonts and drivers that X and the desktop need at run time (X libraries, `mesa`, core fonts, `pango`, `cairo`, `glib2`, ...). Select it together with `x11-minimal`. |
| `dev-exsecutor.list` | gcc/binutils/make toolchain, git, SlackBuild build tools, rsync, ShellCheck. |
| `flatpak-optional.list` | **Optional, not a default set.** The SlackBuilds.org chain for Flatpak, installed only if you opt in with `monarchy flatpak enable`. |

Names were checked against the Slackware 15.0 x86_64 package index and the
SlackBuilds.org 15.0 repository. Packages marked `slackbuild` are not part
of Slackware itself and must be built from SlackBuilds.org; read each
SlackBuild's `REQUIRES` and audit it first with
`scripts/monarchy-sb-verify.sh`.

`base.list` also includes `fuse` and `fuse3` (Slackware series `l`) so
type-2 AppImages can mount themselves, and `curl` (series `n`) for
`monarchy app add https://...`. If FUSE is unavailable, AppImages can run
with `--appimage-extract-and-run`.

### Optional: Flatpak

Flatpak is not in Slackware 15.0. `flatpak-optional.list` records the
SlackBuilds.org 15.0 chain, verified from the `REQUIRES` lines of the SBo
.info files, in build order: `bubblewrap`, `ostree`, `gcab`,
`appstream-glib`, `xdg-desktop-portal-gtk`, `flatpak`. `ostree` needs a
newer `expat` than Slackware 15.0 ships (`slackpkg update && slackpkg
upgrade expat`). The default audit skips `*-optional.list` files; audit
this one explicitly with `scripts/monarchy-pkg-audit.sh
packages/flatpak-optional.list`.

## Auditing

`scripts/monarchy-pkg-audit.sh` validates list syntax and, when an
installed-package database is available, reports which listed packages are
installed or missing:

```sh
# Syntax check only
scripts/monarchy-pkg-audit.sh --syntax-only

# On Slackware: compares against /var/log/packages
scripts/monarchy-pkg-audit.sh

# Against any package-record directory (e.g. a mounted install or a mock)
scripts/monarchy-pkg-audit.sh --pkg-dir /mnt/var/log/packages

# Specific lists
scripts/monarchy-pkg-audit.sh packages/base.list packages/security.list
```

It matches installed records by stripping the trailing
`-<version>-<arch>-<build>` from each file name in the package directory,
so `gnupg` and `gnupg2` are told apart. Exit status is 0 when everything
listed is installed (or syntax is valid in syntax-only mode), 1 on syntax
errors or missing packages, and 2 on usage errors. It never installs or
removes anything.

## Installing from a list

Slackware's `installpkg` takes package files. To install the listed
packages from a Slackware tree, resolve each name to its file yourself,
for example:

```sh
# Show the package file for each name in base.list (does not install)
grep -v '^[[:space:]]*#' packages/base.list | awk 'NF {print $1}' | while read -r name; do
    ls /mnt/slackware64/*/"$name"-[0-9]*.txz 2>/dev/null || echo "not found: $name"
done
```
