#!/bin/sh
# gc-roots.sh -- recreate/verify the permanent Nix GC roots for MonarchyOS builds.
# Usage: docs/agents/gc-roots.sh [--check]
set -eu

ROOTS="${MONARCHY_GCROOTS:-$HOME/.local/share/monarchy-gcroots}"
ATTRS="riscv64-cc:legacyPackages.x86_64-linux.pkgsCross.riscv64.stdenv.cc
patchelf:patchelf
qemu:qemu
gnupg:gnupg
flex:flex
bison:bison
bc:bc
file:file
openssl-dev:openssl.dev
shellcheck:shellcheck"

mkdir -p "$ROOTS"

if [ "${1:-}" = "--check" ]; then
  rc=0
  for name in riscv64-cc patchelf qemu gnupg flex bison bc file openssl-dev shellcheck; do
    if [ -e "$ROOTS/$name" ]; then
      echo "OK $name -> $(readlink "$ROOTS/$name")"
    else
      echo "MISSING $name" >&2
      rc=1
    fi
  done
  exit "$rc"
fi

printf '%s\n' "$ATTRS" | while IFS=: read -r name attr; do
  [ -n "$name" ] || continue
  p="$(nix --extra-experimental-features 'nix-command flakes' build \
        --no-link --print-out-paths "nixpkgs#$attr" 2>/dev/null | tail -1)"
  if [ -d "$p" ]; then
    nix-store --add-root "$ROOTS/$name" -r "$p" >/dev/null
    echo "$name -> $p"
  else
    echo "$name FAILED" >&2
  fi
done
