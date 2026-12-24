# Monarchy Desktop (Openbox + Crown Bar)

Monarchy's X11 desktop aims for macOS-level daily ease of use without leaving
Slackware behind: plain-text configs, zero systemd, zero hidden daemon sprawl,
and a visual identity that is unmistakably Monarchy rather than a generic
traffic-light clone. The look is a restrained, professional workstation:
layered charcoal-obsidian surfaces with brushed champagne-gold accents used
sparingly.

## Visual Identity

Executive Obsidian & Brushed Champagne Gold:

| Role | Hex | Usage |
|---|---|---|
| Canvas | `#111214` | Desktop fallback color, terminal background |
| Surface | `#17181B` | Crown Bar, titlebars, menus, launcher, notifications, GTK headerbars |
| Inactive title | `#131417` | Inactive window titlebars |
| Elevated / Hover | `#1F2126` | Hover states, selected launcher row, Alt+Tab highlight |
| Hairline / Divider | `#2A2D34` | 1px borders, Crown Bar bottom edge, inactive window borders |
| Champagne Gold | `#C5A059` / `#D6B676` | 1px active window border, 2px active-task underline, focus cues |
| Primary text | `#ECEBE6` | Active titles, menus, terminal foreground |
| Muted ash | `#8D9099` | Inactive text, window buttons at rest, placeholders |
| Crimson | `#A63A3A` | Close button hover/press, urgent tasks, critical notifications |

The `corona.exsc` and `imperium.exsc` screensavers keep their original
royal-gold/crimson palette; the desktop uses the calmer executive calibration.

- **Crown Bar (`tint2`):** 30px `#17181B` top panel with a 1px `#2A2D34`
  bottom hairline, left `MONARCHY` launcher trigger, quiet muted-ash task
  titles, a 2px champagne-gold underline on the active task (no filled boxes),
  and right monospace battery/clock telemetry (`%a %b %d   %H:%M`).
- **Monarchy Openbox Theme:** Flat `#17181B` active / `#131417` inactive
  titlebars with generous padding, crisp 1px gold active borders, 11x11
  geometric `CIML` controls (muted at rest, champagne on hover, crimson on
  close hover), and a clean Alt+Tab OSD on `#17181B` with an elevated
  `#1F2126` highlight.
- **Unified Launcher (`monarchy-launcher`):** `Super+Space` opens a centered
  560px Spotlight-style `rofi` modal (falling back automatically to `dmenu`)
  with both Monarchy system actions and desktop applications.
- **Fonts (`desktop/fontconfig/99-monarchy-fonts.conf`):** Antialiasing,
  slight hinting, RGB subpixel order, `lcddefault` LCD filter; sans prefers
  Inter, Liberation Sans, DejaVu Sans; monospace prefers JetBrains Mono,
  Liberation Mono, DejaVu Sans Mono. Inter and JetBrains Mono are optional;
  Slackware's stock Liberation/DejaVu fonts are the fallbacks.
- **GTK3 / GTK2 (`desktop/gtk/`):** GTK3 uses Adwaita-dark plus
  `gtk.css` overrides (headerbars, selections, focus rings, thin scrollbars);
  legacy GTK2 apps get matching colors from `~/.gtkrc-2.0`.
- **Notifications (`desktop/dunst/dunstrc`):** Top-right popups 36px below the
  Crown Bar, `#17181B` with a 1px border (champagne gold for normal,
  crimson for critical), Sans 10, 12px padding. `~/.xinitrc` starts `dunst`
  only if it is installed.
- **Wallpaper (`desktop/wallpaper/monarchy-wallpaper.svg`):** 1920x1080
  charcoal-obsidian radial vignette, ultra-fine grid, hairline frame, and a
  ~3.5% opacity crown watermark. `~/.xinitrc` applies it with
  `feh --no-fehbg --bg-fill` when `feh` and the file are present, otherwise
  falls back to `xsetroot -solid "#111214"`.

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
