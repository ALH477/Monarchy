# MonarchyOS Exsecutor Screensavers

Original, deterministic 160x100 `rgb24` screensavers for **MonarchyOS** (`ALH477/Monarchy`), written in pure **Exsecutor** (`ALH477/exsecutor`). Zero hidden daemons, zero runtime frameworks, pure integer arithmetic.

## Effects

| Effect | ID | Source | Visual Description |
|---|---:|---|---|
| `corona` | `1` | `src/corona.exsc` | **Corona (The Sovereign Crown)** -- Royal-gold & crimson-velvet heraldic crown centered on an obsidian/crimson damask banner, double gold filigree border, deterministic rising golden torchlight embers, sweeping metallic sheen, and crisp 5x7 `MONARCHY` / `ONE CROWN` glyphs. |
| `imperium` | `2` | `src/imperium.exsc` | **Imperium (Phosphor Sovereign)** -- Minimalist UNIX/Slackware dark amber CRT phosphor field with three layered golden/amber sine-wave interference ribbons, authentic CRT scanlines & vertical refresh sweep, oscilloscope graticule, pulsing/rotating sovereign diamond crest, and corner `MONARCHY` / `IMPERIUM` telemetry. |

### Upstream `exsecutor-somnium` Effects (13 additional effects)

When `slackbuilds/exsecutor-somnium` is installed (or `--somnium-bin <path>` is passed), `monarchy-screensaver` also runs all 13 upstream `SOM1` effects: `plasma` (0), `ignis` (1), `vita` (2), `pluvia` (3), `stellae` (4), `cuniculus` (5), `abyssus` (6), `titulus` (7), `signum` (8), `fulmen` (9), `cruor` (10), `pyramis` (11), and `edictum` (12). Run `monarchy-screensaver --list` to see all 15.

## Protocol (`SOM1`)

Each binary reads an exact **17-byte** binary request from `stdin` (followed by EOF) and streams raw 160x100 `rgb24` frames (`48,000` bytes/frame) to `stdout`:

| Offset | Size | Field |
|---:|---:|---|
| `0..3` | 4 B | ASCII magic `SOM1` (`0x53 0x4F 0x4D 0x31`) |
| `4` | 1 B | `u8` effect ID (`1` for `corona`, `2` for `imperium`) |
| `5..8` | 4 B | `u32 LE` frames to skip (`praetermitte`) |
| `9..12` | 4 B | `u32 LE` frames to render (`tabulae`) |
| `13..16` | 4 B | `u32 LE` PRNG seed (`semen`; `0` falls back to `0x9E3779B9`) |

## Building

### Makefile (recommended)

```sh
make EXSECUTOR_DIR=/path/to/exsecutor          # build/corona and build/imperium (C11 backend)
make ref EXSECUTOR_DIR=/path/to/exsecutor      # build/*.ref freestanding fasmg backend
make check                                     # size, determinism, seed check, C/ref parity if .ref exists
make clean
```

Override `EXSC`, `CC`, `FASMG`, `FASMG_INCLUDE` or `HOSPES` if the tools are
not in the default places. From the repository root, use `make -C screensavers`.

### Manual

### 1. C11 Backend (fast, recommended for live playback)

Compiles `.exsc` to C11 and links against `examples/somnium/hospes.c` from `ALH477/exsecutor` (buffers each frame into a single `write(2)`):

```sh
exsc aedifica --hospes x86_64-linux --emitte c src/corona.exsc -o build/corona.c
gcc -std=c11 -O2 -ffp-contract=off -fno-fast-math build/corona.c /path/to/exsecutor/examples/somnium/hospes.c -o build/corona

exsc aedifica --hospes x86_64-linux --emitte c src/imperium.exsc -o build/imperium.c
gcc -std=c11 -O2 -ffp-contract=off -fno-fast-math build/imperium.c /path/to/exsecutor/examples/somnium/hospes.c -o build/imperium
```

### 2. Freestanding Reference Backend (`fasmg`, zero libc)

Compiles straight to a freestanding `x86_64` Linux ELF whose only syscalls are `read`, `write`, and `exit_group`, producing byte-identical frames to the C11 build:

```sh
exsc aedifica --hospes x86_64-linux src/corona.exsc -o build/corona.asm
INCLUDE=/path/to/fasmg-x86 fasmg build/corona.asm build/corona.ref
chmod +x build/corona.ref

exsc aedifica --hospes x86_64-linux src/imperium.exsc -o build/imperium.asm
INCLUDE=/path/to/fasmg-x86 fasmg build/imperium.asm build/imperium.ref
chmod +x build/imperium.ref
```

## Running & Rendering

Use the included Slackware-native Bash launcher (`bin/monarchy-screensaver`):

```sh
# List available effects
./bin/monarchy-screensaver --list

# Fullscreen live playback via mpv (nearest-neighbor pixel-art scaling)
./bin/monarchy-screensaver --effect corona
./bin/monarchy-screensaver --effect imperium --seed 0x1337C0DE

# Render a crisp 640x400 PNG frame or MP4 video via ffmpeg
./bin/monarchy-screensaver --effect corona --render previews/corona.png
./bin/monarchy-screensaver --effect imperium --frames 120 --render /tmp/imperium.mp4
```

## Slackware X11 Idle Integration

Wire `monarchy-screensaver` into your `~/.xinitrc` using classic UNIX/Slackware X11 idle tools:

### Option A: `xautolock` (simplest, zero daemon bloat)

```sh
# Launch Corona after 5 minutes of X11 inactivity
xautolock -time 5 -locker "/usr/bin/monarchy-screensaver --effect corona" &
```

### Option B: `xss-lock` (respects X11 DPMS / `xset s`)

```sh
xset s 300 300
xss-lock -- /usr/bin/monarchy-screensaver --effect imperium &
```

### Option C: `xscreensaver`

Add a custom entry to `~/.xscreensaver` under `programs:`:

```text
  "Monarchy Corona"    monarchy-screensaver --effect corona   \n\
  "Monarchy Imperium"  monarchy-screensaver --effect imperium \n\
```

## Slackware Packaging

Build a native Slackware `.txz` package with the included SlackBuild:

```sh
EXSC=/path/to/exsc \
HOSPES=/path/to/exsecutor/examples/somnium/hospes.c \
  ./slackbuild/monarchy-screensavers.SlackBuild
```
