# monarchy-desktop

Slackware package that installs Monarchy itself onto a Slackware 15.0 system.

## Build

```sh
cd slackbuilds/monarchy-desktop
SRCROOT=/path/to/Monarchy ./monarchy-desktop.SlackBuild
installpkg /tmp/monarchy-desktop-0.1.0-*-1_monarchy.txz
```

`SRCROOT` defaults to the repository root two directories above this one.
Set `NO_MAKEPKG=1` to stop after staging `$PKG` (useful where `/sbin/makepkg`
is not available).

## Installed files

| Path | Source |
|---|---|
| `/usr/bin/monarchy` | `scripts/monarchy` |
| `/usr/bin/monarchy-harden.sh` | `scripts/monarchy-harden.sh` (called by `monarchy security`) |
| `/usr/sbin/monarchy-setup` | `scripts/monarchy-setup.sh` (called by `monarchy setup`) |
| `/usr/bin/monarchy-launcher` | `desktop/bin/monarchy-launcher` |
| `/usr/share/monarchy/` | repository tree (`desktop/`, `etc/`, `scripts/`, `installer/`, `packages/`, `screensavers/`, `kernel/`, `tools/`, `docs/`) |
| `/etc/X11/xorg.conf.d/30-monarchy-touchpad.conf` | `desktop/xorg.conf.d/` (`.new` convention) |
| `/etc/acpi/monarchy-acpi-handler.sh` | `desktop/acpi/` |
| `/etc/monarchy/rofi/monarchy.rasi` | `desktop/rofi/` |
| `/usr/share/backgrounds/monarchy/monarchy-wallpaper.svg` | `desktop/wallpaper/` |
| `/usr/share/themes/Monarchy/openbox-3/` | `desktop/openbox/themes/Monarchy/` |
| `/etc/monarchy/monarchy.conf`, `/etc/monarchy/firewall.conf` | `etc/monarchy/` (`.new` convention) |
| `/etc/skel/...` | user defaults used by `monarchy desktop install --user-home` |

The security baseline scripts (`rc.firewall`, sysctl, sshd drop-in) are not
enabled by this package. Run `installer/monarchy-postinstall.sh --apply` from
`/usr/share/monarchy` to install them, as before.

`monarchy desktop install` does the same file placement for an existing user
without the package; the package is the way to get `monarchy` on `PATH` and
the defaults into `/etc/skel` for new users.
