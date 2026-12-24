#!/usr/bin/env bash
# kernel/riscv64/build-fml13v01-display.sh -- Build the official-display Linux 6.6.20
# kernel variant for Framework Laptop 13 RISC-V (DeepComputing FML13V01).
#
# Matches DC-DeepComputing/fml13v01-linux (branch fm7110-6.6, Linux 6.6.20) so the
# VeriSilicon DC8200 display controller, Innosilicon HDMI TX, internal eDP bridge,
# PWM backlight, and Cros-EC work identically to DeepComputing's official V1.2 image,
# without requiring proprietary Imagination GPU blobs for KMS/fbcon/X11 modesetting.
#
# RT trade-off: Linux 6.6 predates mainline RISC-V PREEMPT_RT (>= 6.12). This variant
# enables CONFIG_PREEMPT=y + 1000 Hz. For hard PREEMPT_RT + NO_HZ_FULL, boot /Image
# (mainline Linux 6.18.71 LTS) from the same SD image's extlinux menu.
#
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FRAGMENT="${SCRIPT_DIR}/fml13v01-display-6.6.config"

KERNEL_SRC=""
OUT_DIR=""
CROSS_COMPILE="${CROSS_COMPILE:-riscv64-linux-gnu-}"
JOBS="$(nproc)"
DO_BUILD="yes"

usage() {
  cat <<'EOF'
Usage: kernel/riscv64/build-fml13v01-display.sh --kernel-src <dir> --out <dir> [options]

Options:
  --kernel-src <dir>     Path to DC-DeepComputing/fml13v01-linux (branch fm7110-6.6)
  --out <dir>            Out-of-tree build directory (O=<dir>)
  --cross <prefix>       CROSS_COMPILE prefix (default: riscv64-linux-gnu-)
  --jobs <N>             Parallel make jobs (default: nproc)
  --config-only          Merge config and run olddefconfig without compiling
  -h, --help             Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --kernel-src)  KERNEL_SRC="${2:?--kernel-src requires a path}"; shift 2 ;;
    --out)         OUT_DIR="${2:?--out requires a path}"; shift 2 ;;
    --cross)       CROSS_COMPILE="${2:?--cross requires a prefix}"; shift 2 ;;
    --jobs)        JOBS="${2:?--jobs requires a number}"; shift 2 ;;
    --config-only) DO_BUILD="no"; shift ;;
    -h|--help)     usage; exit 0 ;;
    *)             echo "build-fml13v01-display.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$KERNEL_SRC" ] || [ ! -f "$KERNEL_SRC/Makefile" ]; then
  echo "build-fml13v01-display.sh: --kernel-src must point to fml13v01-linux source tree" >&2
  exit 1
fi
if [ -z "$OUT_DIR" ]; then
  echo "build-fml13v01-display.sh: --out is required" >&2
  exit 1
fi
if [ ! -f "$KERNEL_SRC/arch/riscv/configs/fml13v01_defconfig" ]; then
  echo "build-fml13v01-display.sh: missing fml13v01_defconfig in $KERNEL_SRC (expected branch fm7110-6.6)" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
MAKE_ARGS=(ARCH=riscv "CROSS_COMPILE=${CROSS_COMPILE}" "O=${OUT_DIR}")

echo "==> Generating base fml13v01_defconfig..."
make -C "$KERNEL_SRC" "${MAKE_ARGS[@]}" fml13v01_defconfig >/dev/null

echo "==> Merging Monarchy display/peripheral fragment: ${FRAGMENT}"
(cd "$KERNEL_SRC" && ARCH=riscv CROSS_COMPILE="$CROSS_COMPILE" \
  ./scripts/kconfig/merge_config.sh -m -O "$OUT_DIR" "$OUT_DIR/.config" "$FRAGMENT")

echo "==> Running olddefconfig..."
make -C "$KERNEL_SRC" "${MAKE_ARGS[@]}" olddefconfig >/dev/null

for sym in CONFIG_DRM_VERISILICON=y CONFIG_STARFIVE_INNO_HDMI=y CONFIG_FRAMEBUFFER_CONSOLE=y CONFIG_PREEMPT=y; do
  if ! grep -qx "$sym" "${OUT_DIR}/.config"; then
    echo "build-fml13v01-display.sh: FAIL: expected $sym in ${OUT_DIR}/.config" >&2
    exit 1
  fi
done
echo "==> Display kernel config verified: ${OUT_DIR}/.config"

if [ "$DO_BUILD" = "no" ]; then
  exit 0
fi

echo "==> Building Image, starfive/jh7110-deepcomputing-fml13v01.dtb, and modules (-j${JOBS})..."
make -C "$KERNEL_SRC" "${MAKE_ARGS[@]}" -j"$JOBS" Image dtbs modules
echo "==> Installing modules to ${OUT_DIR}/modules-stage..."
rm -rf "${OUT_DIR}/modules-stage"
make -C "$KERNEL_SRC" "${MAKE_ARGS[@]}" INSTALL_MOD_PATH="${OUT_DIR}/modules-stage" modules_install >/dev/null

echo "==> Build complete:"
ls -lh "${OUT_DIR}/arch/riscv/boot/Image" "${OUT_DIR}/arch/riscv/boot/dts/starfive/jh7110-deepcomputing-fml13v01.dtb"
