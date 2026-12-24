# slackbuilds/exsecutor

SlackBuild for [ALH477/exsecutor](https://github.com/ALH477/exsecutor) — the
Exsecutor systems language and its freestanding x86-64 assembly compiler
(`exsc`).

## Build closure

Exsecutor's build closure is a single tool: `fasmg`, plus the repository's own
vendored `vendor/fasmg-x86` x86-64/ELF64 macro includes.

## Building on Slackware

```sh
git clone https://github.com/ALH477/exsecutor.git /usr/local/src/exsecutor
cd slackbuilds/exsecutor
SRCDIR=/usr/local/src/exsecutor FASMG=/usr/bin/fasmg ./exsecutor.SlackBuild
installpkg /tmp/exsecutor-*-x86_64-1_monarchy.txz
```

When `objdump` is present and `AUDIT=1` (default), the SlackBuild runs
`tools/syscall-audit.sh` on the freshly assembled `exsc` binary to verify its
closed syscall allowlist before packaging.

## Installed files

- `/usr/bin/exsc` — freestanding static x86-64 compiler binary
- `/usr/share/exsecutor/fasmg-x86/` — vendored fasmg x86-64/ELF64 includes
- `/usr/share/exsecutor/somnium/{hospes.c,somnium.exsc}` — shared SOM1 host/engine
- `/usr/share/exsecutor/tools/syscall-audit.sh` — ELF syscall allowlist auditor
