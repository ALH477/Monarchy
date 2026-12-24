#!/usr/bin/env bash
# vm/monarchy-riscv-virt.sh -- Boot a MonarchyOS riscv64 kernel Image and raw SD
# image in QEMU 'virt' for smoke testing (SSH, USB, framebuffer console, RT).
#
# WARNING: QEMU '-M virt' emulates a generic RISC-V virt machine, NOT the
# DeepComputing FML13V01 (StarFive JH7110) mainboard. Use this to verify
# PREEMPT_RT, SSH first-boot, USB xHCI enumeration, fbcon banner, and .txz
# packages -- not JH7110 DC8200 HDMI hardware, U-Boot SPL, or real RT jitter.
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
SSH_PORT=""
ENABLE_USB="no"
USB_DISK=""
ENABLE_GPU="no"
MONITOR_SOCK=""

usage() {
  cat <<'EOF'
Usage: vm/monarchy-riscv-virt.sh --kernel <Image> --image <sd.img> [options]

Required:
  --kernel <path>       Path to riscv64 Linux Image
  --image <path>        Path to raw GPT disk image (from image/monarchy-sd-image.sh)

Optional:
  --smp <N>             vCPU count (default: 4, matching quad-core JH7110)
  --mem <size>          Guest RAM (default: 2G)
  --root <dev>          Root partition device (default: /dev/vda2)
  --no-isolation        Omit isolcpus/nohz_full/rcu_nocbs/irqaffinity args
  --ssh-port <port>     Attach virtio-net user-mode NAT forwarding 127.0.0.1:<port>->22
  --usb                 Attach qemu-xhci + usb-kbd (+ usb-storage if --usb-disk given)
  --usb-disk <file>     Raw image to attach as USB mass storage (implies --usb)
  --gpu                 Attach virtio-gpu-pci for framebuffer console testing
  --monitor-sock <path> Expose QEMU HMP monitor on unix socket (for screendump)
  --append <args>       Extra kernel command-line arguments
  --qemu <path>         Path to qemu-system-riscv64 (default: auto-detect)
  -h, --help            Show this help
EOF
}

die() { echo "monarchy-riscv-virt.sh: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --kernel)       KERNEL="${2:?--kernel requires a path}"; shift 2 ;;
    --image)        IMAGE="${2:?--image requires a path}"; shift 2 ;;
    --smp)          SMP="${2:?--smp requires a number}"; shift 2 ;;
    --mem)          MEM="${2:?--mem requires a size}"; shift 2 ;;
    --root)         ROOT_DEV="${2:?--root requires a device}"; shift 2 ;;
    --no-isolation) NO_ISOL="yes"; shift ;;
    --ssh-port)     SSH_PORT="${2:?--ssh-port requires a port}"; shift 2 ;;
    --usb)          ENABLE_USB="yes"; shift ;;
    --usb-disk)     USB_DISK="${2:?--usb-disk requires a file}"; ENABLE_USB="yes"; shift 2 ;;
    --gpu)          ENABLE_GPU="yes"; shift ;;
    --monitor-sock) MONITOR_SOCK="${2:?--monitor-sock requires a path}"; shift 2 ;;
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
      if [ -x "$cand" ]; then QEMU_BIN="$cand"; break; fi
    done
  fi
fi
if [ -z "$QEMU_BIN" ] || [ ! -x "$QEMU_BIN" ]; then die "qemu-system-riscv64 not found"; fi

APPEND="console=tty0 console=ttyS0 earlycon=sbi root=${ROOT_DEV} rootwait rw"
if [ "$NO_ISOL" != "yes" ]; then APPEND="${APPEND} ${ISOL_ARGS}"; fi
if [ -n "$EXTRA_APPEND" ]; then APPEND="${APPEND} ${EXTRA_APPEND}"; fi

QEMU_ARGS=(
  -M virt
  -smp "$SMP"
  -m "$MEM"
  -kernel "$KERNEL"
  -drive "file=${IMAGE},format=raw,if=virtio"
  -append "$APPEND"
)

if [ "$ENABLE_GPU" = "yes" ]; then
  QEMU_ARGS+=(-display none -serial stdio -device virtio-gpu-pci)
else
  QEMU_ARGS+=(-nographic)
fi

if [ -n "$SSH_PORT" ]; then
  QEMU_ARGS+=(-netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22" -device "virtio-net-pci,netdev=net0")
fi

if [ "$ENABLE_USB" = "yes" ]; then
  QEMU_ARGS+=(-device "qemu-xhci,id=xhci" -device "usb-kbd,bus=xhci.0")
  if [ -n "$USB_DISK" ]; then
    QEMU_ARGS+=(-drive "if=none,id=usbdisk,format=raw,file=${USB_DISK}" -device "usb-storage,bus=xhci.0,drive=usbdisk")
  fi
fi

if [ -n "$MONITOR_SOCK" ]; then
  QEMU_ARGS+=(-monitor "unix:${MONITOR_SOCK},server,nowait")
fi

echo "==> Booting MonarchyOS riscv64 in QEMU virt (NOT FML13V01 hardware)"
echo "    QEMU:   $QEMU_BIN"
echo "    Kernel: $KERNEL"
echo "    Image:  $IMAGE"
if [ -n "$SSH_PORT" ]; then echo "    SSH:    ssh -p ${SSH_PORT} monarch@127.0.0.1"; fi
exec "$QEMU_BIN" "${QEMU_ARGS[@]}"
