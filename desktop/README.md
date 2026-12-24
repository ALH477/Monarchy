# Monarchy Desktop (Openbox + Crown Bar)

Monarchy's X11 desktop aims for macOS-level daily ease of use without leaving
Slackware behind: plain-text configs, zero systemd, zero hidden daemon sprawl,
and a visual identity that is unmistakably Monarchy rather than a generic
traffic-light clone.

## Visual Identity

The desktop shares the exact palette of `corona.exsc` and `imperium.exsc`:

| Role | Hex | Usage |
|---|---|---|
| Obsidian | `#121110` / `#1A1816` | Bar, menus, inactive/active titlebars, terminal background |
| Sovereign Gold | `#C9A227` / `#E0BC4B` | 1px active window border, Crown Bar bottom hairline, selection |
| Crimson Seal | `#8C2323` | Close button hover/press, urgent tasks |
| Warm Ivory | `#EAE4D3` | Primary text, terminal foreground |
| Muted Slate | `#8E887B` | Inactive text, placeholders |

- **Crown Bar (`tint2`):** 28px obsidian top panel with a 1px Sovereign Gold
  bottom hairline, left `MONARCHY` launcher trigger, clean taskbar, and right
  monospace battery/clock telemetry.
- **Monarchy Openbox Theme:** Flat obsidian titlebars, crisp 1px gold active
  borders, and left-aligned geometric `CIML` controls (Close, Minimize,
  Maximize, then title) drawn with 9x9 XBM bitmaps.
- **Unified Launcher (`monarchy-launcher`):** `Super+Space` opens `rofi`
  (falling back automatically to `dmenu`) with both Monarchy system actions
  and desktop applications.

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

## Laptop Ergonomics

- **Touchpad:** `desktop/xorg.conf.d/30-monarchy-touchpad.conf` enables
  `libinput` natural scrolling, tap-to-click, two-finger right-click
  (`clickfinger`), and disable-while-typing.
- **HiDPI:** Adjust scaling at any time with `monarchy display scale 1.5`
  (updates `Xft.dpi` in `~/.Xresources` cleanly).
- **ACPI:** `desktop/acpi/monarchy-acpi-handler.sh` handles brightness,
  volume, and lid-close suspend.
