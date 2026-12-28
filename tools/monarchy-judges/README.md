# monarchy-judges

Small, single-purpose pure-Exsecutor (`ALH477/exsecutor`) semantic judges for
every security-relevant configuration file MonarchyOS ships.

## Design choice: separate binaries vs one multi-mode binary

Each config family gets its own dedicated judge binary rather than one
multi-mode `--kind` binary:

1. **Zero `argv` attack surface:** Exsecutor's freestanding runtime
   (`Christus -> ambitus`) exposes only `stdin` and `stdout`. Separate
   binaries require no flag parsing and make **only three syscalls**
   (`read`, `write`, `exit_group`) in their freestanding `fasmg` builds.
2. **Auditability:** each judge is a small, self-contained `.exsc` file with
   a closed allowlist and zero mode-dispatch logic.
3. **Consistency:** matches the existing `monarchy-confcheck` and
   `monarchy-fwcheck` tools.

## Judges in this directory

| Binary | Config family |
|---|---|
| `monarchy-sshdcheck` | `/etc/ssh/sshd_config.d/99-monarchy.conf` (keys-only) |
| `monarchy-sshd-firstboot-check` | `/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf` |
| `monarchy-sysctlcheck` | `/etc/sysctl.d/99-monarchy-security.conf` |
| `monarchy-doascheck` | `/etc/doas.conf` |
| `monarchy-cmdlinecheck` | `boards/framework13-riscv/extlinux.conf` |
| `monarchy-demodcheck` | `/etc/monarchy/demod.conf` |
| `monarchy-rtaudiocheck` | `/etc/monarchy/rtaudio.conf` |
| `monarchy-limitscheck` | `/etc/security/limits.d/99-monarchy-audio.conf` |
| `monarchy-boardcheck` | `/etc/monarchy/board.conf` |

Together with `tools/monarchy-confcheck` (`monarchy.conf`) and
`tools/monarchy-fwcheck` (`firewall.conf`), all 11 security-relevant config
families are covered.

## Building

```sh
# Portable C11 build from committed gen/*.gen.c (no exsc needed):
make build-from-c

# Cross-compile static riscv64 binaries:
make riscv64

# Re-emit gen/*.gen.c from src/*.exsc and verify parity with freestanding fasmg:
EXSECUTOR_DIR=/path/to/exsecutor EXSC=/path/to/exsc FASMG=/path/to/fasmg make emit-c ref syscall-audit
```
