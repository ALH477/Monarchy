#!/usr/bin/env bash
# vm/monarchy-riscv-virt.sh -- Boot a MonarchyOS riscv64 PREEMPT_RT kernel Image
# and raw SD image in QEMU 'virt' for smoke testing.
#
# WARNING: QEMU '-M virt' emulates a generic RISC-V virt machine, NOT the
# DeepComputing FML13V01 (StarFive JH7110) mainboard. Use this to verify
# PREEMPT_RT, CPU isolation, rc.S/rc.M init, and relocated .txz binaries --
# not hardware drivers, U-Boot SPL, or real-world cyclictest jitter.
#
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

KERNEL=""
IMAGE=""
SMP="4"
MEM="2G"
ROOT_DEV="/dev/vda2"
ISOL_ARGS="isolcpus=domain,managed_irq,2,3 nohz_full=2,3 rcu_nocbs=2,3 rcu_nocb_poll irqaffinity=0,1 skew_tick=1 nowatchdog"
EXTRA_APPEND=""
QEMU_BIN="${QEMU_RISCV64:-}"
NO_ISOL="no"

usage() {
  cat <<'EOF'
Usage: vm/monarchy-riscv-virt.sh --kernel <Image> --image <sd.img> [options]

Boot a MonarchyOS riscv64 PREEMPT_RT kernel and SD image in QEMU '-M virt'.
(QEMU virt is for software smoke testing only; it is NOT the FML13V01 board.)

Required:
  --kernel <path>      Path to riscv64 Linux Image (e.g. arch/riscv/boot/Image)
  --image <path>       Path to raw GPT disk image (from image/monarchy-sd-image.sh)

Optional:
  --smp <N>            vCPU count (default: 4, matching quad-core JH7110)
  --mem <size>         Guest RAM (default: 2G)
  --root <dev>         Root partition device (default: /dev/vda2)
  --no-isolation       Omit isolcpus/nohz_full/rcu_nocbs/irqaffinity args
  --append <args>      Extra kernel command-line arguments
  --qemu <path>        Path to qemu-system-riscv64 (default: auto-detect)
  -h, --help           Show this help

Exit QEMU serial console with: Ctrl-A then X
EOF
}

die() {
  echo "monarchy-riscv-virt.sh: $*" >&2
  exit 1
}

while [ $# -gt 0 ]; do
  case "$1" in
    --kernel)       KERNEL="${2:?--kernel requires a path}"; shift 2 ;;
    --image)        IMAGE="${2:?--image requires a path}"; shift 2 ;;
    --smp)          SMP="${2:?--smp requires a number}"; shift 2 ;;
    --mem)          MEM="${2:?--mem requires a size}"; shift 2 ;;
    --root)         ROOT_DEV="${2:?--root requires a device}"; shift 2 ;;
    --no-isolation) NO_ISOL="yes"; shift ;;
    --append)       EXTRA_APPEND="${2:?--append requires args}"; shift 2 ;;
    --qemu)         QEMU_BIN="${2:?--qemu requires a path}"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    *)              die "unknown option: $1 (try --help)" ;;
  esac
done

[ -n "$KERNEL" ] || die "--kernel is required"
[ -n "$IMAGE" ]  || die "--image is required"
[ -f "$KERNEL" ] || die "kernel Image not found: $KERNEL"
[ -f "$IMAGE" ]  || die "disk image not found: $IMAGE"

if [ -z "$QEMU_BIN" ]; then
  if command -v qemu-system-riscv64 >/dev/null 2>&1; then
    QEMU_BIN="$(command -v qemu-system-riscv64)"
  else
    for cand in /nix/store/*-qemu-*/bin/qemu-system-riscv64; do
      if [ -x "$cand" ]; then
        QEMU_BIN="$cand"
        break
      fi
    done
  fi
fi
if [ -z "$QEMU_BIN" ] || [ ! -x "$QEMU_BIN" ]; then die "qemu-system-riscv64 not found (install qemu-system-misc or pass --qemu)"; fi

APPEND="console=ttyS0 earlycon=sbi root=${ROOT_DEV} rootwait rw"
if [ "$NO_ISOL" != "yes" ]; then
  APPEND="${APPEND} ${ISOL_ARGS}"
fi
if [ -n "$EXTRA_APPEND" ]; then
  APPEND="${APPEND} ${EXTRA_APPEND}"
fi

echo "==> Booting MonarchyOS riscv64 in QEMU virt (NOT FML13V01 hardware)"
echo "    QEMU:   $QEMU_BIN"
echo "    Kernel: $KERNEL"
echo "    Image:  $IMAGE"
echo "    vCPUs:  $SMP, RAM: $MEM"
echo "    Append: $APPEND"
echo "    (Press Ctrl-A then X to exit QEMU)"

exec "$QEMU_BIN" \
  -M virt \
  -smp "$SMP" \
  -m "$MEM" \
  -nographic \
  -kernel "$KERNEL" \
  -drive "file=${IMAGE},format=raw,if=virtio" \
  -append "$APPEND"
