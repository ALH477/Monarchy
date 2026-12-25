# Nix-to-Slackware `.txz` Converter (`docs/NIX2TXZ.md`)

`scripts/monarchy-nix2txz.sh` converts a Nix store closure (exported from a NixOS machine) into a self-contained, `/nix/store`-free Slackware `.txz` package for MonarchyOS — including **`riscv64`** packages for the Framework Laptop 13 RISC-V (DeepComputing FML13V01 / StarFive JH7110).

It requires **no Nix installation on Monarchy/Slackware**, runs on an `x86_64` host to package `riscv64` binaries without executing target code, and enforces a hard `/nix/store` leak gate before writing any `.txz`.

## 1. Export closures on your NixOS laptop

Use a plain `tar` archive of the runtime closure (`nix-store -qR`). This avoids NAR tooling on Slackware and preserves permissions and symlinks cleanly.

### Exporting a single `riscv64` DeMoD component

```sh
# Replace <attr> with your flake output (e.g. demod-rt, demod-ui, demod-mixer,
# demod-orchestrator, dsp-ctl) built for riscv64-linux or via pkgsCross.riscv64:
OUT=$(nix build --no-link --print-out-paths .#packages.riscv64-linux.demod-rt)
tar -cf demod-rt-riscv64-closure.tar -C / $(nix-store -qR "$OUT" | sed 's|^/||')
```

If the package is already in `/nix/store` on your laptop (no rebuild needed):

```sh
OUT=/nix/store/<hash>-demod-rt-0.1.0
tar -cf demod-rt-riscv64-closure.tar -C / $(nix-store -qR "$OUT" | sed 's|^/||')
```

### Exporting the whole DeMoD suite in a loop

```sh
mkdir -p ~/demod-closures
for comp in demod-rt demod-ui demod-mixer demod-orchestrator dsp-ctl; do
  OUT=$(nix build --no-link --print-out-paths ".#packages.riscv64-linux.${comp}")
  tar -cf ~/demod-closures/"${comp}"-riscv64-closure.tar -C / \
    $(nix-store -qR "$OUT" | sed 's|^/||')
done
```

You can compress the closure tarball with `.tar.gz`, `.tar.xz`, or `.tar.zst` if you are copying it over a slow link (`tar -czf ...`); `monarchy-nix2txz.sh` auto-detects compression.

## 2. Convert closures into Slackware `.txz` packages

Copy the closure tarball(s) to your build host (or run directly on the laptop — `monarchy-nix2txz.sh` only needs `bash`, `tar`, `xz`, `readelf`, `file`, `patchelf`, and `perl` or `python3`):

```sh
mkdir -p ./txz-riscv64

scripts/monarchy-nix2txz.sh \
  --input demod-rt-riscv64-closure.tar \
  --name demod-rt \
  --version 0.1.0 \
  --arch riscv64 \
  --prefix /opt/demod/demod-rt \
  --summary "DeMoD real-time audio engine (local core-pinned)" \
  --output-dir ./txz-riscv64
```

Output filename follows Slackware convention: `<name>-<version>-<arch>-<build><tag>.txz`, e.g.:

```text
./txz-riscv64/demod-rt-0.1.0-riscv64-1_monarchy.txz
```

### Optional: deduplicating shared libraries across DeMoD components

By default each `.txz` is self-contained under its `--prefix` (e.g. `/opt/demod/demod-rt`). If you want to avoid shipping duplicate copies of `glibc` and `PipeWire` across `demod-rt`, `demod-ui`, and `demod-orchestrator`:

1. Package the heaviest closure (`demod-rt`) first as your shared runtime prefix (`--prefix /opt/demod/runtime`), or extract its `opt/demod/runtime/lib` directory to a staging dir.
2. Pass `--shared-runtime /opt/demod/runtime --exclude-libs-from /path/to/runtime/lib` when converting `demod-ui` and `demod-orchestrator`.
   Their binaries will set `PT_INTERP` to `/opt/demod/runtime/lib/ld-linux-riscv64-lp64d.so.1` and `DT_RUNPATH` to `$ORIGIN/../lib:/opt/demod/runtime/lib`, omitting duplicate libraries.

### Optional: signing the resulting package

Pass `--sign` to write a Slackware-style detached signature `<package>.txz.asc`
next to the `.txz`. It calls `scripts/monarchy-sign.sh package`, which signs
only with the pinned MonarchyOS release key and verifies the signature right
after creating it:

```sh
export GNUPGHOME=/home/box/.monarchy-gnupg     # the release signing key home
# MONARCHY_GPG_PASSPHRASE must be set in the environment (never on the command line)
scripts/monarchy-nix2txz.sh --input demod-rt-riscv64-closure.tar \
  --name demod-rt --version 0.1.0 --arch riscv64 --output-dir ./txz-riscv64 --sign
```

`--sign` fails before converting anything if `MONARCHY_GPG_PASSPHRASE` or
`GNUPGHOME` is missing. Verify a signed package with:

```sh
scripts/monarchy-sign.sh verify ./txz-riscv64/demod-rt-0.1.0-riscv64-1_monarchy.txz
```

See [RELEASING.md](RELEASING.md) for the full release procedure.

## 3. Install into a MonarchyOS RISC-V SD image

Feed the `.txz` directory directly into the rootless SD-card image builder:

```sh
image/monarchy-sd-image.sh \
  --minimal-rootfs \
  --packages ./txz-riscv64 \
  --kernel /path/to/riscv64/Image \
  --dtb /path/to/jh7110-deepcomputing-fml13v01.dtb \
  --boot-mb 64 \
  --root-mb 512 \
  --output monarchy-fml13v01-demod.img
```

`--packages <dir>` (repeatable) extracts each `.txz` rootlessly into the rootfs, records Slackware `/var/lib/pkgtools/packages/<pkg>` metadata, saves `install/doinst.sh` to `/var/lib/pkgtools/scripts/<pkg>`, and safely applies standard relative symlink stanzas `( cd ... ; rm -rf ... ; ln -sf ... )` without executing target binaries on the build host.

On a running Slackware/Monarchy system, the same `.txz` installs directly with stock `installpkg`:

```sh
installpkg demod-rt-0.1.0-riscv64-1_monarchy.txz
```

## 4. Relocation design

1. **Architecture detection & guard:** Reads ELF `e_machine` (`readelf -h`) across every staged ELF. Automatically selects `riscv64`, `x86_64`, `aarch64`, `i586`, or `noarch`. Refuses mixed-architecture closures (catching leaked build-host tools) and refuses mismatches against `--arch`.
2. **Self-contained prefix (`/opt/monarchy/<name>` or `/opt/demod/<name>`):** Copies the primary store path (`bin/`, `libexec/`, `share/`, `etc/`) and all runtime shared libraries (`*.so*`) from the closure into `<prefix>/lib/`. Prunes `share/doc`, `share/man`, `share/info`, `share/gtk-doc`, `include/`, `*.a`, `*.la`, `*.o`, and `*.pc` unless `--no-prune` is passed.
3. **Bundled `ld-linux` by default:** Points `PT_INTERP` (`patchelf --set-interpreter`) at `<prefix>/lib/ld-linux-riscv64-lp64d.so.1` (bundled from the closure) and `DT_RUNPATH` (`patchelf --set-rpath`) at `$ORIGIN/../lib` (executables) and `$ORIGIN` (libraries).
   - *Why bundle `ld-linux` + `libc.so.6`?* Monarchy's minimal `riscv64` rootfs does not guarantee a matching glibc version (NixOS closures frequently link glibc 2.40–2.44). Bundling the closure's own loader and libc guarantees ABI compatibility without touching `/lib`.
   - Pass `--system-interp` if your target rootfs already has a matching `/lib/ld-linux-riscv64-lp64d.so.1` (or `/lib64/ld-linux-x86-64.so.2`) and you want smaller packages without bundled glibc.
4. **Debug strip & exact-length `.rodata` scrubbing:** Strips debug info (`riscv64-linux-gnu-strip --strip-debug` when present), rewrites script `#!` shebangs (`/nix/store/.../bin/bash` -> `#!/usr/bin/env bash`, `sh` -> `#!/bin/sh`), rewrites `/nix/store/<hash>-<name>` in text files to `<prefix>`, and scrubs remaining compiled-in `/nix/store/<hash>-<name>` strings inside ELF `.rodata` in-place with `<prefix>` padded with `/` to the exact original byte length. Keeping exact byte length preserves C NUL strings, glibc `ld.so` compile-time `system_dirs_len`, and Rust/Go/GHC length-prefixed slices.
5. **Hard `/nix/store` gate:** Before packing, every file and symlink in the staged root is scanned (`readelf -l`, `readelf -d`, `#!` shebangs, symlink targets, and `grep -aq /nix/store`). Any leak aborts the build unless explicitly allow-listed with `--allow-store-string <relpath>`.
6. **Slackware packaging:** Generates a compliant `install/slack-desc` (handy-ruler + 11 `<name>:` lines <= 70 chars) and `install/doinst.sh` (relative symlinks in `/usr/bin`), and packs with root ownership (`--owner=0 --group=0 --numeric-owner --sort=name`, `tar` + `xz`, or `/sbin/makepkg` with `--makepkg`).

## 5. Limits & runtime notes

- **`dlopen`'d plugin directories (PipeWire / SPA / JACK / Lua):** `DT_RUNPATH` resolves `DT_NEEDED` libraries, but plugins loaded dynamically via `dlopen` look up their directories via compiled-in paths or environment variables. When `monarchy-nix2txz.sh` detects `lib/spa-0.2`, `lib/pipewire-0.3`, `lib/jack`, or `lib/gconv` in the closure, it preserves those directories and generates POSIX `/bin/sh` wrappers in `/usr/bin/<exe>` that export `SPA_PLUGIN_DIR`, `PIPEWIRE_MODULE_DIR`, `JACK_DRIVER_DIR`, and/or `GCONV_PATH` (respecting any override already set in the environment).
- **Prefix length vs store path length:** Exact-length `.rodata` scrubbing requires `--prefix` to be shorter than the `/nix/store/<32-char-hash>-<name>` path (at least 44 bytes). Keep `--prefix` concise (e.g. `/opt/demod/<name>`).
- **glibc / kernel ABI:** Bundled glibc binaries still require a kernel >= the minimum version compiled into glibc (for `riscv64` glibc 2.44, Linux >= 4.15; Monarchy targets mainline Linux >= 6.13 PREEMPT_RT).
- **System config & sockets:** DeMoD's local core-pinned configuration still lives in `/etc/monarchy/demod.conf` and `/etc/rc.d/rc.demod` (see `docs/DEMOD.md`), independent of how the binaries were packaged.

## 6. Verified `riscv64` DeMoD conversions

Tested end-to-end with Nix `pkgsCross.riscv64` closures converted on `x86_64` via `monarchy-nix2txz.sh`:

| Component | Version | Closure tar | `.txz` size | ELFs / Leaks | Verification |
|---|---:|---:|---:|---:|---|
| `demod-rt` | 0.1.0 | 74 MiB | 7.4 MiB | 78 / 0 | Loaded `libjack` + `libstdc++` under `qemu-riscv64` and booted QEMU RT VM (`taskset -c 2-3 chrt -f 80`); initialized up to IPC shm open |
| `dsp-ctl` | 1.0.0 | 44 MiB | 1.8 MiB | 22 / 0 | `dsp-ctl --help` passed under `qemu-riscv64` and booted QEMU RT VM |
| `demod-quanta` | 0.3.1 | 35 MiB | 1.4 MiB | 35 / 0 | `quanta-analyzer` / `quanta-render` passed under `qemu-riscv64` and booted QEMU RT VM |
| `demod-ui` | 0.1.0 | 57 MiB | 2.8 MiB | 31 / 0 | `SDL_VIDEODRIVER=dummy` + Lua 5.4 smoke script passed under `qemu-riscv64` |
| `demod-mixer` | 0.1.0 | 57 MiB | 2.9 MiB | 31 / 0 | Auto-staged internal `demod-ui` without `/usr/bin` collision; Lua smoke passed under `qemu-riscv64` |
| `demod-orchestrator` | — | — | skipped | — | Requires building uncached `riscv64-unknown-linux-gnu-ghc-9.10.3` (+58 drvs); convert from a prebuilt closure on a machine that already has it |

Converter features exercised by these closures:
- Scans cross-compiler triple library directories (`<store>/*-linux-*/lib`, e.g. `riscv64-unknown-linux-gnu/lib/libstdc++.so.6`).
- Auto-stages secondary-store binaries referenced by primary wrapper scripts (e.g. `demod-mixer` -> `demod-ui`) into `<prefix>/bin/` without exposing them in `/usr/bin`.
- Emits `LUA_PATH` and `LUA_CPATH` in `/usr/bin` wrappers when `share/lua/<ver>` or `lib/lua/<ver>` is present.
