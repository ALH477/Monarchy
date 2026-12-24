# Exsecutor on Monarchy Linux

[Exsecutor](https://github.com/ALH477/exsecutor) is the primary native
systems language of Monarchy (shared with Oligarchy). Locale and target are
explicit capabilities—never ambient state—and the compiler itself (`exsc`)
is written in freestanding x86-64 `fasmg` assembly with a closed syscall
allowlist (zero network syscalls, zero `execve`, zero libc).

That design aligns directly with Monarchy's philosophy: tiny build closure,
plain inspectable output, zero hidden daemons, and verifiable security.

## Two backends, byte-identical output

`exsc` compiles `.exsc` source to two targets that produce bit-exact
output (when C11 is built with `-ffp-contract=off -fno-fast-math`):

1. **C11 backend (`exsc aedifica --hospes x86_64-linux --emitte c`):**
   Emits a single C11 translation unit (plus optional `--emitte h` C header)
   that you compile with Slackware's `gcc`. Fast for daily use and easy to
   embed into C hosts or kernel units (Exception A allows relicensing
   emitted C as GPL-2.0-only for Linux kernel code).
2. **Freestanding reference backend (`fasmg`, zero libc):**
   Emits x86-64 assembly assembled by `fasmg` with
   `INCLUDE=/usr/share/exsecutor/fasmg-x86` into a static ELF64 binary
   whose syscall surface is tiny (e.g. `read`/`write`/`exit_group` for
   stdin/stdout filters). Ideal as a purity and determinism check against
   the C11 build.

## Integrated Exsecutor systems in Monarchy

### Toolchain
- **`slackbuilds/exsecutor/`** — Builds and installs `/usr/bin/exsc`,
  `/usr/share/exsecutor/fasmg-x86/`, `/usr/share/exsecutor/somnium/{hospes.c,somnium.exsc}`,
  and `/usr/share/exsecutor/tools/syscall-audit.sh`. Runs
  `syscall-audit.sh` at build time when `objdump` is present.

### Security & configuration utilities
- **`tools/monarchy-confcheck/`** — Pure-Exsecutor strict syntax validator
  for `/etc/monarchy/*.conf`. Rejects unquoted values, shell
  metacharacters, duplicate keys, and control/non-ASCII/CR/NUL bytes with
  exact line/column diagnostics. Verified on both C11 and freestanding
  `fasmg` builds.
- **`tools/monarchy-handbook/`** — Exsecutor-based terminal reader for
  `docs/HANDBOOK.md` in the Monarchy heraldic palette (24-bit ANSI
  manuscript borders, TOC sidebar, rubricated initials, search, `--plain`,
  `--toc`, `--render`). The freestanding `fasmg` core uses only `read`,
  `write`, and `exit_group`; the emitted C11 backend output is portable
  (`exsc` runs on x86-64 hosts) and pairs with a minimal POSIX C11 host.
- **`tools/monarchy-fwcheck/`** — Pure-Exsecutor semantic judge for
  `/etc/monarchy/firewall.conf` enforcing strict `KEY="value"` syntax, the
  closed 7-key allowlist, `yes`/`no` booleans, and `1..65535` port/range
  validation. Wired as an optional pre-flight gate into
  `/etc/rc.d/rc.firewall`. Verified on both C11 and freestanding `fasmg`
  builds (`read`, `write`, `exit_group` only).
- **`slackbuilds/exsecutor-arca/`** — Builds `examples/arca/` from
  `ALH477/exsecutor` into `/usr/bin/exsecutor-arca`. A pure, zero-capability
  tar-header judge that inspects every 512-byte header before root hands an
  archive to GNU `tar`, refusing device nodes, FIFOs, symlinks, hardlinks,
  path traversal, and non-zero trailing bytes. Wired into
  `scripts/monarchy-safe-extract.sh` and `scripts/monarchy-sb-verify.sh --require-arca`.
- **`slackbuilds/exsecutor-potestas/`** — Builds `examples/potestas/` from
  `ALH477/exsecutor` into `libexsecutor_potestas.a`,
  `/usr/include/exsecutor/potestas.h`, and `/usr/bin/exsecutor-potestas-check`.
  A pure capability/path-overlap/W^X policy judge (no `poscit`, no I/O, no allocation).
- **`slackbuilds/exsecutor-for-linux/`** — Builds
  [ALH477/exsecutor-for-linux](https://github.com/ALH477/exsecutor-for-linux)
  (`exsecutor_enforce.ko`, GPL-2.0-only), linking Exsecutor-emitted
  `src/custos.c` (the DCF datagram gate) under kernel compiler flags
  (`-mcmodel=kernel -mno-sse -mgeneral-regs-only`). Currently Phase K2/K3
  prep upstream (links `custos.o` without calling it until the
  returning-trap ABI lands). Supports `SHAPE_CHECK=1` to run
  `tests/kbuild-shape.sh` before Kbuild.

### X11 SOM1 screensavers
- **`screensavers/`** — Monarchy's own `corona` (id 1) and `imperium`
  (id 2) deterministic 160x100 `rgb24` effects, plus the
  unified 15-effect `monarchy-screensaver` launcher (2 Monarchy originals + 13 upstream `exsecutor-somnium` effects) for `mpv --scale=nearest` and `ffmpeg`.
- **`slackbuilds/exsecutor-somnium/`** — Builds all 13 upstream `somnium`
  effects (`plasma`, `ignis`, `vita`, `pluvia`, `stellae`,
  `cuniculus`, `abyssus`, `titulus`, `signum`, `fulmen`,
  `cruor`, `pyramis`, `edictum`) into
  `/usr/libexec/exsecutor-somnium/somnium`.

### Other upstream Exsecutor ecosystem repos
- **[ALH477/lictor](https://github.com/ALH477/lictor)** — Optional
  developer terminal agent for the Exsecutor compiler project (Python /
  Claude Agent SDK). Not part of Monarchy's base OS packages; install in a
  user virtualenv if you hack on `exsc` itself.

## Checking status on a Monarchy system

```sh
monarchy exsecutor status     # inspect installed toolchain, tools & kernel prep
monarchy exsecutor audit      # run syscall-audit.sh on exsc and check /etc/monarchy/*.conf
```
