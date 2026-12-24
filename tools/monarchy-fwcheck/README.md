# monarchy-fwcheck

Pure-Exsecutor semantic judge for `/etc/monarchy/firewall.conf`.

Reads a firewall config from stdin (never executes it) and enforces:

1. **Strict `KEY="value"` syntax:** double-quoted printable ASCII values, no shell metacharacters, no duplicate keys, no CR/NUL/control/non-ASCII bytes.
2. **Closed 7-key allowlist:** `ALLOW_TCP_PORTS`, `ALLOW_UDP_PORTS`, `ALLOW_ICMP`, `LOG_DROPPED`, `STRICT_OUTBOUND`, `ALLOW_OUT_TCP_PORTS`, `ALLOW_OUT_UDP_PORTS`. Any other key fails loudly with line and column.
3. **Strict booleans:** `ALLOW_ICMP`, `LOG_DROPPED`, and `STRICT_OUTBOUND` must be exact `"yes"` or `"no"`.
4. **Strict port lists:** space-separated single ports (`1..65535`, no leading zeros) or ranges `START-END` (`1 <= START <= END <= 65535`).

Exit codes: `0` valid (`OK`), `1` syntax or semantic error, `2` input larger than 64 KiB.

## Building and Testing

```sh
make EXSECUTOR_DIR=/usr/local/src/exsecutor all ref check
```

- `make all` builds `build/monarchy-fwcheck` via the C11 backend.
- `make ref` builds `build/monarchy-fwcheck.ref` via the freestanding zero-libc `fasmg` backend (`read`, `write`, `exit_group` only).
- `make check` runs the full test suite on both binaries (asserting byte-identical output and exit codes) and runs `syscall-audit.sh` on `.ref`.

## Pre-flight Gate in `/etc/rc.d/rc.firewall`

When `monarchy-fwcheck` is installed on `PATH`, `/etc/rc.d/rc.firewall` runs `monarchy-fwcheck < "$CONF"` before parsing or replacing live nftables rules, keeping its POSIX parser as defense-in-depth.
