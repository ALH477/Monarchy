#!/usr/bin/env bash
# image/monarchy-sd-image.sh -- rootless, fast-building SD-card image builder
# for MonarchyOS on RISC-V (Framework Laptop 13 / DeepComputing FML13V01).
#
# Builds a GPT disk image with:
#   - Optional U-Boot SPL (GUID 2E54B353-1271-4842-806F-E436D6AF6985) and
#     u-boot.itb partitions when --spl / --uboot-itb are given (SD firmware boot)
#   - FAT32 boot partition (LABEL=MONARCHY_BT) with /extlinux/extlinux.conf,
#     /Image, and /dtbs/starfive/<dtb>
#   - ext4 root partition (LABEL=MONARCHY_ROOT) populated rootlessly via
#     mkfs.ext4 -d
#
# No root privileges, no loop devices, no chroot required.
set -euo pipefail

PATH="${PATH}:/sbin:/usr/sbin"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

OUTPUT=""
ROOTFS=""
MINIMAL_ROOTFS="no"
KERNEL=""
DTB=""
EXTLINUX="${REPO_ROOT}/boards/framework13-riscv/extlinux.conf"
SPL=""
UBOOT_ITB=""
BOOT_MB=32
ROOT_MB=64
STAGE_BINS=()
PACKAGE_DIRS=()

usage() {
  cat <<'EOF'
Usage: image/monarchy-sd-image.sh --output <file.img> (--rootfs <dir> | --minimal-rootfs) [options]

Options:
  --output <file.img>    Output raw SD-card image path (required)
  --rootfs <dir>         Pack an existing rootfs directory
  --minimal-rootfs       Generate a lean Slackware-style Monarchy riscv64 rootfs
  --packages <dir>       Install all *.txz Slackware packages from <dir> into rootfs
                         rootlessly (repeatable; records pkgtools metadata and applies
                         safe relative symlink stanzas from install/doinst.sh)
  --stage-bin <file>     Copy a cross-compiled binary into /usr/bin (repeatable, with --minimal-rootfs)
  --kernel <Image>       RISC-V Linux kernel Image to copy to boot partition (/Image)
  --dtb <file.dtb>       DeviceTree blob to copy to /dtbs/starfive/<basename>
  --extlinux <file>      extlinux.conf template (default: boards/framework13-riscv/extlinux.conf)
  --boot-mb <N>          FAT32 boot partition size in MiB (default: 32)
  --root-mb <N>          ext4 root partition size in MiB (default: 64)
  --spl <file>           Optional U-Boot SPL (u-boot-spl.bin.normal.out) for SD firmware boot
  --uboot-itb <file>     Optional U-Boot FIT image (u-boot.itb) for SD firmware boot
  -h, --help             Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --output)         OUTPUT="${2:?--output requires a path}"; shift 2 ;;
    --rootfs)         ROOTFS="${2:?--rootfs requires a directory}"; shift 2 ;;
    --minimal-rootfs) MINIMAL_ROOTFS="yes"; shift ;;
    --packages)       PACKAGE_DIRS+=("${2:?--packages requires a directory}"); shift 2 ;;
    --stage-bin)      STAGE_BINS+=("${2:?--stage-bin requires a file}"); shift 2 ;;
    --kernel)         KERNEL="${2:?--kernel requires a file}"; shift 2 ;;
    --dtb)            DTB="${2:?--dtb requires a file}"; shift 2 ;;
    --extlinux)       EXTLINUX="${2:?--extlinux requires a file}"; shift 2 ;;
    --boot-mb)        BOOT_MB="${2:?--boot-mb requires an integer}"; shift 2 ;;
    --root-mb)        ROOT_MB="${2:?--root-mb requires an integer}"; shift 2 ;;
    --spl)            SPL="${2:?--spl requires a file}"; shift 2 ;;
    --uboot-itb)      UBOOT_ITB="${2:?--uboot-itb requires a file}"; shift 2 ;;
    -h|--help)        usage; exit 0 ;;
    *)                echo "monarchy-sd-image.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$OUTPUT" ]; then
  echo "monarchy-sd-image.sh: --output is required" >&2; usage >&2; exit 2
fi
if [ -n "$ROOTFS" ] && [ "$MINIMAL_ROOTFS" = "yes" ]; then
  echo "monarchy-sd-image.sh: specify either --rootfs or --minimal-rootfs, not both" >&2; exit 2
fi
if [ -z "$ROOTFS" ] && [ "$MINIMAL_ROOTFS" != "yes" ]; then
  echo "monarchy-sd-image.sh: specify --rootfs <dir> or --minimal-rootfs" >&2; exit 2
fi
if [ -n "$ROOTFS" ] && [ ! -d "$ROOTFS" ]; then
  echo "monarchy-sd-image.sh: rootfs directory not found: $ROOTFS" >&2; exit 1
fi
if [ -n "$KERNEL" ] && [ ! -f "$KERNEL" ]; then
  echo "monarchy-sd-image.sh: kernel file not found: $KERNEL" >&2; exit 1
fi
if [ -n "$DTB" ] && [ ! -f "$DTB" ]; then
  echo "monarchy-sd-image.sh: dtb file not found: $DTB" >&2; exit 1
fi
if [ ! -f "$EXTLINUX" ]; then
  echo "monarchy-sd-image.sh: extlinux.conf not found: $EXTLINUX" >&2; exit 1
fi
if { [ -n "$SPL" ] && [ -z "$UBOOT_ITB" ]; } || { [ -z "$SPL" ] && [ -n "$UBOOT_ITB" ]; }; then
  echo "monarchy-sd-image.sh: --spl and --uboot-itb must be passed together" >&2; exit 2
fi
for pdir in "${PACKAGE_DIRS[@]}"; do
  if [ ! -d "$pdir" ]; then
    echo "monarchy-sd-image.sh: --packages directory not found: $pdir" >&2; exit 1
  fi
done

for cmd in sfdisk mkfs.vfat mkfs.ext4 mmd mcopy dd truncate; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "monarchy-sd-image.sh: missing required tool: $cmd" >&2
    exit 1
  fi
done

T0="$(date +%s)"
WORK="$(mktemp -d)"
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

build_minimal_rootfs() {
  local r="$1"
  mkdir -p \
    "$r/bin" "$r/sbin" "$r/usr/bin" "$r/usr/sbin" "$r/usr/share/monarchy" \
    "$r/lib" "$r/etc/rc.d" "$r/etc/monarchy" "$r/boot" "$r/dev" "$r/proc" \
    "$r/sys" "$r/run" "$r/tmp" "$r/root" "$r/home" \
    "$r/var/lib/pkgtools/packages" "$r/var/lib/pkgtools/scripts" "$r/var/log"
  chmod 1777 "$r/tmp"

  echo "monarchy-riscv" > "$r/etc/HOSTNAME"
  cat > "$r/etc/monarchy-release" <<EOF
MonarchyOS riscv64 (Framework 13 / JH7110 minimal rootfs)
EOF

  cat > "$r/etc/fstab" <<EOF
LABEL=MONARCHY_ROOT  /      ext4  defaults,noatime  1 1
LABEL=MONARCHY_BT    /boot  vfat  defaults,noatime  0 2
proc                 /proc  proc  defaults          0 0
sysfs                /sys   sysfs defaults          0 0
tmpfs                /run   tmpfs defaults,mode=0755 0 0
EOF

  cat > "$r/etc/rc.d/rc.S" <<'EOF'
#!/bin/sh
# /etc/rc.d/rc.S -- minimal MonarchyOS riscv64 system initialization
mount -t proc proc /proc 2>/dev/null || true
mount -t sysfs sysfs /sys 2>/dev/null || true
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mount -t tmpfs -o mode=0755 tmpfs /run 2>/dev/null || true
if [ -r /etc/HOSTNAME ]; then
  hostname "$(cat /etc/HOSTNAME)" 2>/dev/null || true
fi
echo "MonarchyOS riscv64: rc.S complete"
EOF
  chmod 0755 "$r/etc/rc.d/rc.S"

  cat > "$r/etc/rc.d/rc.M" <<'EOF'
#!/bin/sh
# /etc/rc.d/rc.M -- multi-user initialization
if [ -x /etc/rc.d/rc.firewall ]; then /etc/rc.d/rc.firewall start; fi
if [ -x /etc/rc.d/rc.rtaudio ]; then /etc/rc.d/rc.rtaudio start; fi
if [ -x /etc/rc.d/rc.demod ]; then /etc/rc.d/rc.demod start; fi
if [ -x /etc/rc.d/rc.local ]; then /etc/rc.d/rc.local; fi
EOF
  chmod 0755 "$r/etc/rc.d/rc.M"

  cat > "$r/etc/rc.d/rc.local" <<'EOF'
#!/bin/sh
# /etc/rc.d/rc.local -- local administrator startup commands
EOF
  chmod 0755 "$r/etc/rc.d/rc.local"

  for f in monarchy.conf firewall.conf demod.conf rtaudio.conf; do
    if [ -f "${REPO_ROOT}/etc/monarchy/${f}" ]; then
      cp "${REPO_ROOT}/etc/monarchy/${f}" "$r/etc/monarchy/${f}"
    fi
  done
  for rc in rc.firewall rc.rtaudio rc.demod; do
    if [ -f "${REPO_ROOT}/etc/rc.d/${rc}" ]; then
      cp "${REPO_ROOT}/etc/rc.d/${rc}" "$r/etc/rc.d/${rc}"
      chmod 0755 "$r/etc/rc.d/${rc}"
    fi
  done
  for sc in demod demod-mixer demod-rt-pinned demod-user-start demod-autolink; do
    if [ -f "${REPO_ROOT}/scripts/${sc}" ]; then
      cp "${REPO_ROOT}/scripts/${sc}" "$r/usr/bin/${sc}"
      chmod 0755 "$r/usr/bin/${sc}"
    fi
  done
  if [ -f "${REPO_ROOT}/etc/security/limits.d/99-monarchy-audio.conf" ]; then
    mkdir -p "$r/etc/security/limits.d"
    cp "${REPO_ROOT}/etc/security/limits.d/99-monarchy-audio.conf" "$r/etc/security/limits.d/99-monarchy-audio.conf"
  fi
  if [ -f "${REPO_ROOT}/docs/HANDBOOK.md" ]; then
    cp "${REPO_ROOT}/docs/HANDBOOK.md" "$r/usr/share/monarchy/HANDBOOK.md"
  fi

  local b
  for b in "${STAGE_BINS[@]}"; do
    if [ ! -f "$b" ]; then
      echo "monarchy-sd-image.sh: --stage-bin not found: $b" >&2
      exit 1
    fi
    cp "$b" "$r/usr/bin/$(basename "$b")"
    chmod 0755 "$r/usr/bin/$(basename "$b")"
  done
}

# Safely apply standard Slackware makepkg symlink stanzas from install/doinst.sh
# without executing arbitrary target scripts on the cross-build host.
apply_safe_doinst() {
  local r="$1" doinst="$2" pkgbase="$3"
  local line dir link target skipped=0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ""|\#*) continue ;;
    esac
    # Match: ( cd <relpath> ; rm -rf <link> ; ln -sf <target> <link> )
    if [[ "$line" =~ ^\([[:space:]]*cd[[:space:]]+([^[:space:];]+)[[:space:]]*\;[[:space:]]*rm[[:space:]]+-rf[[:space:]]+([^[:space:];]+)[[:space:]]*\;[[:space:]]*ln[[:space:]]+-sf[[:space:]]+([^[:space:];]+)[[:space:]]+([^[:space:];\)]+)[[:space:]]*\)$ ]]; then
      dir="${BASH_REMATCH[1]}"
      link="${BASH_REMATCH[2]}"
      target="${BASH_REMATCH[3]}"
      # Reject absolute paths or parent escapes
      case "$dir" in
        /*|..|../*|*/..|*/../*) skipped=$((skipped + 1)); continue ;;
      esac
      case "$link" in
        /*|..|../*|*/..|*/../*|*/*) skipped=$((skipped + 1)); continue ;;
      esac
      mkdir -p "${r}/${dir}"
      rm -rf "${r:?}/${dir}/${link}"
      ln -sf "$target" "${r}/${dir}/${link}"
    else
      skipped=$((skipped + 1))
    fi
  done < "$doinst"
  if [ "$skipped" -gt 0 ]; then
    echo "  note: ${pkgbase}: ${skipped} non-symlink doinst.sh line(s) deferred to /var/lib/pkgtools/scripts/${pkgbase}"
  fi
}

install_txz_packages() {
  local r="$1" pdir pkg pkgbase meta_dir installed=0
  mkdir -p "$r/var/lib/pkgtools/packages" "$r/var/lib/pkgtools/scripts"
  for pdir in "${PACKAGE_DIRS[@]}"; do
    while IFS= read -r -d '' pkg; do
      pkgbase="$(basename "$pkg" .txz)"
      meta_dir="${WORK}/pkgmeta/${pkgbase}"
      mkdir -p "$meta_dir"
      tar -xJf "$pkg" -C "$r" --exclude="./install" --exclude="install"
      tar -xJf "$pkg" -C "$meta_dir" ./install 2>/dev/null || tar -xJf "$pkg" -C "$meta_dir" install 2>/dev/null || true
      {
        echo "PACKAGE NAME:     ${pkgbase}"
        echo "COMPRESSED PACKAGE SIZE:     $(( $(wc -c < "$pkg") / 1024 ))K"
        echo "PACKAGE LOCATION: ${pkg}"
        echo "PACKAGE DESCRIPTION:"
        if [ -f "${meta_dir}/install/slack-desc" ]; then
          grep -v '^#' "${meta_dir}/install/slack-desc" | grep -v '^[[:space:]]*|-----handy-ruler' | sed '/^$/d'
        fi
        echo "FILE LIST:"
        tar -tJf "$pkg" | sed 's|^\./||' | grep -v '^$' | grep -v '^install/'
      } > "$r/var/lib/pkgtools/packages/${pkgbase}"
      if [ -f "${meta_dir}/install/doinst.sh" ]; then
        cp "${meta_dir}/install/doinst.sh" "$r/var/lib/pkgtools/scripts/${pkgbase}"
        chmod 0755 "$r/var/lib/pkgtools/scripts/${pkgbase}"
        apply_safe_doinst "$r" "${meta_dir}/install/doinst.sh" "$pkgbase"
      fi
      installed=$((installed + 1))
    done < <(find "$pdir" -maxdepth 1 -type f -name "*.txz" -print0 | sort -z)
  done
  echo "Installed ${installed} Slackware .txz package(s) into rootfs"
}

if [ "$MINIMAL_ROOTFS" = "yes" ]; then
  ROOTFS="${WORK}/rootfs"
  build_minimal_rootfs "$ROOTFS"
elif [ "${#PACKAGE_DIRS[@]}" -gt 0 ]; then
  # Copy caller rootfs so --packages does not mutate the source directory
  STAGED_ROOTFS="${WORK}/rootfs"
  mkdir -p "$STAGED_ROOTFS"
  cp -a "${ROOTFS}/." "$STAGED_ROOTFS/"
  ROOTFS="$STAGED_ROOTFS"
fi

if [ "${#PACKAGE_DIRS[@]}" -gt 0 ]; then
  install_txz_packages "$ROOTFS"
fi

# --- Build FAT32 boot partition image (rootless via mkfs.vfat + mtools) ---
BOOT_IMG="${WORK}/boot.vfat"
truncate -s "${BOOT_MB}M" "$BOOT_IMG"
mkfs.vfat -F 32 -n "MONARCHY_BT" "$BOOT_IMG" >/dev/null
mmd -i "$BOOT_IMG" ::/extlinux ::/dtbs ::/dtbs/starfive
mcopy -i "$BOOT_IMG" "$EXTLINUX" ::/extlinux/extlinux.conf
if [ -n "$KERNEL" ]; then
  mcopy -i "$BOOT_IMG" "$KERNEL" ::/Image
fi
if [ -n "$DTB" ]; then
  mcopy -i "$BOOT_IMG" "$DTB" "::/dtbs/starfive/$(basename "$DTB")"
fi

# --- Build ext4 root partition image (rootless via mkfs.ext4 -d) ----------
ROOT_IMG="${WORK}/root.ext4"
truncate -s "${ROOT_MB}M" "$ROOT_IMG"
mkfs.ext4 -q -F -L "MONARCHY_ROOT" -d "$ROOTFS" "$ROOT_IMG"

# --- Assemble GPT disk image ----------------------------------------------
SECTOR_PER_MB=2048
BOOT_SECTORS=$((BOOT_MB * SECTOR_PER_MB))
ROOT_SECTORS=$((ROOT_MB * SECTOR_PER_MB))

if [ -n "$SPL" ]; then
  SPL_START=$((2 * SECTOR_PER_MB))
  SPL_SECTORS=$((2 * SECTOR_PER_MB))
  ITB_START=$((4 * SECTOR_PER_MB))
  ITB_SECTORS=$((4 * SECTOR_PER_MB))
  BOOT_START=$((8 * SECTOR_PER_MB))
  ROOT_START=$((BOOT_START + BOOT_SECTORS))
  TOTAL_MB=$((8 + BOOT_MB + ROOT_MB + 2))
else
  BOOT_START=$((2 * SECTOR_PER_MB))
  ROOT_START=$((BOOT_START + BOOT_SECTORS))
  TOTAL_MB=$((2 + BOOT_MB + ROOT_MB + 2))
fi

mkdir -p "$(dirname "$OUTPUT")"
rm -f "$OUTPUT"
truncate -s "${TOTAL_MB}M" "$OUTPUT"

if [ -n "$SPL" ]; then
  sfdisk -q "$OUTPUT" <<EOF
label: gpt
unit: sectors
start=${SPL_START}, size=${SPL_SECTORS}, type=2E54B353-1271-4842-806F-E436D6AF6985, name="spl"
start=${ITB_START}, size=${ITB_SECTORS}, type=BC13C2FF-59E6-4262-A352-B275FD6F7172, name="uboot"
start=${BOOT_START}, size=${BOOT_SECTORS}, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="boot", attrs=LegacyBIOSBootable
start=${ROOT_START}, size=${ROOT_SECTORS}, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="root"
EOF
  dd if="$SPL"       of="$OUTPUT" bs=512 seek="$SPL_START"  conv=notrunc status=none
  dd if="$UBOOT_ITB" of="$OUTPUT" bs=512 seek="$ITB_START"  conv=notrunc status=none
else
  sfdisk -q "$OUTPUT" <<EOF
label: gpt
unit: sectors
start=${BOOT_START}, size=${BOOT_SECTORS}, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="boot", attrs=LegacyBIOSBootable
start=${ROOT_START}, size=${ROOT_SECTORS}, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="root"
EOF
fi

dd if="$BOOT_IMG" of="$OUTPUT" bs=512 seek="$BOOT_START" conv=notrunc status=none
dd if="$ROOT_IMG" of="$OUTPUT" bs=512 seek="$ROOT_START" conv=notrunc status=none

T1="$(date +%s)"
ELAPSED=$((T1 - T0))
BYTES="$(wc -c < "$OUTPUT")"
MIB=$((BYTES / 1048576))
echo "Built SD image: ${OUTPUT}"
echo "  Size:       ${MIB} MiB (${BYTES} bytes)"
EXTRA_PARTS=""
if [ -n "$SPL" ]; then EXTRA_PARTS=", +SPL/uboot"; fi
echo "  Partitions: boot=${BOOT_MB} MiB (FAT32), root=${ROOT_MB} MiB (ext4)${EXTRA_PARTS}"
echo "  Build time: ${ELAPSED}s"
