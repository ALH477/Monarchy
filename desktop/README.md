# Monarchy Desktop (Openbox + Crown Bar)

Monarchy's X11 desktop aims for macOS-level daily ease of use without leaving
Slackware behind: plain-text configs, zero systemd, zero hidden daemon sprawl,
and a visual identity that is unmistakably Monarchy rather than a generic
traffic-light clone. The look is a restrained, professional
workstation grounded in the historical heraldry of Christendom: layered
Sable (iron-gall / choir oak) surfaces with Or (burnished gold leaf) accents used sparingly.

## Visual Identity

Christendom heraldic tinctures (dark workstation register):

| Tincture | Role | Hex | Usage |
|---|---|---|---|
| Sable (iron-gall / choir oak) | Canvas | `#121110` | Desktop fallback color, terminal background |
| Sable | Surface | `#181614` | Crown Bar, titlebars, menus, launcher, notifications, GTK headerbars |
| Sable | Inactive title | `#141210` | Inactive window titlebars |
| Sable | Elevated / Hover | `#211E1B` | Hover states, selected launcher row, Alt+Tab highlight |
| Sable | Hairline / Divider | `#2E2A24` | 1px borders, Crown Bar bottom edge, inactive window borders |
| Or (burnished gold leaf) | Accent | `#C6A14A` / `#DEC073` | 1px active window border, 2px active-task underline, focus cues |
| Argent (vellum parchment) | Primary text | `#EFE9DC` | Active titles, menus, terminal foreground |
| Argent | Scriptorium ash | `#9B9283` | Inactive text, window buttons at rest, placeholders |
| Gules (royal wax seal vermilion) | Critical | `#8E2424` | Close button hover/press, urgent tasks, critical notifications |
| Azure (ultramarine / lapis lazuli) | Informational | `#3B6291` / `#2C4A70` | Subtle link accent in GTK3 and terminal blue |

The `corona.exsc` and `imperium.exsc` screensavers keep their original
royal-gold/crimson palette; the desktop uses the calmer heraldic calibration.

- **Crown Bar (`tint2`):** 30px `#181614` top panel with a 1px `#2E2A24`
  bottom hairline, left `✠ MONARCHY` launcher trigger (the Maltese cross
  `U+2720` falls back to DejaVu Sans, which ships it), quiet scriptorium-ash task
  titles, a 2px Or underline on the active task (no filled boxes),
  and right monospace battery/clock telemetry (`%a %b %d   %H:%M`).
- **Monarchy Openbox Theme:** Flat `#181614` active / `#141210` inactive
  titlebars with generous padding, crisp 1px Or active borders, 11x11
  geometric `CIML` controls (muted at rest, gold on hover, Gules on
  close hover), and a clean Alt+Tab OSD on `#181614` with an elevated
  `#211E1B` highlight.
- **Unified Launcher (`monarchy-launcher`):** `Super+Space` opens a centered
  560px Spotlight-style `rofi` modal with a `✠ Monarchy` prompt (falling
  back automatically to `dmenu`) with both Monarchy system actions and desktop applications.
- **Fonts (`desktop/fontconfig/99-monarchy-fonts.conf`):** Antialiasing,
  slight hinting, RGB subpixel order, `lcddefault` LCD filter; serif prefers
  EB Garamond, Liberation Serif, DejaVu Serif; sans prefers
  Inter, Liberation Sans, DejaVu Sans; monospace prefers JetBrains Mono,
  Liberation Mono, DejaVu Sans Mono. EB Garamond, Inter and JetBrains Mono
  are optional;
  Slackware's stock Liberation/DejaVu fonts are the fallbacks.
- **GTK3 / GTK2 (`desktop/gtk/`):** GTK3 uses Adwaita-dark plus
  `gtk.css` overrides (headerbars, selections, focus rings, thin scrollbars);
  legacy GTK2 apps get matching colors from `~/.gtkrc-2.0`.
- **Notifications (`desktop/dunst/dunstrc`):** Top-right popups 36px below the
  Crown Bar, `#181614` with a 1px border (Or for normal,
  Gules for critical), Sans 10, 12px padding. `~/.xinitrc` starts `dunst`
  only if it is installed.
- **Wallpaper (`desktop/wallpaper/monarchy-wallpaper.svg`):** 1920x1080
  warm iron-gall radial vignette (`#1A1714` center to `#0D0C0B` edges), an
  illuminated-manuscript double hairline border with small corner crosslets
  (~9% opacity), and a ~5.5% opacity gold-line watermark of the imperial
  arched cross-crown (*Reichskrone* type: banded circlet with a taller front
  plate, single high arch, Cross Pattee finial) above a *Globus Cruciger*
  (orb with equatorial and meridian bands, Cross Pattee), inscribed
  `CHRISTUS REGNAT` in tracked roman capitals (~7% opacity). `~/.xinitrc`
  applies it with `feh --no-fehbg --bg-fill` when `feh` and the file are
  present, otherwise falls back to `xsetroot -solid "#121110"`.

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `Super+Space` | Quick Launcher (`monarchy-launcher`) |
| `Super+Return` | Terminal (`xterm`) |
| `Alt+Tab` / `Super+Tab` | Switch windows |
| `Super+Q` / `Alt+F4` | Close window |
| `Super+M` | Minimize window |
| `Super+Left` / `Super+Right` | Snap window to left / right half |
| `Super+Up` / `Super+Down` | Toggle maximize / restore |
| `Super+1..4` | Switch to workspace I..IV |
| `Super+Shift+1..4` | Move window to workspace I..IV |
| `Super+L` | Start Exsecutor screensaver |
| `Super+Shift+S` | Screenshot to `~/Pictures/` (`scrot`) |
| Volume / Brightness keys | Adjust audio (`monarchy audio`) and backlight |

## Installing

Use the unified CLI (creates timestamped backups before overwriting):

```sh
scripts/monarchy desktop install --user-home "$HOME"
scripts/monarchy desktop check --user-home "$HOME"
```

For a staged root or live Slackware system:

```sh
doas scripts/monarchy desktop install --root / --user-home /home/alice
```

Then start X11 with `startx`.

### Installed files

| Source (`desktop/`) | Destination |
|---|---|
| `xorg.conf.d/30-monarchy-touchpad.conf` | `<root>/etc/X11/xorg.conf.d/30-monarchy-touchpad.conf` |
| `acpi/monarchy-acpi-handler.sh` | `<root>/etc/acpi/monarchy-acpi-handler.sh` |
| `bin/monarchy-launcher` | `<root>/usr/local/bin/monarchy-launcher` |
| `rofi/monarchy.rasi` | `<root>/etc/monarchy/rofi/monarchy.rasi` |
| `wallpaper/monarchy-wallpaper.svg` | `<root>/usr/share/backgrounds/monarchy/monarchy-wallpaper.svg` |
| `openbox/themes/Monarchy/openbox-3/*` | `<root>/usr/share/themes/Monarchy/openbox-3/` and `<user-home>/.themes/Monarchy/openbox-3/` |
| `skel/.xinitrc`, `skel/.Xresources` | `<user-home>/.xinitrc`, `<user-home>/.Xresources` |
| `openbox/rc.xml`, `menu.xml`, `autostart` | `<user-home>/.config/openbox/` |
| `tint2/tint2rc` | `<user-home>/.config/tint2/tint2rc` |
| `rofi/monarchy.rasi` | `<user-home>/.config/rofi/monarchy.rasi` |
| `fontconfig/99-monarchy-fonts.conf` | `<user-home>/.config/fontconfig/conf.d/99-monarchy-fonts.conf` |
| `gtk/gtk-3.0/settings.ini`, `gtk/gtk-3.0/gtk.css` | `<user-home>/.config/gtk-3.0/` |
| `gtk/.gtkrc-2.0` | `<user-home>/.gtkrc-2.0` |
| `dunst/dunstrc` | `<user-home>/.config/dunst/dunstrc` |

Re-running `install` changes nothing when files already match. When a file
differs, the old copy is saved under
`<root>/var/backups/monarchy/desktop-<timestamp>/` before it is replaced.
`check` reports missing or changed files and exits non-zero on drift.

## Laptop Ergonomics

- **Touchpad:** `desktop/xorg.conf.d/30-monarchy-touchpad.conf` enables
  `libinput` natural scrolling, tap-to-click, two-finger right-click
  (`clickfinger`), and disable-while-typing.
- **HiDPI:** Adjust scaling at any time with `monarchy display scale 1.5`
  (updates `Xft.dpi` in `~/.Xresources` cleanly).
- **ACPI:** `desktop/acpi/monarchy-acpi-handler.sh` handles brightness,
  volume, and lid-close suspend.
