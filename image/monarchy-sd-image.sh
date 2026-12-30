#!/usr/bin/env bash
# image/monarchy-sd-image.sh -- rootless, fast-building SD-card image builder
# for MonarchyOS on RISC-V (Framework Laptop 13 / DeepComputing FML13V01).
#
# Builds a GPT disk image with:
#   - Optional U-Boot SPL (GUID 2E54B353-1271-4842-806F-E436D6AF6985) and
#     u-boot.itb partitions when --spl / --uboot-itb are given (SD firmware boot)
#   - FAT32 boot partition (LABEL=MONARCHY_BT) with /extlinux/extlinux.conf,
#     /Image (6.18 PREEMPT_RT), optional /Image-display (6.6.20 DC8200/HDMI),
#     and /dtbs/starfive/<dtb>
#   - ext4 root partition (LABEL=MONARCHY_ROOT) populated rootlessly via
#     mkfs.ext4 -d, with per-kernel /lib/modules/<ver>, first-boot SSH
#     (SHA-512 hashed password, expired at first login), DHCP/USB-Ethernet,
#     and framebuffer + serial login banners.
#
# No root privileges, no loop devices, no chroot required.
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

PATH="${PATH}:/sbin:/usr/sbin"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

OUTPUT=""
ROOTFS=""
MINIMAL_ROOTFS="no"
KERNEL=""
DTB=""
MODULES_DIR=""
DISPLAY_KERNEL=""
DISPLAY_DTB=""
DISPLAY_MODULES_DIR=""
EXTLINUX="${REPO_ROOT}/boards/framework13-riscv/extlinux.conf"
ROOT_PARTUUID="6d696e69-7374-7261-6379-4f53726f6f74"
SPL=""
UBOOT_ITB=""
SPL_LAYOUT="sdk"
BOOT_MB=""
ROOT_MB=64
SSH_ENABLE="yes"
SSH_USER="monarch"
SSH_PASSWORD="monarchy"
SSH_PASSWORD_SET="no"
X11_SESSION="openbox"
KIOSK="no"
STAGE_BINS=()
PACKAGE_DIRS=()

usage() {
  cat <<'EOF'
Usage: image/monarchy-sd-image.sh --output <file.img> (--rootfs <dir> | --minimal-rootfs) [options]

Options:
  --output <file.img>         Output raw SD-card image path (required)
  --rootfs <dir>              Pack an existing rootfs directory
  --minimal-rootfs            Generate a lean Slackware-style Monarchy riscv64 rootfs
  --packages <dir>            Install all *.txz Slackware packages from <dir> into rootfs
                              rootlessly (repeatable)
  --stage-bin <file>          Copy a cross-compiled binary into /usr/bin (repeatable)
  --kernel <Image>            Mainline PREEMPT_RT kernel Image (/Image)
  --dtb <file.dtb>            DTB for --kernel (/dtbs/starfive/<basename>)
  --modules <dir>             Modules tree for --kernel (contains lib/modules/<ver>)
  --display-kernel <Image>    Official 6.6.20 DC8200/HDMI display kernel (/Image-display)
  --display-dtb <file.dtb>    DTB for --display-kernel (/dtbs/starfive/jh7110-deepcomputing-fml13v01-display.dtb)
  --display-modules <dir>     Modules tree for --display-kernel (contains lib/modules/<ver>)
  --extlinux <file>           extlinux.conf template (default: boards/framework13-riscv/extlinux.conf)
  --ssh-user <name>           First-boot SSH username (default: monarch; in wheel,audio)
  --ssh-password <pw>         First-boot SSH password, hashed at build time with SHA-512
                              and expired at first login (default: monarchy -- CHANGE IT)
  --no-ssh                    Disable first-boot SSH password profile and TCP 22 rule
  --session <openbox|dwm>     Default X11 session for /etc/X11/xinit and user .xinitrc (default: openbox)
  --boot-mb <N>               FAT32 boot partition size in MiB (default: 32, or 96 with dual kernels)
  --root-mb <N>               ext4 root partition size in MiB (default: 64)
  --spl <file>                Optional U-Boot SPL (u-boot-spl.bin.normal.out)
  --uboot-itb <file>          Optional U-Boot FIT image (u-boot.itb)
  --kiosk                     Boot straight into the DeMoD TERMINUS UI on the
                              framebuffer (tty1 respawns /usr/bin/kiosk-start;
                              hidden fallback to getty if DRM is unavailable).
  --layout <sdk|ubuntu>       SPL/U-Boot partition geometry (default: sdk).
                              ubuntu matches the DeepComputing Debian layout
                              (SPL @1MiB, FIT @2MiB 16MiB, no LBA-0 header).
                              sdk matches the vendor SDK (SPL @2MiB, FIT @4MiB
                              + LBA-0 boot-ROM header for sd/emmc boot).
  -h, --help                  Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --output)          OUTPUT="${2:?--output requires a path}"; shift 2 ;;
    --rootfs)          ROOTFS="${2:?--rootfs requires a directory}"; shift 2 ;;
    --minimal-rootfs)  MINIMAL_ROOTFS="yes"; shift ;;
    --packages)        PACKAGE_DIRS+=("${2:?--packages requires a directory}"); shift 2 ;;
    --stage-bin)       STAGE_BINS+=("${2:?--stage-bin requires a file}"); shift 2 ;;
    --kernel)          KERNEL="${2:?--kernel requires a file}"; shift 2 ;;
    --dtb)             DTB="${2:?--dtb requires a file}"; shift 2 ;;
    --modules)         MODULES_DIR="${2:?--modules requires a directory}"; shift 2 ;;
    --display-kernel)  DISPLAY_KERNEL="${2:?--display-kernel requires a file}"; shift 2 ;;
    --display-dtb)     DISPLAY_DTB="${2:?--display-dtb requires a file}"; shift 2 ;;
    --display-modules) DISPLAY_MODULES_DIR="${2:?--display-modules requires a directory}"; shift 2 ;;
    --extlinux)        EXTLINUX="${2:?--extlinux requires a file}"; shift 2 ;;
    --ssh-user)        SSH_USER="${2:?--ssh-user requires a username}"; shift 2 ;;
    --ssh-password)    SSH_PASSWORD="${2:?--ssh-password requires a password}"; SSH_PASSWORD_SET="yes"; shift 2 ;;
    --no-ssh)          SSH_ENABLE="no"; shift ;;
    --session)         X11_SESSION="${2:?--session requires openbox or dwm}"; shift 2 ;;
    --boot-mb)         BOOT_MB="${2:?--boot-mb requires an integer}"; shift 2 ;;
    --root-mb)         ROOT_MB="${2:?--root-mb requires an integer}"; shift 2 ;;
    --spl)             SPL="${2:?--spl requires a file}"; shift 2 ;;
    --uboot-itb)       UBOOT_ITB="${2:?--uboot-itb requires a file}"; shift 2 ;;
    --layout)          SPL_LAYOUT="${2:?--layout requires sdk or ubuntu}"; shift 2 ;;
    --kiosk)           KIOSK="yes"; shift ;;
    -h|--help)         usage; exit 0 ;;
    *)                 echo "monarchy-sd-image.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$OUTPUT" ]; then echo "monarchy-sd-image.sh: --output is required" >&2; usage >&2; exit 2; fi
if [ -n "$ROOTFS" ] && [ "$MINIMAL_ROOTFS" = "yes" ]; then echo "monarchy-sd-image.sh: specify either --rootfs or --minimal-rootfs, not both" >&2; exit 2; fi
if [ -z "$ROOTFS" ] && [ "$MINIMAL_ROOTFS" != "yes" ]; then echo "monarchy-sd-image.sh: specify --rootfs <dir> or --minimal-rootfs" >&2; exit 2; fi
if [ -n "$ROOTFS" ] && [ ! -d "$ROOTFS" ]; then echo "monarchy-sd-image.sh: rootfs directory not found: $ROOTFS" >&2; exit 1; fi
if [ -n "$KERNEL" ] && [ ! -f "$KERNEL" ]; then echo "monarchy-sd-image.sh: kernel file not found: $KERNEL" >&2; exit 1; fi
if [ -n "$DTB" ] && [ ! -f "$DTB" ]; then echo "monarchy-sd-image.sh: dtb file not found: $DTB" >&2; exit 1; fi
if [ -n "$DISPLAY_KERNEL" ] && [ ! -f "$DISPLAY_KERNEL" ]; then echo "monarchy-sd-image.sh: display kernel not found: $DISPLAY_KERNEL" >&2; exit 1; fi
if [ -n "$DISPLAY_DTB" ] && [ ! -f "$DISPLAY_DTB" ]; then echo "monarchy-sd-image.sh: display dtb not found: $DISPLAY_DTB" >&2; exit 1; fi
if [ -n "$MODULES_DIR" ] && [ ! -d "$MODULES_DIR" ]; then echo "monarchy-sd-image.sh: modules dir not found: $MODULES_DIR" >&2; exit 1; fi
if [ -n "$DISPLAY_MODULES_DIR" ] && [ ! -d "$DISPLAY_MODULES_DIR" ]; then echo "monarchy-sd-image.sh: display modules dir not found: $DISPLAY_MODULES_DIR" >&2; exit 1; fi
if [ ! -f "$EXTLINUX" ]; then echo "monarchy-sd-image.sh: extlinux.conf not found: $EXTLINUX" >&2; exit 1; fi
if { [ -n "$SPL" ] && [ -z "$UBOOT_ITB" ]; } || { [ -z "$SPL" ] && [ -n "$UBOOT_ITB" ]; }; then echo "monarchy-sd-image.sh: --spl and --uboot-itb must be passed together" >&2; exit 2; fi
if [ "$SPL_LAYOUT" != "sdk" ] && [ "$SPL_LAYOUT" != "ubuntu" ]; then echo "monarchy-sd-image.sh: --layout must be sdk or ubuntu (got: $SPL_LAYOUT)" >&2; exit 2; fi
if ! [[ "$SSH_USER" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; then echo "monarchy-sd-image.sh: invalid --ssh-user: $SSH_USER" >&2; exit 2; fi
if [ "$SSH_USER" = "root" ]; then echo "monarchy-sd-image.sh: --ssh-user must be a non-root user (root SSH login stays disabled)" >&2; exit 2; fi
if [ "$X11_SESSION" != "openbox" ] && [ "$X11_SESSION" != "dwm" ]; then echo "monarchy-sd-image.sh: --session must be openbox or dwm (got: $X11_SESSION)" >&2; exit 2; fi
for pdir in "${PACKAGE_DIRS[@]}"; do
  if [ ! -d "$pdir" ]; then echo "monarchy-sd-image.sh: --packages directory not found: $pdir" >&2; exit 1; fi
done

if [ -z "$BOOT_MB" ]; then
  if [ -n "$KERNEL" ] && [ -n "$DISPLAY_KERNEL" ]; then BOOT_MB=96; else BOOT_MB=32; fi
fi

for cmd in sfdisk mkfs.vfat mkfs.ext4 mmd mcopy dd truncate; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "monarchy-sd-image.sh: missing required tool: $cmd" >&2
    exit 1
  fi
done

hash_password() {
  local pw="$1"
  if command -v openssl >/dev/null 2>&1; then
    printf "%s" "$pw" | openssl passwd -6 -stdin
  elif command -v mkpasswd >/dev/null 2>&1; then
    printf "%s" "$pw" | mkpasswd -m sha-512 --stdin
  else
    echo "monarchy-sd-image.sh: need openssl or mkpasswd to hash --ssh-password" >&2
    exit 1
  fi
}

T0="$(date +%s)"
WORK="$(mktemp -d)"
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

build_minimal_rootfs() {
  local r="$1"
  mkdir -p \
    "$r/bin" "$r/sbin" "$r/usr/bin" "$r/usr/sbin" "$r/usr/share/monarchy" \
    "$r/lib/modules" "$r/etc/rc.d" "$r/etc/monarchy" "$r/etc/ssh/sshd_config.d" \
    "$r/etc/X11/xorg.conf.d" "$r/boot" "$r/dev" "$r/proc" "$r/sys" \
    "$r/run" "$r/tmp" "$r/root" "$r/home" "$r/var/empty" \
    "$r/var/lib/pkgtools/packages" "$r/var/lib/pkgtools/scripts" "$r/var/log"
  chmod 1777 "$r/tmp"
  chmod 0755 "$r/var/empty"

  echo "monarchy-riscv" > "$r/etc/HOSTNAME"
  cat > "$r/etc/monarchy-release" <<EOF
MonarchyOS riscv64 (Framework 13 / JH7110 minimal rootfs)
EOF

  cat > "$r/etc/nsswitch.conf" <<EOF
passwd: files
group:  files
shadow: files
hosts:  files dns
EOF
  cat > "$r/etc/protocols" <<'EOF'
# /etc/protocols -- Internet (IP) protocols (minimal IANA subset for nftables)
ip          0   IP          # internet protocol, pseudo protocol number
icmp        1   ICMP        # internet control message protocol
igmp        2   IGMP        # Internet Group Management
tcp         6   TCP         # transmission control protocol
udp        17   UDP         # user datagram protocol
ipv6       41   IPv6        # IPv6 encapsulation
gre        47   GRE         # Generic Routing Encapsulation
esp        50   IPSEC-ESP   # Encap Security Payload
ah         51   IPSEC-AH    # Authentication Header
ipv6-icmp  58   IPv6-ICMP icmpv6 # ICMP for IPv6
sctp      132   SCTP        # Stream Control Transmission Protocol
udplite   136   UDPLite     # UDP-Lite
EOF
  cat > "$r/etc/hosts" <<'EOF'
127.0.0.1   localhost monarchy-riscv
::1         localhost monarchy-riscv
EOF

  cat > "$r/etc/shells" <<EOF
/bin/sh
/bin/ash
EOF

  cat > "$r/etc/fstab" <<EOF
LABEL=MONARCHY_ROOT  /      ext4  defaults,noatime  1 1
LABEL=MONARCHY_BT    /boot  vfat  defaults,noatime  0 2
proc                 /proc  proc  defaults          0 0
sysfs                /sys   sysfs defaults          0 0
tmpfs                /run   tmpfs defaults,mode=0755 0 0
EOF

  cat > "$r/etc/inittab" <<'EOF'
::sysinit:/etc/rc.d/rc.S
::wait:/etc/rc.d/rc.M
ttyS0::respawn:/sbin/getty -L ttyS0 115200 vt100
tty1::respawn:/sbin/getty 38400 tty1
::ctrlaltdel:/sbin/reboot
::shutdown:/sbin/umount -a -r
EOF

  cat > "$r/usr/share/monarchy/udhcpc.script" <<'EOF'
#!/bin/sh
# BusyBox udhcpc hook for MonarchyOS riscv64
case "$1" in
  deconfig)
    ip addr flush dev "$interface" 2>/dev/null || ifconfig "$interface" 0.0.0.0 2>/dev/null || true
    ;;
  renew|bound)
    ip addr flush dev "$interface" 2>/dev/null || true
    ip addr add "${ip}/${mask:-24}" dev "$interface" 2>/dev/null || ifconfig "$interface" "$ip" netmask "${subnet:-255.255.255.0}" up 2>/dev/null || true
    if [ -n "${router:-}" ]; then
      ip route del default 2>/dev/null || true
      for gw in $router; do
        ip route add default via "$gw" dev "$interface" 2>/dev/null || route add default gw "$gw" dev "$interface" 2>/dev/null || true
        break
      done
    fi
    if [ -n "${dns:-}" ]; then
      : > /etc/resolv.conf
      for ns in $dns; do
        echo "nameserver $ns" >> /etc/resolv.conf
      done
    fi
    ;;
esac
EOF
  chmod 0755 "$r/usr/share/monarchy/udhcpc.script"

  cat > "$r/etc/rc.d/rc.S" <<'EOF'
#!/bin/sh
# /etc/rc.d/rc.S -- minimal MonarchyOS riscv64 system initialization
mount -t proc proc /proc 2>/dev/null || true
mount -t sysfs sysfs /sys 2>/dev/null || true
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mkdir -p /dev/pts /dev/shm /run /var/empty
mount -t devpts devpts /dev/pts 2>/dev/null || true
mount -t tmpfs -o mode=0755 tmpfs /run 2>/dev/null || true
mount -t tmpfs -o mode=1777 tmpfs /dev/shm 2>/dev/null || chmod 1777 /dev/shm 2>/dev/null || true
chmod 1777 /tmp 2>/dev/null || true
if [ -x /sbin/mdev ]; then
  /sbin/mdev -s 2>/dev/null || true
  # 6.18 has no CONFIG_UEVENT_HELPER (/proc/sys/kernel/hotplug absent), so use
  # mdev's netlink daemon for hotplug events (USB audio add/remove -> rc.audio).
  /sbin/mdev -d 2>/dev/null || true
fi
chmod 0666 /dev/null 2>/dev/null || true
if [ -x /etc/rc.d/rc.modules ]; then /etc/rc.d/rc.modules || true; fi
# Boot splash (shield on /dev/fb0); skips silently without a framebuffer.
if [ -x /etc/rc.d/rc.splash ]; then /etc/rc.d/rc.splash start || true; fi
mkdir -p /run/wrappers/bin
ln -sf /usr/bin/passwd /run/wrappers/bin/passwd
if [ -x /opt/monarchy/openssh/bin/unix_chkpwd ]; then
  chown 0:0 /opt/monarchy/openssh/bin/unix_chkpwd 2>/dev/null || true
  chmod 4755 /opt/monarchy/openssh/bin/unix_chkpwd 2>/dev/null || true
  ln -sf /opt/monarchy/openssh/bin/unix_chkpwd /run/wrappers/bin/unix_chkpwd
  ln -sf /opt/monarchy/openssh/bin/unix_chkpwd /usr/bin/unix_chkpwd
fi
if [ -x /opt/monarchy/shadow/bin/passwd ]; then
  chown 0:0 /opt/monarchy/shadow/bin/passwd 2>/dev/null || true
  chmod 4755 /opt/monarchy/shadow/bin/passwd 2>/dev/null || true
fi
# Normalize root ownership for files staged rootlessly via mkfs.ext4 -d
chown -R 0:0 /etc/ssh /etc/pam.d /etc/security /var/empty /etc/passwd /etc/group /etc/shadow 2>/dev/null || true
chown 0:0 /etc/doas.conf 2>/dev/null || true
chmod 0600 /etc/doas.conf 2>/dev/null || true
chmod 0640 /etc/shadow 2>/dev/null || true
chmod 0755 /var/empty /etc/ssh /etc/ssh/sshd_config.d 2>/dev/null || true
if [ -x /opt/monarchy/busybox/bin/busybox ]; then
  chown 0:0 /opt/monarchy/busybox/bin/busybox 2>/dev/null || true
  chmod 4755 /opt/monarchy/busybox/bin/busybox 2>/dev/null || true
fi
if [ -x /opt/monarchy/doas/bin/doas ]; then
  chown 0:0 /opt/monarchy/doas/bin/doas 2>/dev/null || true
  chmod 4755 /opt/monarchy/doas/bin/doas 2>/dev/null || true
fi
if [ -r /etc/monarchy/ssh-firstboot-user ]; then
  u="$(cat /etc/monarchy/ssh-firstboot-user)"
  if [ -d "/home/$u" ]; then chown -R 1000:1000 "/home/$u" 2>/dev/null || true; fi
fi
if [ -r /etc/HOSTNAME ]; then
  hostname "$(cat /etc/HOSTNAME)" 2>/dev/null || true
fi
if [ -x /etc/rc.d/rc.splash ]; then /etc/rc.d/rc.splash progress 20 || true; fi
echo "MonarchyOS riscv64: rc.S complete"
EOF
  chmod 0755 "$r/etc/rc.d/rc.S"

  cat > "$r/etc/rc.d/rc.M" <<'EOF'
#!/bin/sh
# /etc/rc.d/rc.M -- multi-user initialization
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/opt/monarchy/jack2/bin:/opt/monarchy/nftables/bin:/opt/monarchy/openssh/bin:/opt/monarchy/busybox/bin
if [ -x /etc/rc.d/rc.sysctl-monarchy ]; then /etc/rc.d/rc.sysctl-monarchy start || true; fi
_splash() { if [ -x /etc/rc.d/rc.splash ]; then /etc/rc.d/rc.splash "$@" || true; fi; }
if [ -x /etc/rc.d/rc.firewall ]; then /etc/rc.d/rc.firewall start || true; fi
_splash progress 40
if [ -x /etc/rc.d/rc.inet1 ]; then /etc/rc.d/rc.inet1 start || true; fi
_splash progress 55
if [ -x /etc/rc.d/rc.sshd ]; then /etc/rc.d/rc.sshd start || true; fi
_splash progress 70
if [ -x /etc/rc.d/rc.rtaudio ]; then /etc/rc.d/rc.rtaudio start || true; fi
_splash progress 80
if [ -x /etc/rc.d/rc.audio ]; then /etc/rc.d/rc.audio start || true; fi
if [ -x /etc/rc.d/rc.demod ]; then /etc/rc.d/rc.demod start || true; fi
_splash progress 95
if [ -x /etc/rc.d/rc.banner ]; then /etc/rc.d/rc.banner; fi
# End the splash after the banner has written /etc/issue, and before the
# getty/login shell, so the banner and prompt stay visible on the screen.
_splash stop
if [ -x /etc/rc.d/rc.local ]; then /etc/rc.d/rc.local; fi
EOF
  chmod 0755 "$r/etc/rc.d/rc.M"

  cat > "$r/etc/rc.d/rc.local" <<'EOF'
#!/bin/sh
# /etc/rc.d/rc.local -- local administrator startup commands
EOF
  chmod 0755 "$r/etc/rc.d/rc.local"

  for f in monarchy.conf firewall.conf demod.conf rtaudio.conf board.conf audio.conf branding.conf; do
    if [ -f "${REPO_ROOT}/etc/monarchy/${f}" ]; then
      cp "${REPO_ROOT}/etc/monarchy/${f}" "$r/etc/monarchy/${f}"
    fi
  done
  for rc in rc.inet1 rc.sysctl-monarchy rc.firewall rc.sshd rc.sshd-monarchy rc.rtaudio rc.audio rc.demod rc.banner rc.splash; do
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
  if [ -f "${REPO_ROOT}/etc/mdev.conf" ]; then
    cp "${REPO_ROOT}/etc/mdev.conf" "$r/etc/mdev.conf"
  fi
  if [ -f "${REPO_ROOT}/etc/sysctl.d/99-monarchy-security.conf" ]; then
    mkdir -p "$r/etc/sysctl.d"
    cp "${REPO_ROOT}/etc/sysctl.d/99-monarchy-security.conf" "$r/etc/sysctl.d/99-monarchy-security.conf"
  fi
  if [ -f "${REPO_ROOT}/scripts/monarchy-judge-lib.sh" ]; then
    mkdir -p "$r/usr/libexec/monarchy"
    cp "${REPO_ROOT}/scripts/monarchy-judge-lib.sh" "$r/usr/libexec/monarchy/judge-lib.sh"
    chmod 0755 "$r/usr/libexec/monarchy/judge-lib.sh"
  fi
  # Install build-time-judged shipped defaults for first-boot LKG fallback
  mkdir -p "$r/usr/share/monarchy/defaults" "$r/var/lib/monarchy/lkg"
  for _df in     "etc/monarchy/monarchy.conf:monarchy.conf"     "etc/monarchy/firewall.conf:firewall.conf"     "etc/monarchy/demod.conf:demod.conf"     "etc/monarchy/rtaudio.conf:rtaudio.conf"     "etc/monarchy/board.conf:board.conf"     "etc/monarchy/audio.conf:audio.conf"     "etc/monarchy/branding.conf:branding.conf"     "etc/sysctl.d/99-monarchy-security.conf:99-monarchy-security.conf"     "etc/ssh/sshd_config.d/99-monarchy.conf:99-monarchy.conf"     "etc/ssh/sshd_config.d/50-monarchy-firstboot.conf:50-monarchy-firstboot.conf"     "etc/security/limits.d/99-monarchy-audio.conf:99-monarchy-audio.conf"     "etc/doas.conf.example:doas.conf"; do
    _src="${REPO_ROOT}/${_df%%:*}"
    _dst="$r/usr/share/monarchy/defaults/${_df#*:}"
    if [ -f "$_src" ]; then cp "$_src" "$_dst"; fi
  done
  # Install static riscv64 Exsecutor config judges into /usr/bin
  for _jdir in     "${REPO_ROOT}/tools/monarchy-judges/build/riscv64"     "${REPO_ROOT}/tools/monarchy-confcheck/build/riscv64"     "${REPO_ROOT}/tools/monarchy-fwcheck/build/riscv64"; do
    if [ -d "$_jdir" ]; then
      for _jb in "$_jdir"/monarchy-*; do
        if [ -x "$_jb" ] && [ -f "$_jb" ]; then
          cp "$_jb" "$r/usr/bin/$(basename "$_jb")"
          chmod 0755 "$r/usr/bin/$(basename "$_jb")"
        fi
      done
    fi
  done
  if [ -f "${REPO_ROOT}/etc/security/limits.d/99-monarchy-audio.conf" ]; then
    mkdir -p "$r/etc/security/limits.d"
    cp "${REPO_ROOT}/etc/security/limits.d/99-monarchy-audio.conf" "$r/etc/security/limits.d/99-monarchy-audio.conf"
  fi
  if [ -f "${REPO_ROOT}/etc/X11/xorg.conf.d/10-monarchy-display.conf" ]; then
    cp "${REPO_ROOT}/etc/X11/xorg.conf.d/10-monarchy-display.conf" "$r/etc/X11/xorg.conf.d/10-monarchy-display.conf"
  fi
  if [ -f "${REPO_ROOT}/docs/HANDBOOK.md" ]; then
    cp "${REPO_ROOT}/docs/HANDBOOK.md" "$r/usr/share/monarchy/HANDBOOK.md"
  fi

  # --- Users, groups, and first-boot SSH profile -------------------------
  mkdir -p "$r/home/${SSH_USER}" "$r/home/${SSH_USER}/.ssh"
  chmod 0700 "$r/home/${SSH_USER}/.ssh"

  cat > "$r/etc/passwd" <<EOF
root:x:0:0:root:/root:/bin/sh
sshd:x:33:33:sshd privilege separation:/var/empty:/sbin/nologin
${SSH_USER}:x:1000:1000:Monarchy User:/home/${SSH_USER}:/bin/sh
EOF

  cat > "$r/etc/group" <<EOF
root:x:0:
wheel:x:10:${SSH_USER}
audio:x:17:${SSH_USER}
sshd:x:33:
${SSH_USER}:x:1000:
EOF

  if [ "$SSH_ENABLE" = "yes" ]; then
    if [ "$SSH_PASSWORD" = "monarchy" ] && [ "$SSH_PASSWORD_SET" = "no" ]; then
      echo "==================================================================" >&2
      echo "WARNING: Using PUBLIC default SSH password for user '${SSH_USER}'!" >&2
      echo "         Password is expired at first login (forced change), but" >&2
      echo "         pass --ssh-password <secret> for any networked board." >&2
      echo "==================================================================" >&2
    fi
    pw_hash="$(hash_password "$SSH_PASSWORD")"
    # Field 3 = 0 (lastchange=0) forces password change on first login.
    cat > "$r/etc/shadow" <<EOF
root:!:19000:0:99999:7:::
sshd:!:19000:0:99999:7:::
${SSH_USER}:${pw_hash}:0:0:99999:7:::
EOF
    chmod 0640 "$r/etc/shadow"
    echo "$SSH_USER" > "$r/etc/monarchy/ssh-firstboot-user"

    if [ -f "${REPO_ROOT}/etc/ssh/sshd_config.d/99-monarchy.conf" ]; then
      cp "${REPO_ROOT}/etc/ssh/sshd_config.d/99-monarchy.conf" "$r/etc/ssh/sshd_config.d/99-monarchy.conf"
    fi
    if [ -f "${REPO_ROOT}/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf" ]; then
      cp "${REPO_ROOT}/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf" "$r/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf"
    fi
    cat > "$r/etc/ssh/sshd_config" <<EOF
# /etc/ssh/sshd_config -- MonarchyOS riscv64 OpenSSH server configuration
# Include drop-ins FIRST so 50-monarchy-firstboot.conf and 99-monarchy.conf apply.
Include /etc/ssh/sshd_config.d/*.conf
Port 22
HostKey /etc/ssh/ssh_host_ed25519_key
HostKey /etc/ssh/ssh_host_rsa_key
UsePAM yes
Subsystem sftp /opt/monarchy/openssh/libexec/sftp-server
EOF

    mkdir -p "$r/etc/pam.d"
    cat > "$r/etc/pam.d/sshd" <<EOF
auth       required   /opt/monarchy/openssh/lib/security/pam_unix.so
account    required   /opt/monarchy/openssh/lib/security/pam_unix.so
password   required   /opt/monarchy/openssh/lib/security/pam_unix.so sha512
session    required   /opt/monarchy/openssh/lib/security/pam_unix.so
EOF
    cat > "$r/etc/pam.d/doas" <<EOF
auth       required   /opt/monarchy/openssh/lib/security/pam_unix.so
account    required   /opt/monarchy/openssh/lib/security/pam_unix.so
password   required   /opt/monarchy/openssh/lib/security/pam_unix.so sha512
session    required   /opt/monarchy/openssh/lib/security/pam_unix.so
EOF

    # Allow TCP 22 in Monarchy nftables firewall for the first-boot SSH profile
    if [ -f "$r/etc/monarchy/firewall.conf" ]; then
      sed -i 's/^ALLOW_TCP_PORTS=".*"$/ALLOW_TCP_PORTS="22"/' "$r/etc/monarchy/firewall.conf"
    fi
  else
    cat > "$r/etc/shadow" <<EOF
root:!:19000:0:99999:7:::
sshd:!:19000:0:99999:7:::
${SSH_USER}:!:19000:0:99999:7:::
EOF
    chmod 0640 "$r/etc/shadow"
    rm -f "$r/etc/rc.d/rc.sshd"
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

apply_safe_doinst() {
  local r="$1" doinst="$2" pkgbase="$3"
  local line dir link target skipped=0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ""|"#"*) continue ;; esac
    if [[ "$line" =~ ^\([[:space:]]*cd[[:space:]]+([^[:space:];]+)[[:space:]]*\;[[:space:]]*rm[[:space:]]+-rf[[:space:]]+([^[:space:];]+)[[:space:]]*\;[[:space:]]*ln[[:space:]]+-sf[[:space:]]+([^[:space:];]+)[[:space:]]+([^[:space:];\)]+)[[:space:]]*\)$ ]]; then
      dir="${BASH_REMATCH[1]}"
      link="${BASH_REMATCH[2]}"
      target="${BASH_REMATCH[3]}"
      case "$dir" in /*|..|../*|*/..|*/../*) skipped=$((skipped + 1)); continue ;; esac
      case "$link" in /*|..|../*|*/..|*/../*|*/*) skipped=$((skipped + 1)); continue ;; esac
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
    while IFS= read -r -d "" pkg; do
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
          grep -v "^#" "${meta_dir}/install/slack-desc" | grep -v "^[[:space:]]*|-----handy-ruler" | sed "/^$/d"
        fi
        echo "FILE LIST:"
        tar -tJf "$pkg" | sed "s|^\./||" | grep -v "^$" | grep -v "^install/"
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

install_modules_tree() {
  local r="$1" src="$2"
  if [ -d "${src}/lib/modules" ]; then
    mkdir -p "$r/lib/modules"
    cp -a "${src}/lib/modules/." "$r/lib/modules/"
  else
    mkdir -p "$r/lib/modules"
    cp -a "${src}/." "$r/lib/modules/"
  fi
}

if [ "$MINIMAL_ROOTFS" = "yes" ]; then
  ROOTFS="${WORK}/rootfs"
  build_minimal_rootfs "$ROOTFS"
else
  # Always stage a copy: the builder adds files (e.g. GPG-KEY) to the rootfs.
  STAGED_ROOTFS="${WORK}/rootfs"
  mkdir -p "$STAGED_ROOTFS"
  cp -a "${ROOTFS}/." "$STAGED_ROOTFS/"
  ROOTFS="$STAGED_ROOTFS"
fi

if [ "${#PACKAGE_DIRS[@]}" -gt 0 ]; then
  install_txz_packages "$ROOTFS"
fi

# Package payloads may carry /etc/inittab; the image builder owns the final
# boot table so a package cannot silently replace getty/login with a root shell.
if [ -d "${ROOTFS}/etc" ]; then
  TTY1_RUN="/sbin/getty 38400 tty1"
  if [ "$KIOSK" = "yes" ]; then TTY1_RUN="/usr/bin/kiosk-start"; fi
  {
    echo '::sysinit:/etc/rc.d/rc.S'
    echo '::wait:/etc/rc.d/rc.M'
    echo 'ttyS0::respawn:/sbin/getty -L ttyS0 115200 vt100'
    echo "tty1::respawn:${TTY1_RUN}"
    echo '::ctrlaltdel:/sbin/reboot'
    echo '::shutdown:/sbin/umount -a -r'
  } > "${ROOTFS}/etc/inittab"
fi
# Install the kiosk launcher whenever the rootfs has the kiosk flavor.
if [ "$KIOSK" = "yes" ] && [ -f "${REPO_ROOT}/scripts/kiosk-start" ]; then
  mkdir -p "${ROOTFS}/usr/bin"
  cp "${REPO_ROOT}/scripts/kiosk-start" "${ROOTFS}/usr/bin/kiosk-start"
  chmod 0755 "${ROOTFS}/usr/bin/kiosk-start"
fi

# Normalize modes for auth/config files staged rootlessly. Ownership is
# finalized at boot by rc.S because mkfs.ext4 -d runs unprivileged here.
chmod 0640 "${ROOTFS}/etc/shadow" 2>/dev/null || true
chmod 0755 "${ROOTFS}/var/empty" "${ROOTFS}/etc/ssh" "${ROOTFS}/etc/ssh/sshd_config.d" 2>/dev/null || true
if [ -f "${ROOTFS}/usr/share/monarchy/defaults/doas.conf" ]; then
  cp "${ROOTFS}/usr/share/monarchy/defaults/doas.conf" "${ROOTFS}/etc/doas.conf"
  chmod 0600 "${ROOTFS}/etc/doas.conf"
fi
if [ -f "${ROOTFS}/etc/doas.conf.example" ]; then
  chmod 0600 "${ROOTFS}/etc/doas.conf.example" 2>/dev/null || true
fi
if [ -f "${ROOTFS}/etc/pam.d/sshd" ] && [ ! -f "${ROOTFS}/etc/pam.d/doas" ]; then
  cp "${ROOTFS}/etc/pam.d/sshd" "${ROOTFS}/etc/pam.d/doas"
  chmod 0644 "${ROOTFS}/etc/pam.d/doas"
fi
# shadow's passwd uses the "passwd" PAM service; keep it aligned with sshd's
# pam_unix stack so first-login password changes produce SHA-512 hashes.
if [ -f "${ROOTFS}/etc/pam.d/sshd" ]; then
  cp "${ROOTFS}/etc/pam.d/sshd" "${ROOTFS}/etc/pam.d/passwd"
  chmod 0644 "${ROOTFS}/etc/pam.d/passwd"
fi
# Setuid shadow binaries ignore RUNPATH and search the loader's built-in
# trusted prefix (/opt/monarchy/openssh/lib), so expose shadow's private
# shared libraries there too.
if [ -d "${ROOTFS}/opt/monarchy/shadow/lib" ] && [ -d "${ROOTFS}/opt/monarchy/openssh/lib" ]; then
  for _f in "${ROOTFS}/opt/monarchy/shadow/lib"/*; do
    [ -e "$_f" ] || continue
    [ -d "$_f" ] && continue
    _bn="$(basename "$_f")"
    case "$_bn" in *.so|*.so.*) ;; *) continue ;; esac
    if [ ! -e "${ROOTFS}/opt/monarchy/openssh/lib/${_bn}" ] && [ ! -L "${ROOTFS}/opt/monarchy/openssh/lib/${_bn}" ]; then
      cp -a "$_f" "${ROOTFS}/opt/monarchy/openssh/lib/${_bn}"
    fi
  done
fi
# shadow ships login.defs under its prefix; install it at /etc.
if [ -f "${ROOTFS}/opt/monarchy/shadow/etc/login.defs" ]; then
  cp "${ROOTFS}/opt/monarchy/shadow/etc/login.defs" "${ROOTFS}/etc/login.defs"
  chmod 0644 "${ROOTFS}/etc/login.defs"
fi
# Password changes must use SHA-512 (libxcrypt/pam_unix cannot verify DES hashes).
if [ -f "${ROOTFS}/etc/login.defs" ]; then
  if grep -qE '^ENCRYPT_METHOD' "${ROOTFS}/etc/login.defs"; then
    sed -i 's/^ENCRYPT_METHOD.*/ENCRYPT_METHOD SHA512/' "${ROOTFS}/etc/login.defs"
  else
    printf '\nENCRYPT_METHOD SHA512\n' >> "${ROOTFS}/etc/login.defs"
  fi
fi
# In --rootfs mode the SSH account is owned by the caller's rootfs, but when
# --ssh-password is given explicitly we still apply it (expired at first login,
# SHA-512) so image builds from a prepared rootfs match --minimal-rootfs output.
if [ "$MINIMAL_ROOTFS" != "yes" ] && [ "$SSH_ENABLE" = "yes" ] && [ "$SSH_PASSWORD_SET" = "yes" ]; then
  _pw_hash="$(hash_password "$SSH_PASSWORD")"
  if [ -r "${ROOTFS}/etc/shadow" ] && awk -F: '$1=="monarch"{found=1} END{exit !found}' "${ROOTFS}/etc/shadow"; then
    _new_shadow="$(awk -F: -v h="$_pw_hash" 'BEGIN{OFS=":"} $1=="monarch"{$2=h; $3=0} {print}' "${ROOTFS}/etc/shadow")"
    printf '%s\n' "$_new_shadow" > "${ROOTFS}/etc/shadow"
    chmod 0640 "${ROOTFS}/etc/shadow"
  fi
fi
# Assert the shipped monarch password is SHA-512 so PAM can always verify it.
if [ -r "${ROOTFS}/etc/shadow" ]; then
  _mh="$(awk -F: '$1=="monarch"{print $2; exit}' "${ROOTFS}/etc/shadow")"
  # shellcheck disable=SC2016 # literal case glob, not expansion
  case "$_mh" in
    '$6$'*) ;;
    *) echo "monarchy-sd-image.sh: ERROR: monarch shadow hash is not SHA-512 (ENCRYPT_METHOD/passwd fix required)" >&2; exit 1 ;;
  esac
fi

# Mark PAM/doas/shadow helpers executable; rc.S applies root ownership/setuid at boot.
for _p in "${ROOTFS}/opt/monarchy/openssh/bin/unix_chkpwd" "${ROOTFS}/opt/monarchy/openssh/bin/pam_timestamp_check" "${ROOTFS}/opt/monarchy/doas/bin/doas" "${ROOTFS}/opt/monarchy/shadow/bin/passwd" "${ROOTFS}/opt/monarchy/shadow/bin/chpasswd"; do
  if [ -f "$_p" ]; then
    chmod 0755 "$_p" 2>/dev/null || true
  fi
done
# Route passwd/chpasswd to shadow so first-login password changes honor PAM/SHA-512
# instead of BusyBox passwd's DES crypt default.
if [ -x "${ROOTFS}/opt/monarchy/shadow/bin/passwd" ]; then
  mkdir -p "${ROOTFS}/usr/bin" "${ROOTFS}/bin"
  ln -sf ../../opt/monarchy/shadow/bin/passwd "${ROOTFS}/usr/bin/passwd"
  ln -sf ../opt/monarchy/shadow/bin/passwd "${ROOTFS}/bin/passwd"
fi
if [ -x "${ROOTFS}/opt/monarchy/shadow/bin/chpasswd" ]; then
  mkdir -p "${ROOTFS}/usr/bin" "${ROOTFS}/bin"
  ln -sf ../../opt/monarchy/shadow/bin/chpasswd "${ROOTFS}/usr/bin/chpasswd"
  ln -sf ../opt/monarchy/shadow/bin/chpasswd "${ROOTFS}/bin/chpasswd"
fi

# Ensure standard BusyBox init/sh/getty/passwd paths when BusyBox .txz is installed
if [ -x "${ROOTFS}/opt/monarchy/busybox/bin/busybox" ]; then
  for applet in sh ash; do
    [ -e "${ROOTFS}/bin/${applet}" ] || ln -sf /opt/monarchy/busybox/bin/busybox "${ROOTFS}/bin/${applet}"
  done
  for applet in init getty reboot poweroff halt umount mount udhcpc udhcpd ip ifconfig route mdev modprobe insmod rmmod lsmod depmod; do
    [ -e "${ROOTFS}/sbin/${applet}" ] || ln -sf /opt/monarchy/busybox/bin/busybox "${ROOTFS}/sbin/${applet}"
  done
  for applet in passwd chpasswd id env awk sed grep cat ls uname hostname chmod chown mkdir rm cp mv tar ps kill killall sleep tr cut head tail find; do
    [ -e "${ROOTFS}/usr/bin/${applet}" ] || ln -sf /opt/monarchy/busybox/bin/busybox "${ROOTFS}/usr/bin/${applet}"
    [ -e "${ROOTFS}/bin/${applet}" ] || ln -sf /opt/monarchy/busybox/bin/busybox "${ROOTFS}/bin/${applet}"
  done
  # Applets used by the boot splash (/etc/rc.d/rc.splash).
  for applet in fbsplash timeout setsid mkfifo; do
    [ -e "${ROOTFS}/usr/bin/${applet}" ] || ln -sf /opt/monarchy/busybox/bin/busybox "${ROOTFS}/usr/bin/${applet}"
  done
  [ -e "${ROOTFS}/sbin/nologin" ] || ln -sf /bin/false "${ROOTFS}/sbin/nologin"
  [ -e "${ROOTFS}/bin/false" ] || ln -sf /opt/monarchy/busybox/bin/busybox "${ROOTFS}/bin/false"
fi

# Optionally load peripheral modules that are modules in the RT kernel
# (USB-Ethernet, USB audio, UDL). Fail-open so a missing module never blocks
# boot-to-SSH.
if [ -d "${ROOTFS}/etc/rc.d" ]; then
  if [ ! -f "${ROOTFS}/etc/rc.d/rc.modules" ]; then
    {
      echo '#!/bin/sh'
      echo '# /etc/rc.d/rc.modules -- load optional peripheral modules (fail-open)'
      echo 'for mod in r8152 ax88179_178a cdc_ether cdc_ncm cdc_subset usbnet snd-usb-audio udl libcomposite; do'
      echo '  [ -x /sbin/modprobe ] || break'
      # shellcheck disable=SC2016 # literal text written into rc.modules
      echo '  /sbin/modprobe "$mod" 2>/dev/null || true'
      echo 'done'
      echo 'exit 0'
    } > "${ROOTFS}/etc/rc.d/rc.modules"
  fi
  chmod 0755 "${ROOTFS}/etc/rc.d/rc.modules"
fi
if [ -f "${ROOTFS}/etc/rc.d/rc.S" ]; then
  python3 - "${ROOTFS}/etc/rc.d/rc.S" <<'PYDEVNULL'
import re, sys
p=sys.argv[1]
s=open(p).read()
# Move the /dev/null chmod after mdev (mdev -s resets the devtmpfs node mode)
# and use mdev's netlink daemon for hotplug (6.18 has no UEVENT_HELPER).
lines=s.splitlines(True)
lines=[l for l in lines if 'chmod 0666 /dev/null' not in l]
out=[]
done=False
for l in lines:
    out.append(l)
    if not done and '/sbin/mdev -s' in l:
        out.append('chmod 0666 /dev/null 2>/dev/null || true\n')
        done=True
if not done:
    out.insert(1 if out and out[0].startswith('#!') else 0,
               'chmod 0666 /dev/null 2>/dev/null || true\n')
if 'mdev -d' not in ''.join(out):
    for i,l in enumerate(out):
        if '/sbin/mdev -s' in l:
            indent=l[:len(l)-len(l.lstrip())]
            out.insert(i+1, indent+'/sbin/mdev -d 2>/dev/null || true\n')
            break
open(p,'w').write(''.join(out))
PYDEVNULL
fi
if [ -f "${ROOTFS}/etc/rc.d/rc.S" ] && ! grep -q 'rc[.]modules' "${ROOTFS}/etc/rc.d/rc.S"; then
  python3 - "${ROOTFS}/etc/rc.d/rc.S" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
line = 'if [ -x /etc/rc.d/rc.modules ]; then /etc/rc.d/rc.modules || true; fi\n'
needle = 'if [ -x /sbin/mdev ]; then'
i = s.find(needle)
if i >= 0:
    s = s[:i] + line + s[i:]
else:
    lines = s.splitlines(True)
    lines.insert(1 if lines and lines[0].startswith('#!') else 0, line)
    s = ''.join(lines)
open(p, 'w').write(s)
PYEOF
fi

# Boot splash image and fbsplash layout (shield logo on a dark field).
if [ -f "${REPO_ROOT}/artwork/splash/monarchyos-splash.ppm.gz" ]; then
  mkdir -p "${ROOTFS}/usr/share/monarchy/splash"
  cp "${REPO_ROOT}/artwork/splash/monarchyos-splash.ppm.gz" "${ROOTFS}/usr/share/monarchy/splash/monarchyos-splash.ppm.gz"
  for _sp in "${REPO_ROOT}"/artwork/splash/monarchyos-splash-*x*.ppm.gz; do
    [ -f "$_sp" ] && cp "$_sp" "${ROOTFS}/usr/share/monarchy/splash/$(basename "$_sp")"
  done
  cp "${REPO_ROOT}/artwork/splash/fbsplash.cfg" "${ROOTFS}/usr/share/monarchy/splash/fbsplash.cfg"
  chmod 0644 "${ROOTFS}/usr/share/monarchy/splash/monarchyos-splash.ppm.gz" "${ROOTFS}/usr/share/monarchy/splash/fbsplash.cfg"
fi

# MonarchyOS shield logo and hicolor icon theme.
if [ -d "${REPO_ROOT}/artwork/icons/hicolor" ]; then
  mkdir -p "${ROOTFS}/usr/share/icons/hicolor" "${ROOTFS}/usr/share/monarchy/icons"
  cp -a "${REPO_ROOT}/artwork/icons/hicolor/." "${ROOTFS}/usr/share/icons/hicolor/"
  for _ic in "${REPO_ROOT}"/artwork/icons/monarchyos*.svg; do
    [ -f "$_ic" ] && cp "$_ic" "${ROOTFS}/usr/share/monarchy/icons/$(basename "$_ic")"
  done
  chmod -R a+rX "${ROOTFS}/usr/share/icons/hicolor" "${ROOTFS}/usr/share/monarchy/icons"
fi


# X11 session files (/etc/X11/xinit/xinitrc.monarchy-{openbox,dwm} and default session).
if [ -f "${REPO_ROOT}/desktop/skel/.xinitrc" ] || [ -f "${REPO_ROOT}/desktop/dwm/xinitrc.monarchy-dwm" ]; then
  mkdir -p "${ROOTFS}/etc/X11/xinit" "${ROOTFS}/etc/monarchy" "${ROOTFS}/etc/skel"
  if [ -f "${REPO_ROOT}/desktop/skel/.xinitrc" ]; then
    cp "${REPO_ROOT}/desktop/skel/.xinitrc" "${ROOTFS}/etc/X11/xinit/xinitrc.monarchy-openbox"
    chmod 0755 "${ROOTFS}/etc/X11/xinit/xinitrc.monarchy-openbox"
  fi
  if [ -f "${REPO_ROOT}/desktop/dwm/xinitrc.monarchy-dwm" ]; then
    cp "${REPO_ROOT}/desktop/dwm/xinitrc.monarchy-dwm" "${ROOTFS}/etc/X11/xinit/xinitrc.monarchy-dwm"
    chmod 0755 "${ROOTFS}/etc/X11/xinit/xinitrc.monarchy-dwm"
  fi
  if [ -f "${REPO_ROOT}/desktop/skel/.Xresources" ]; then
    cp "${REPO_ROOT}/desktop/skel/.Xresources" "${ROOTFS}/etc/skel/.Xresources"
    chmod 0644 "${ROOTFS}/etc/skel/.Xresources"
    if [ -d "${ROOTFS}/home/${SSH_USER}" ]; then
      cp "${REPO_ROOT}/desktop/skel/.Xresources" "${ROOTFS}/home/${SSH_USER}/.Xresources"
      chmod 0644 "${ROOTFS}/home/${SSH_USER}/.Xresources"
    fi
  fi
  printf '%s\n' "$X11_SESSION" > "${ROOTFS}/etc/monarchy/session"
  chmod 0644 "${ROOTFS}/etc/monarchy/session"
  ln -sf "xinitrc.monarchy-${X11_SESSION}" "${ROOTFS}/etc/X11/xinit/xinitrc"
  if [ -f "${ROOTFS}/etc/X11/xinit/xinitrc.monarchy-${X11_SESSION}" ]; then
    cp "${ROOTFS}/etc/X11/xinit/xinitrc.monarchy-${X11_SESSION}" "${ROOTFS}/etc/skel/.xinitrc"
    chmod 0755 "${ROOTFS}/etc/skel/.xinitrc"
    if [ -d "${ROOTFS}/home/${SSH_USER}" ]; then
      cp "${ROOTFS}/etc/X11/xinit/xinitrc.monarchy-${X11_SESSION}" "${ROOTFS}/home/${SSH_USER}/.xinitrc"
      chmod 0755 "${ROOTFS}/home/${SSH_USER}/.xinitrc"
    fi
  fi
fi

# Branding and customization data: motto ledger, feast-day helper, themes,
# dwm config.h, and the monarchy CLI.
if [ -f "${REPO_ROOT}/share/monarchy/mottoes.txt" ]; then
  mkdir -p "${ROOTFS}/usr/share/monarchy"
  cp "${REPO_ROOT}/share/monarchy/mottoes.txt" "${ROOTFS}/usr/share/monarchy/mottoes.txt"
  chmod 0644 "${ROOTFS}/usr/share/monarchy/mottoes.txt"
fi

# Load-bearing cornerstone: the canonical "Ave Christus Rex" inscription and
# the POSIX checker sourced by rc scripts, the CLI, and the X11 sessions.
if [ -f "${REPO_ROOT}/share/monarchy/cornerstone" ]; then
  mkdir -p "${ROOTFS}/usr/share/monarchy"
  cp "${REPO_ROOT}/share/monarchy/cornerstone" "${ROOTFS}/usr/share/monarchy/cornerstone"
  chmod 0644 "${ROOTFS}/usr/share/monarchy/cornerstone"
fi
if [ -f "${REPO_ROOT}/scripts/monarchy-cornerstone.sh" ]; then
  mkdir -p "${ROOTFS}/usr/lib/monarchy"
  cp "${REPO_ROOT}/scripts/monarchy-cornerstone.sh" "${ROOTFS}/usr/lib/monarchy/cornerstone.sh"
  chmod 0755 "${ROOTFS}/usr/lib/monarchy/cornerstone.sh"
fi
if [ -f "${REPO_ROOT}/scripts/monarchy-feast" ]; then
  mkdir -p "${ROOTFS}/usr/bin"
  cp "${REPO_ROOT}/scripts/monarchy-feast" "${ROOTFS}/usr/bin/monarchy-feast"
  chmod 0755 "${ROOTFS}/usr/bin/monarchy-feast"
fi
if [ -f "${REPO_ROOT}/scripts/monarchy" ]; then
  mkdir -p "${ROOTFS}/usr/bin"
  cp "${REPO_ROOT}/scripts/monarchy" "${ROOTFS}/usr/bin/monarchy"
  chmod 0755 "${ROOTFS}/usr/bin/monarchy"
fi
if [ -d "${REPO_ROOT}/desktop/themes" ]; then
  mkdir -p "${ROOTFS}/usr/share/monarchy/themes"
  for _th in "${REPO_ROOT}"/desktop/themes/*.theme; do
    [ -f "$_th" ] && cp "$_th" "${ROOTFS}/usr/share/monarchy/themes/$(basename "$_th")"
  done
  chmod 0644 "${ROOTFS}"/usr/share/monarchy/themes/*.theme 2>/dev/null || true
fi
if [ -f "${REPO_ROOT}/slackbuilds/monarchy-dwm/config.h" ]; then
  mkdir -p "${ROOTFS}/usr/share/monarchy/dwm"
  cp "${REPO_ROOT}/slackbuilds/monarchy-dwm/config.h" "${ROOTFS}/usr/share/monarchy/dwm/config.h"
  chmod 0644 "${ROOTFS}/usr/share/monarchy/dwm/config.h"
fi

# MonarchyOS release signing public key, for verifying releases and packages.
if [ -f "${REPO_ROOT}/GPG-KEY" ]; then
  mkdir -p "${ROOTFS}/usr/share/monarchy"
  cp "${REPO_ROOT}/GPG-KEY" "${ROOTFS}/usr/share/monarchy/GPG-KEY"
  chmod 0644 "${ROOTFS}/usr/share/monarchy/GPG-KEY"
fi

if [ -n "$MODULES_DIR" ]; then install_modules_tree "$ROOTFS" "$MODULES_DIR"; fi
if [ -n "$DISPLAY_MODULES_DIR" ]; then install_modules_tree "$ROOTFS" "$DISPLAY_MODULES_DIR"; fi

# --- Build FAT32 boot partition image (rootless via mkfs.vfat + mtools) ---
EXTLINUX_STAGED="${WORK}/extlinux.conf"
cp "$EXTLINUX" "$EXTLINUX_STAGED"
# A bare kernel (booti, no initramfs) cannot resolve root=LABEL=; stamp the
# deterministic GPT root PARTUUID instead so early root mounting works.
sed -i -e "s|root=LABEL=MONARCHY_ROOT|root=PARTUUID=${ROOT_PARTUUID}|g" \
       -e "s|root=PARTUUID=[0-9A-Fa-f-]*|root=PARTUUID=${ROOT_PARTUUID}|g" "$EXTLINUX_STAGED"

# Judge extlinux.conf kernel command lines before writing boot partition (fail closed)
CMDLINE_JUDGE="${MONARCHY_CMDLINE_JUDGE:-}"
if [ -z "$CMDLINE_JUDGE" ]; then
  if [ -x "${REPO_ROOT}/tools/monarchy-judges/build/monarchy-cmdlinecheck" ]; then
    CMDLINE_JUDGE="${REPO_ROOT}/tools/monarchy-judges/build/monarchy-cmdlinecheck"
  elif command -v monarchy-cmdlinecheck >/dev/null 2>&1; then
    CMDLINE_JUDGE="$(command -v monarchy-cmdlinecheck)"
  fi
fi
if [ -z "$CMDLINE_JUDGE" ] || [ ! -x "$CMDLINE_JUDGE" ]; then
  echo "monarchy-sd-image.sh: REFUSED: mandatory judge 'monarchy-cmdlinecheck' not found (build tools/monarchy-judges first)" >&2
  exit 1
fi
if ! "$CMDLINE_JUDGE" < "$EXTLINUX_STAGED"; then
  echo "monarchy-sd-image.sh: REFUSED: extlinux.conf rejected by monarchy-cmdlinecheck" >&2
  exit 1
fi

BOOT_IMG="${WORK}/boot.vfat"
truncate -s "${BOOT_MB}M" "$BOOT_IMG"
mkfs.vfat -F 32 -n "MONARCHY_BT" "$BOOT_IMG" >/dev/null
mmd -i "$BOOT_IMG" ::/extlinux ::/dtbs ::/dtbs/starfive
mcopy -i "$BOOT_IMG" "$EXTLINUX_STAGED" ::/extlinux/extlinux.conf
if [ -n "$KERNEL" ]; then mcopy -i "$BOOT_IMG" "$KERNEL" ::/Image; fi
if [ -n "$DTB" ]; then mcopy -i "$BOOT_IMG" "$DTB" "::/dtbs/starfive/$(basename "$DTB")"; fi
if [ -n "$DISPLAY_KERNEL" ]; then mcopy -i "$BOOT_IMG" "$DISPLAY_KERNEL" ::/Image-display; fi
if [ -n "$DISPLAY_DTB" ]; then mcopy -i "$BOOT_IMG" "$DISPLAY_DTB" ::/dtbs/starfive/jh7110-deepcomputing-fml13v01-display.dtb; fi

# --- Build ext4 root partition image (rootless via mkfs.ext4 -d) ----------
ROOT_IMG="${WORK}/root.ext4"
truncate -s "${ROOT_MB}M" "$ROOT_IMG"
mkfs.ext4 -q -F -L "MONARCHY_ROOT" -d "$ROOTFS" "$ROOT_IMG"

# --- Assemble GPT disk image ----------------------------------------------
SECTOR_PER_MB=2048
BOOT_SECTORS=$((BOOT_MB * SECTOR_PER_MB))
ROOT_SECTORS=$((ROOT_MB * SECTOR_PER_MB))

if [ -n "$SPL" ]; then
  if [ "$SPL_LAYOUT" = "ubuntu" ]; then
    # DeepComputing Debian/Ubuntu SD layout proven to boot on FML13V01:
    # loader1 (SPL) @1MiB, loader2 (U-Boot FIT) @2MiB/16MiB, boot FAT @18MiB.
    SPL_START=$((1 * SECTOR_PER_MB))
    SPL_SECTORS=$((1 * SECTOR_PER_MB))
    ITB_START=$((2 * SECTOR_PER_MB))
    ITB_SECTORS=$((16 * SECTOR_PER_MB))
    BOOT_START=$((ITB_START + ITB_SECTORS))
  else
    # Vendor fml13v01 SDK layout: SPL @2MiB, U-Boot FIT @4MiB/4MiB, boot @8MiB.
    SPL_START=$((2 * SECTOR_PER_MB))
    SPL_SECTORS=$((2 * SECTOR_PER_MB))
    ITB_START=$((4 * SECTOR_PER_MB))
    ITB_SECTORS=$((4 * SECTOR_PER_MB))
    BOOT_START=$((8 * SECTOR_PER_MB))
  fi
  ROOT_START=$((BOOT_START + BOOT_SECTORS))
  TOTAL_MB=$((BOOT_START / SECTOR_PER_MB + BOOT_MB + ROOT_MB + 2))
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
start=${ITB_START}, size=${ITB_SECTORS}, type=5B193300-FC78-40CD-8002-E86C45580B47, name="uboot"
start=${BOOT_START}, size=${BOOT_SECTORS}, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="boot", attrs=LegacyBIOSBootable
start=${ROOT_START}, size=${ROOT_SECTORS}, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="root", uuid=${ROOT_PARTUUID}
EOF
  dd if="$SPL"       of="$OUTPUT" bs=512 seek="$SPL_START"  conv=notrunc status=none
  dd if="$UBOOT_ITB" of="$OUTPUT" bs=512 seek="$ITB_START"  conv=notrunc status=none
else
  sfdisk -q "$OUTPUT" <<EOF
label: gpt
unit: sectors
start=${BOOT_START}, size=${BOOT_SECTORS}, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="boot", attrs=LegacyBIOSBootable
start=${ROOT_START}, size=${ROOT_SECTORS}, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="root", uuid=${ROOT_PARTUUID}
EOF
fi

dd if="$BOOT_IMG" of="$OUTPUT" bs=512 seek="$BOOT_START" conv=notrunc status=none
dd if="$ROOT_IMG" of="$OUTPUT" bs=512 seek="$ROOT_START" conv=notrunc status=none

if [ -n "$SPL" ] && [ "$SPL_LAYOUT" = "sdk" ]; then
  # StarFive spl_tool -i equivalent: backup-SPL offset 0x200000 at byte 0x04
  # and deliberate bad-CRC marker 0x5A5A5A5A at byte 0x290, so the boot ROM
  # retries the backup SPL path when booting from SD/eMMC.
  printf '\000\000\040\000' | dd of="$OUTPUT" bs=1 seek=4 conv=notrunc status=none
  printf '\132\132\132\132' | dd of="$OUTPUT" bs=1 seek=656 conv=notrunc status=none
fi

T1="$(date +%s)"
ELAPSED=$((T1 - T0))
BYTES="$(wc -c < "$OUTPUT")"
MIB=$((BYTES / 1048576))
echo "Built SD image: ${OUTPUT}"
echo "  Size:       ${MIB} MiB (${BYTES} bytes)"
EXTRA_PARTS=""
if [ -n "$SPL" ]; then EXTRA_PARTS=", +SPL/uboot"; fi
echo "  Partitions: boot=${BOOT_MB} MiB (FAT32), root=${ROOT_MB} MiB (ext4)${EXTRA_PARTS}"
if [ -n "$DISPLAY_KERNEL" ]; then echo "  Kernels:    /Image (6.18.71 PREEMPT_RT + Display, default) + /Image-display (6.6.20 fallback)"; fi
if [ "$SSH_ENABLE" = "yes" ] && [ "$MINIMAL_ROOTFS" = "yes" ]; then echo "  SSH:        user=${SSH_USER} (SHA-512 hashed, expired on 1st login, root SSH off)"; fi
echo "  Build time: ${ELAPSED}s"
