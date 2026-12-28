# monarchy-dwm

Monarchy-themed build of suckless **dwm 6.8**, offered as a crisp, zero-bloat
tiling X11 session alongside Monarchy's default Openbox session.

## Theme & Defaults

- **Palette:** Christendom heraldic tinctures matching `desktop/openbox/themes/Monarchy`
  and `desktop/skel/.Xresources` (Sable `#181614` / `#211E1B`, hairline `#2E2A24`,
  Argent vellum `#EFE9DC`, Or gold leaf `#C6A14A` / `#DEC073`).
- **Tags:** Roman numerals `I` through `IX`.
- **Framing:** `borderpx = 2`, `resizehints = 0` (no terminal edge gaps),
  `mfact = 0.55`, antialiased font (`Monospace:size=10:antialias=true:autohint=true`).
- **Layouts:** `[=]` tile (default), `[~]` floating, `[M]` monocle.
- **Status bar:** Pure POSIX `/proc` + `/sys` readout in `xinitrc.monarchy-dwm`
  showing DeMoD audio state, battery (when present), load, RAM, and date/time.
- **Keybindings (`Mod4` / Super):**
  - `Super + Enter` — terminal (`xterm`, `urxvt`, or `st`)
  - `Super + Shift + Enter` — zoom focused window to master
  - `Super + d` / `Super + p` — Monarchy-themed `dmenu_run`
  - `Super + Shift + d` — `monarchy-launcher`
  - `Super + q` / `Super + Shift + c` — close window
  - `Super + f` / `Super + t` / `Super + Shift + f` — monocle / tile / floating
  - `Super + Shift + Space` — toggle floating
  - `Super + j / k` — focus next / previous window
  - `Super + h / l` — shrink / grow master area
  - `Super + w` — `monarchy wallpaper next`
  - `Super + Shift + h` — open `monarchy-handbook` in terminal
  - `Super + Shift + l` — `monarchy-screensaver`
  - `Super + 1..9` — switch tag `I..IX` (`+ Shift` to move window)
  - `Super + Shift + q` — exit dwm

## Building on Slackware / Monarchy

```sh
cd slackbuilds/monarchy-dwm
curl -LO https://dl.suckless.org/dwm/dwm-6.8.tar.gz
./monarchy-dwm.SlackBuild
installpkg /tmp/monarchy-dwm-6.8-*-1_monarchy.txz
```

## Switching Sessions

Openbox remains the default session. To use `dwm`:

- **Per user:** `mkdir -p ~/.config/monarchy && echo dwm > ~/.config/monarchy/session`
  (or copy `/etc/X11/xinit/xinitrc.monarchy-dwm` to `~/.xinitrc`).
- **System-wide (Slackware `xwmconfig` style):** point `/etc/X11/xinit/xinitrc`
  at `/etc/X11/xinit/xinitrc.monarchy-dwm` or write `dwm` to `/etc/monarchy/session`.
