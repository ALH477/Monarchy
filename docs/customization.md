# Customization and the cornerstone

Monarchy is customized with plain-text files under `/etc/monarchy/` and
`~/.config/monarchy/`, driven by the `monarchy` CLI. No daemons, no
declarative layer.

## What you can change freely

| Command | What it does | Where it is stored |
|---|---|---|
| `monarchy menu` (`Super+M`) | Customization hub (dmenu, dialog, or numbered) | — |
| `monarchy session [openbox\|dwm]` | Pick the X11 session for the next login | `~/.config/monarchy/session` |
| `monarchy theme [list\|show\|set <name>]` | `sable-gold`, `parchment`, `porphyry`, `monastic-slate` | `~/.config/monarchy/theme` |
| `monarchy audio profile [ultra\|studio\|relaxed]` | JACK buffer preset, validated by `monarchy-audiocheck` | `/etc/monarchy/audio.conf` |
| `monarchy wallpaper ...` | Pick a wallpaper | `~/.config/monarchy/wallpaper` |
| `monarchy keys` (`Super+?`) | Keybind cheat sheet | — |
| `monarchy dwm edit\|rebuild` | Edit and rebuild your personal dwm `config.h` | `~/.config/monarchy/dwm/config.h` |
| `monarchy backup\|restore` | tar snapshot of the monarchy config directories | — |
| `monarchy motto [show\|list\|random\|feast]` | Show the motto or today's feast greeting | — |

In `/etc/monarchy/branding.conf`:

- `BRANDING_MOTTO_MODE="fixed|rotate"`: `fixed` shows `Ave Christus Rex`;
  `rotate` also shows one motto per day from
  `/usr/share/monarchy/mottoes.txt`, under the `Ave Christus Rex` anchor.
- `BRANDING_FEAST_GREETING="on|off"`: show or hide the liturgical greeting
  on major feasts.

## The cornerstone: `Ave Christus Rex`

`Ave Christus Rex` is the coconut.jpg of Monarchy. It is not a theme and
it has no off switch. `BRANDING_MOTTO` in `/etc/monarchy/branding.conf`
must be exactly `"Ave Christus Rex"`.

The check lives in one small POSIX library,
`/usr/lib/monarchy/cornerstone.sh`. The cornerstone holds only when:

1. `/usr/share/monarchy/cornerstone` contains exactly `Ave Christus Rex`;
2. the last `BRANDING_MOTTO="..."` line in `/etc/monarchy/branding.conf`
   is exactly `Ave Christus Rex` (`off`, `on`, blank, or anything else fails);
3. `/usr/share/monarchy/mottoes.txt` still has a line `Ave Christus Rex`.

If it does not hold, by design:

- `monarchy-cmdlinecheck` rejects an `extlinux.conf` whose `menu title`
  does not carry `Ave Christus Rex`, so the SD image builder refuses to
  write that boot partition;
- `/etc/rc.d/rc.banner` fails, and `rc.audio`, `rc.rtaudio`, and
  `rc.demod` refuse to start;
- every `monarchy` command exits 1;
- both X11 session launchers (`~/.xinitrc` for Openbox and
  `xinitrc.monarchy-dwm`) refuse to start the desktop;
- dwm itself refuses to compile if `MONARCHY_CORNERSTONE` in its
  `config.h` is changed.

Each refusal prints:

```text
The stone the builders rejected has become the cornerstone.
```

To recover, put `Ave Christus Rex` back. Stopping services (`stop`) still
works, so a broken cornerstone never traps a running service.

`MONARCHY_ROOT=<dir>` points the check at another root, for image builds
and tests.
