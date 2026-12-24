#!/usr/bin/env bash
# scripts/monarchy-cross.sh -- explicit, transparent cross-compilation helper
# for MonarchyOS (default target: riscv64).
#
# No hidden downloads, no Nix crossSystem, no /nix/store paths baked into
# binaries. Prints shell exports or executes a command with the cross env set.
#
# Examples:
#   scripts/monarchy-cross.sh --check
#   eval "$(scripts/monarchy-cross.sh --arch riscv64 --sysroot /opt/sysroot-rv64)"
#   scripts/monarchy-cross.sh --arch riscv64 --exec make -j"$(nproc)"
set -euo pipefail

ARCH="riscv64"
LIBC="gnu"
SYSROOT=""
MODE="print"
EXEC_CMD=()

usage() {
  cat <<'EOF'
Usage: scripts/monarchy-cross.sh [options] [--exec <cmd> [args...]]

Options:
  --arch <arch>      Target architecture: riscv64 (default) or x86_64
  --libc <libc>      Target libc: gnu (default) or musl
  --sysroot <dir>    Optional target sysroot for headers, libs, and pkg-config
  --check            Verify the toolchain binaries exist and print versions
  --exec <cmd...>    Run <cmd> with the cross environment exported
  -h, --help         Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --arch)    ARCH="${2:?--arch requires a value}"; shift 2 ;;
    --libc)    LIBC="${2:?--libc requires a value}"; shift 2 ;;
    --sysroot) SYSROOT="${2:?--sysroot requires a path}"; shift 2 ;;
    --check)   MODE="check"; shift ;;
    --exec)    MODE="exec"; shift; EXEC_CMD=("$@"); break ;;
    -h|--help) usage; exit 0 ;;
    *)         echo "monarchy-cross.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "${ARCH}:${LIBC}" in
  riscv64:gnu)
    KERNEL_ARCH="riscv"
    TRIPLE="riscv64-linux-gnu"
    CARGO_TARGET="riscv64gc-unknown-linux-gnu"
    CARGO_LINKER_VAR="CARGO_TARGET_RISCV64GC_UNKNOWN_LINUX_GNU_LINKER"
    QEMU_BIN="qemu-riscv64"
    DEFAULT_SYSROOT="/usr/riscv64-linux-gnu"
    ;;
  riscv64:musl)
    KERNEL_ARCH="riscv"
    TRIPLE="riscv64-linux-musl"
    CARGO_TARGET="riscv64gc-unknown-linux-musl"
    CARGO_LINKER_VAR="CARGO_TARGET_RISCV64GC_UNKNOWN_LINUX_MUSL_LINKER"
    QEMU_BIN="qemu-riscv64"
    DEFAULT_SYSROOT=""
    ;;
  x86_64:gnu)
    KERNEL_ARCH="x86_64"
    TRIPLE="x86_64-linux-gnu"
    CARGO_TARGET="x86_64-unknown-linux-gnu"
    CARGO_LINKER_VAR="CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER"
    QEMU_BIN=""
    DEFAULT_SYSROOT=""
    ;;
  x86_64:musl)
    KERNEL_ARCH="x86_64"
    TRIPLE="x86_64-linux-musl"
    CARGO_TARGET="x86_64-unknown-linux-musl"
    CARGO_LINKER_VAR="CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER"
    QEMU_BIN=""
    DEFAULT_SYSROOT=""
    ;;
  *)
    echo "monarchy-cross.sh: unsupported arch/libc pair: ${ARCH}/${LIBC}" >&2
    exit 2
    ;;
esac

if [ -z "$SYSROOT" ] && [ -n "$DEFAULT_SYSROOT" ] && [ -d "$DEFAULT_SYSROOT" ]; then
  SYSROOT="$DEFAULT_SYSROOT"
fi

CROSS_PREFIX="${TRIPLE}-"
CC_BIN="${CROSS_PREFIX}gcc"
CXX_BIN="${CROSS_PREFIX}g++"
AR_BIN="${CROSS_PREFIX}ar"
LD_BIN="${CROSS_PREFIX}ld"
STRIP_BIN="${CROSS_PREFIX}strip"
OBJCOPY_BIN="${CROSS_PREFIX}objcopy"

if [ "$MODE" = "check" ]; then
  echo "Target:       ${ARCH} (${LIBC})"
  echo "Triple:       ${TRIPLE}"
  echo "Cargo target: ${CARGO_TARGET}"
  echo "Sysroot:      ${SYSROOT:-<none>}"
  missing=0
  for tool in "$CC_BIN" "$AR_BIN" "$LD_BIN" "$STRIP_BIN"; do
    if command -v "$tool" >/dev/null 2>&1; then
      printf "  [ok]   %-28s %s\n" "$tool" "$(command -v "$tool")"
    else
      printf "  [MISS] %-28s (not on PATH)\n" "$tool" >&2
      missing=$((missing + 1))
    fi
  done
  if [ -n "$QEMU_BIN" ]; then
    if command -v "$QEMU_BIN" >/dev/null 2>&1; then
      printf "  [ok]   %-28s %s\n" "$QEMU_BIN" "$(command -v "$QEMU_BIN")"
    else
      printf "  [info] %-28s (optional, for user-mode smoke tests)\n" "$QEMU_BIN"
    fi
  fi
  if [ "$missing" -ne 0 ]; then
    echo "monarchy-cross.sh: ${missing} required toolchain binary(ies) missing" >&2
    exit 1
  fi
  exit 0
fi

if ! command -v "$CC_BIN" >/dev/null 2>&1; then
  echo "monarchy-cross.sh: ${CC_BIN} not found on PATH" >&2
  exit 1
fi

PKG_LIBDIR=""
if [ -n "$SYSROOT" ]; then
  PKG_LIBDIR="${SYSROOT}/usr/lib/pkgconfig:${SYSROOT}/usr/lib/${TRIPLE}/pkgconfig:${SYSROOT}/usr/share/pkgconfig"
fi

if [ "$MODE" = "print" ]; then
  printf 'export ARCH=%q\n' "$KERNEL_ARCH"
  printf 'export MONARCHY_ARCH=%q\n' "$ARCH"
  printf 'export CROSS_COMPILE=%q\n' "$CROSS_PREFIX"
  printf 'export CC=%q\n' "$CC_BIN"
  printf 'export CXX=%q\n' "$CXX_BIN"
  printf 'export AR=%q\n' "$AR_BIN"
  printf 'export LD=%q\n' "$LD_BIN"
  printf 'export STRIP=%q\n' "$STRIP_BIN"
  printf 'export OBJCOPY=%q\n' "$OBJCOPY_BIN"
  printf 'export CARGO_BUILD_TARGET=%q\n' "$CARGO_TARGET"
  printf 'export %s=%q\n' "$CARGO_LINKER_VAR" "$CC_BIN"
  if [ -n "$SYSROOT" ]; then
    printf 'export MONARCHY_SYSROOT=%q\n' "$SYSROOT"
    printf 'export PKG_CONFIG_SYSROOT_DIR=%q\n' "$SYSROOT"
    printf 'export PKG_CONFIG_LIBDIR=%q\n' "$PKG_LIBDIR"
  fi
  exit 0
fi

if [ "${#EXEC_CMD[@]}" -eq 0 ]; then
  echo "monarchy-cross.sh: --exec requires a command" >&2
  exit 2
fi

export ARCH="$KERNEL_ARCH"
export MONARCHY_ARCH="$ARCH"
export CROSS_COMPILE="$CROSS_PREFIX"
export CC="$CC_BIN"
export CXX="$CXX_BIN"
export AR="$AR_BIN"
export LD="$LD_BIN"
export STRIP="$STRIP_BIN"
export OBJCOPY="$OBJCOPY_BIN"
export CARGO_BUILD_TARGET="$CARGO_TARGET"
export "${CARGO_LINKER_VAR}=${CC_BIN}"
if [ -n "$SYSROOT" ]; then
  export MONARCHY_SYSROOT="$SYSROOT"
  export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"
  export PKG_CONFIG_LIBDIR="$PKG_LIBDIR"
fi
exec "${EXEC_CMD[@]}"
