#!/usr/bin/env bash
# kernel/riscv64/merge-jh7110-rt.sh -- merge the JH7110 + PREEMPT_RT fragment
# onto mainline Linux defconfig and verify key symbols survive olddefconfig.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
FRAGMENT="${SCRIPT_DIR}/jh7110-rt.config"
HARDENING="${REPO_ROOT}/kernel/monarchy-hardening.config"

KERNEL_SRC=""
OUT_DIR=""
CROSS_COMPILE="${CROSS_COMPILE:-riscv64-linux-gnu-}"
WITH_HARDENING="no"

usage() {
  cat <<'EOF'
Usage: kernel/riscv64/merge-jh7110-rt.sh --kernel-src <dir> [options]

Options:
  --kernel-src <dir>     Path to mainline Linux >= 6.13 source tree (required)
  --out <dir>            Out-of-tree build directory (O=<dir>; default: in-tree)
  --cross <prefix>       CROSS_COMPILE prefix (default: riscv64-linux-gnu-)
  --with-hardening       Also merge kernel/monarchy-hardening.config
  -h, --help             Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --kernel-src)     KERNEL_SRC="${2:?--kernel-src requires a path}"; shift 2 ;;
    --out)            OUT_DIR="${2:?--out requires a path}"; shift 2 ;;
    --cross)          CROSS_COMPILE="${2:?--cross requires a prefix}"; shift 2 ;;
    --with-hardening) WITH_HARDENING="yes"; shift ;;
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

echo "==> Generating base riscv defconfig..."
make -C "$KERNEL_SRC" "${MAKE_ARGS[@]}" defconfig >/dev/null

FRAGMENTS=("$FRAGMENT")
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
echo "==> Verifying required PREEMPT_RT and JH7110 symbols in ${CFG}:"
REQUIRED=(
  "CONFIG_PREEMPT_RT=y"
  "CONFIG_NO_HZ_FULL=y"
  "CONFIG_RCU_NOCB_CPU=y"
  "CONFIG_CPU_ISOLATION=y"
  "CONFIG_ARCH_STARFIVE=y"
  "CONFIG_SOC_STARFIVE=y"
  "CONFIG_PINCTRL_STARFIVE_JH7110_SYS=y"
  "CONFIG_CLK_STARFIVE_JH7110_SYS=y"
  "CONFIG_MMC_DW_STARFIVE=y"
  "CONFIG_USB_CDNS3_STARFIVE=y"
  "CONFIG_PCIE_STARFIVE_HOST=y"
  "CONFIG_SERIAL_8250_DW=y"
  "CONFIG_EXT4_FS=y"
  "CONFIG_VFAT_FS=y"
  "CONFIG_NF_TABLES=m"
  "CONFIG_SECURITY_YAMA=y"
  "CONFIG_SECCOMP_FILTER=y"
)

missing=0
for sym in "${REQUIRED[@]}"; do
  if grep -qx "$sym" "$CFG"; then
    printf "  [ok]   %s\n" "$sym"
  else
    printf "  [MISS] %s\n" "$sym" >&2
    missing=$((missing + 1))
  fi
done

if [ "$missing" -ne 0 ]; then
  echo "merge-jh7110-rt.sh: ${missing} required symbol(s) did not survive olddefconfig" >&2
  exit 1
fi

echo "==> Config verified: ${CFG}"
