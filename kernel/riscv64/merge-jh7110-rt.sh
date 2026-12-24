#!/usr/bin/env bash
# kernel/riscv64/merge-jh7110-rt.sh -- merge the JH7110 + PREEMPT_RT fragment
# onto mainline Linux defconfig and audit every symbol after olddefconfig.
#
# Pinned baseline: mainline Linux 6.18.71 LTS (compatible with >= 6.13).
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
FRAGMENT="${SCRIPT_DIR}/jh7110-rt.config"
AUDIT="${SCRIPT_DIR}/rt-audit.sh"
HARDENING="${REPO_ROOT}/kernel/monarchy-hardening.config"
PERIPHERALS="${SCRIPT_DIR}/fml13v01-peripherals.config"
DISPLAY_FRAG="${SCRIPT_DIR}/fml13v01-display-6.18.config"
DISPLAY_PATCH_DIR="${SCRIPT_DIR}/patches/display"

KERNEL_SRC=""
OUT_DIR=""
CROSS_COMPILE="${CROSS_COMPILE:-riscv64-linux-gnu-}"
WITH_HARDENING="no"
WITH_PERIPHERALS="no"
WITH_DISPLAY="no"

usage() {
  cat <<'EOF'
Usage: kernel/riscv64/merge-jh7110-rt.sh --kernel-src <dir> [options]

Options:
  --kernel-src <dir>     Path to mainline Linux source tree (pinned: 6.18.71 LTS; >= 6.13)
  --out <dir>            Out-of-tree build directory (O=<dir>; default: in-tree)
  --cross <prefix>       CROSS_COMPILE prefix (default: riscv64-linux-gnu-)
  --with-hardening       Also merge kernel/monarchy-hardening.config
  --with-peripherals     Also merge kernel/riscv64/fml13v01-peripherals.config
  --with-display         Apply kernel/riscv64/patches/display/series and merge FML13V01 DC8200/HDMI config
  -h, --help             Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --kernel-src)     KERNEL_SRC="${2:?--kernel-src requires a path}"; shift 2 ;;
    --out)            OUT_DIR="${2:?--out requires a path}"; shift 2 ;;
    --cross)          CROSS_COMPILE="${2:?--cross requires a prefix}"; shift 2 ;;
    --with-hardening)   WITH_HARDENING="yes"; shift ;;
    --with-peripherals) WITH_PERIPHERALS="yes"; shift ;;
    --with-display)     WITH_DISPLAY="yes"; shift ;;
    -h|--help)        usage; exit 0 ;;
    *)                echo "merge-jh7110-rt.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$KERNEL_SRC" ] || [ ! -f "$KERNEL_SRC/Makefile" ]; then
  echo "merge-jh7110-rt.sh: --kernel-src must point to a Linux source tree" >&2
  exit 1
fi

if [ ! -x "$KERNEL_SRC/scripts/kconfig/merge_config.sh" ]; then
  echo "merge-jh7110-rt.sh: missing $KERNEL_SRC/scripts/kconfig/merge_config.sh" >&2
  exit 1
fi

MAKE_ARGS=(ARCH=riscv "CROSS_COMPILE=${CROSS_COMPILE}")
CFG_DIR="$KERNEL_SRC"
if [ -n "$OUT_DIR" ]; then
  mkdir -p "$OUT_DIR"
  MAKE_ARGS+=("O=${OUT_DIR}")
  CFG_DIR="$OUT_DIR"
fi

if [ "$WITH_DISPLAY" = "yes" ] && [ -f "${DISPLAY_PATCH_DIR}/series" ]; then
  if [ ! -f "$KERNEL_SRC/drivers/gpu/drm/verisilicon/vs_drv.c" ]; then
    echo "==> Applying FML13V01 display patch series (${DISPLAY_PATCH_DIR}/series)..."
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      case "$p" in \#*) continue ;; esac
      patch -d "$KERNEL_SRC" -p1 < "${DISPLAY_PATCH_DIR}/$p"
    done < "${DISPLAY_PATCH_DIR}/series"
  else
    echo "==> FML13V01 display patches already present in $KERNEL_SRC"
  fi
fi

echo "==> Generating base riscv defconfig..."
make -C "$KERNEL_SRC" "${MAKE_ARGS[@]}" defconfig >/dev/null

FRAGMENTS=("$FRAGMENT")
if [ "$WITH_PERIPHERALS" = "yes" ]; then
  FRAGMENTS+=("$PERIPHERALS")
fi
if [ "$WITH_DISPLAY" = "yes" ]; then
  FRAGMENTS+=("$DISPLAY_FRAG")
fi
if [ "$WITH_HARDENING" = "yes" ]; then
  FRAGMENTS+=("$HARDENING")
fi

echo "==> Merging fragments: ${FRAGMENTS[*]}"
if [ -n "$OUT_DIR" ]; then
  (cd "$KERNEL_SRC" && ARCH=riscv CROSS_COMPILE="$CROSS_COMPILE" \
    ./scripts/kconfig/merge_config.sh -m -O "$OUT_DIR" "$OUT_DIR/.config" "${FRAGMENTS[@]}")
else
  (cd "$KERNEL_SRC" && ARCH=riscv CROSS_COMPILE="$CROSS_COMPILE" \
    ./scripts/kconfig/merge_config.sh -m "$CFG_DIR/.config" "${FRAGMENTS[@]}")
fi

echo "==> Running olddefconfig..."
make -C "$KERNEL_SRC" "${MAKE_ARGS[@]}" olddefconfig >/dev/null

CFG="${CFG_DIR}/.config"
echo "==> Auditing all JH7110 PREEMPT_RT symbols in ${CFG}:"
bash "$AUDIT" --config "$CFG" --fragment "$FRAGMENT"
if [ "$WITH_PERIPHERALS" = "yes" ]; then
  echo "==> Auditing FML13V01 peripheral symbols in ${CFG}:"
  bash "$AUDIT" --config "$CFG" --fragment "$PERIPHERALS"
fi
if [ "$WITH_DISPLAY" = "yes" ]; then
  echo "==> Auditing FML13V01 display symbols in ${CFG}:"
  bash "$AUDIT" --config "$CFG" --fragment "$DISPLAY_FRAG"
fi

echo "==> Config verified: ${CFG}"
