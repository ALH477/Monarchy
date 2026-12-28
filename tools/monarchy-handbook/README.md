# monarchy-handbook

An Exsecutor-based terminal handbook reader for MonarchyOS, styled in the
Christendom heraldic palette (Sable `#121110`/`#181614`, Or `#C6A14A`/`#DEC073`,
Gules `#8E2424`, Argent `#EFE9DC`/`#9B9283`, Azure `#3B6291`/`#2C4A70`) with
manuscript double-hairline borders, an illuminated `✠ MONARCHY · HANDBOOK` title
bar, a Table of Contents sidebar, and rubricated section initials.

## Architecture

Exsecutor's freestanding prelude enforces a closed syscall set (`read`, `write`,
`exit_group` under `ambitus`, without `ioctl`), so raw terminal mode
(`TCGETS`/`TCSETS`) and window-size queries (`TIOCGWINSZ`) cannot live inside
the freestanding core. Instead, `monarchy-handbook` keeps the entire reader
engine in pure Exsecutor and pairs it with a tiny POSIX C11 host:

- **`src/monarchy-handbook.exsc`** — 100% of the Markdown parser (headings,
  paragraphs, bullet/numbered lists, fenced code blocks, inline code, bold,
  emphasis, links shown as text, blockquotes, pipe tables), TOC extractor,
  UTF-8-aware word-wrapping layout engine, case-insensitive search, navigation
  state machine, and 24-bit ANSI / plain-text / TOC renderers. Derives only
  `ambitus` (`Lector`/`Scriptor`) from `Christus`.
- **`src/hospes_handbook.c`** — portable POSIX C11 host (zero external
  libraries) that parses CLI flags, loads the Markdown file, manages `termios`
  raw mode + alternate screen + `SIGWINCH` + guaranteed terminal restoration on
  exit/signals/abort, and translates terminal escape sequences into 5-byte
  events over the `MHBR` framing protocol.

## Portability (x86-64, RISC-V, etc.)

The C backend output is portable; `exsc` runs on x86-64 hosts (`exsc` itself is
written in x86-64 `fasmg` assembly, and `exsc --emitte c` emits portable C11).

To cross-build for another architecture such as `riscv64`:

```sh
# 1. On an x86-64 host with exsc:
make emit-c EXSC=/path/to/exsc

# 2. Compile the emitted C11 translation unit + POSIX host for the target:
make build-from-c CC=riscv64-linux-gnu-gcc
```

The SlackBuild also supports `PREEMITTED_C=/path/to/monarchy-handbook.gen.c` to
package on non-x86-64 targets without running `exsc`.

## Usage & Flags

```sh
monarchy-handbook [OPTIONS] [FILE]
```

When `FILE` is omitted, searches `/usr/share/monarchy/docs/HANDBOOK.md`,
`./docs/HANDBOOK.md`, and `../../docs/HANDBOOK.md`.

- `--plain` — emit formatted plain text (auto-selected when stdout is not a TTY)
- `--toc` — emit the Table of Contents with line numbers and exit
- `--render` — emit one 24-bit ANSI full-screen frame and exit
- `--no-toc` — start with the TOC sidebar closed
- `--cols N`, `--rows N` — override terminal dimensions (`40..240` x `12..100`)
- `--raw-protocol` — speak the `MHBR` binary protocol directly on stdin/stdout
  (for byte-identical C11 vs freestanding `fasmg` parity tests)
- `-v, --version`, `-h, --help`

## Keybindings

| Key | Action |
| --- | --- |
| `j` / `k` / `Down` / `Up` | Scroll one line (or move TOC selection when TOC focused) |
| `Space` / `PgDn` / `PgUp` / `b` | Scroll one page down / up |
| `g` / `Home` / `G` / `End` | Jump to top / bottom |
| `Tab` | Focus / unfocus TOC sidebar (opens TOC if closed) |
| `t` | Show / hide TOC sidebar |
| `Enter` | Jump to selected TOC heading (or submit search / close help) |
| `/` | Search text (case-insensitive; highlights matches in Gules) |
| `n` / `N` | Next / previous search match (or next / previous section if no search) |
| `]` / `[` | Always jump to next / previous section |
| `Esc` | Clear search / close help / return focus to body |
| `?` | Toggle keybindings help overlay |
| `q` / `Ctrl-C` | Quit and restore terminal |

## Building & Testing

```sh
make EXSECUTOR_DIR=/path/to/exsecutor all ref check
```

## Syscall Surface

- **Freestanding `fasmg` core (`build/monarchy-handbook.ref`)**: statically
  linked, zero libc, verified by `exsecutor/tools/syscall-audit.sh` to issue
  **only** `read` (0), `write` (1), and `exit_group` (231).
- **Hosted C11 binary (`build/monarchy-handbook`)**: adds only standard POSIX
  file read (`openat`/`read`/`close`), terminal control (`ioctl` for
  `TCGETS`/`TCSETS`/`TIOCGWINSZ`), `select` (30 ms escape-sequence timeout),
  and `rt_sigaction` (guaranteed terminal restoration on signals).
