# slackbuilds/exsecutor-arca

SlackBuild for `exsecutor-arca`, built from `examples/arca/` in
[ALH477/exsecutor](https://github.com/ALH477/exsecutor).

## What it does

`arca.exsc` is a pure Exsecutor tar-header judge (zero capabilities, zero I/O,
zero heap allocation) that decides whether a tar stream is safe for root to
extract with GNU `tar`. It admits only canonical regular files and
directories produced by deterministic GNU tar archives (`--owner=0 --group=0
--numeric-owner`) and refuses symlinks, hardlinks, device nodes, FIFOs,
path-traversal names, and non-zero bytes trailing the end-of-archive blocks.

## Usage

```sh
# Audit an archive before extracting as root (exit 0 = ADMIT, 1 = REFUSE)
exsecutor-arca < backup.tar && tar --no-same-owner --no-same-permissions -xf backup.tar
```

## Building on Slackware

```sh
cd slackbuilds/exsecutor-arca
SRCDIR=/usr/local/src/exsecutor ./exsecutor-arca.SlackBuild
installpkg /tmp/exsecutor-arca-*-x86_64-1_monarchy.txz
```
