# monarchy-confcheck

A strict validator for Monarchy's plain-text `/etc/monarchy/*.conf` files,
written in pure Exsecutor (`ALH477/exsecutor`). It reads one config from
standard input and writes its report to standard output.

```sh
monarchy-confcheck < /etc/monarchy/firewall.conf
monarchy-confcheck < /etc/monarchy/monarchy.conf
```

Exit status:

| Code | Meaning |
|---:|---|
| 0 | valid |
| 1 | one or more errors, each with its line (and column) |
| 2 | input larger than 1 MiB; nothing was validated |

Example:

```
$ printf 'ALLOW_TCP_PORTS="22"\nALLOW_UDP_PORTS="$(id)"\n' | monarchy-confcheck
monarchy-confcheck: line 2, column 18: shell metacharacter in value ($ ` backslash ; | & < > ( ) { } ')
monarchy-confcheck: 1 error
$ echo $?
1
```

## Accepted syntax

One statement per line:

- blank lines;
- comments: optional blanks, then `#` to the end of the line;
- assignments: `KEY="value"`, with optional blanks around `=`, and an
  optional `#` comment after the closing quote.

Rules:

- `KEY` matches `[A-Za-z_][A-Za-z0-9_]*` and is at most 64 bytes.
- The value must be in double quotes.
- Values may contain printable ASCII (0x20-0x7E) except `"` and the shell
  metacharacters `$`, backtick, backslash, `;`, `|`, `&`, `<`, `>`, `(`, `)`, `{`, `}` and `'`.
- A key may be set only once.
- CR (CRLF line endings) and NUL bytes are rejected.
- A last line without a trailing newline is accepted.

The checker only reads its input; it never executes it. It does not know
which keys a particular file allows: `rc.firewall` still rejects unknown
keys and invalid port lists itself.

## Why Exsecutor

The program derives only the standard streams (`ambitus`) from `Christus`.
The freestanding fasmg build is a static ELF with no libc and no dynamic
loader, and its only syscalls are `read`, `write` and `exit_group`
(checked with exsecutor's `tools/syscall-audit.sh --potestates
Christus,ambitus`). The same source builds with the C11 backend.

## Build

```sh
make EXSECUTOR_DIR=/path/to/exsecutor          # build/monarchy-confcheck (C11)
make ref EXSECUTOR_DIR=/path/to/exsecutor      # build/monarchy-confcheck.ref (fasmg)
make check                                     # tests; includes C/ref parity if .ref exists
make clean
```

Override `EXSC`, `CC`, `FASMG`, `FASMG_INCLUDE` or `HOSPES` if needed.

## Slackware package

`slackbuild/` contains `monarchy-confcheck.SlackBuild`, its `.info` and
`slack-desc`. It builds the C11 version and installs
`/usr/bin/monarchy-confcheck`.

## Limits

- Input is held in a fixed 1 MiB buffer.
- At most 1024 distinct keys.
- Only syntax is checked, not the meaning of values.
