# slackbuilds/exsecutor-for-linux

SlackBuild for
[ALH477/exsecutor-for-linux](https://github.com/ALH477/exsecutor-for-linux) —
out-of-tree Linux kernel module prep (`exsecutor_enforce.ko`, GPL-2.0-only)
for Exsecutor enforcement.

## Status

Upstream is currently at **Phase K2/K3 prep**: `src/mod.c` links the
Exsecutor-emitted `src/custos.c` unit (compiled under `-mcmodel=kernel
-mno-sse -mgeneral-regs-only`) without calling into it yet, because the
returning-trap ABI needed for an LSM (`bprm_check_security`) is still in
progress upstream.

## Building on Slackware

```sh
git clone https://github.com/ALH477/exsecutor-for-linux.git /usr/local/src/exsecutor-for-linux
cd slackbuilds/exsecutor-for-linux
SRCDIR=/usr/local/src/exsecutor-for-linux ./exsecutor-for-linux.SlackBuild
installpkg /tmp/exsecutor-for-linux-*-x86_64-1_monarchy.txz
```

To also run upstream's Kbuild-shape gate (verifies byte-for-byte `custos.c`
parity against `exsc`, `< 4 KB` stack frames, and exact `{exsrt_abortus}`
import surface) before building:

```sh
SHAPE_CHECK=1 EXSECUTOR_DIR=/usr/local/src/exsecutor \
  SRCDIR=/usr/local/src/exsecutor-for-linux ./exsecutor-for-linux.SlackBuild
```
