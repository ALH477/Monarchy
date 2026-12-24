#!/usr/bin/env bash
# monarchy-vm.sh -- plain QEMU/KVM test harness for Monarchy.
#
# Wraps qemu-system-x86_64 and qemu-img directly. No libvirt, no Vagrant.
#
# Usage: monarchy-vm.sh COMMAND [OPTIONS]
#
# Commands:
#   create-disk [--size SIZE] [--force]
#                            Create the qcow2 disk (default 20G). Refuses to
#                            overwrite an existing disk unless --force.
#   install --iso FILE [--headless] [--uefi]
#                            Boot the Slackware installer ISO with the disk.
#   boot [--headless] [--uefi]
#                            Boot the installed system from the disk.
#   sync-repo                Copy this repository into the VM at $MONARCHY_VM_REMOTE_DIR
#                            over SSH (rsync, or tar over ssh if rsync is absent).
#   smoke-test               Run the Monarchy verification suite inside the VM
#                            over SSH. Applies the baseline only to a staging
#                            directory (/tmp/monarchy-verify), not to the live
#                            VM root.
#   status                   Show disk, firmware, port and dependency state.
#   help                     Show this help.
#
# Options:
#   --size SIZE   Disk size for create-disk (e.g. 20G, 512M). Default 20G.
#   --force       Allow create-disk to replace an existing disk.
#   --iso FILE    Slackware installation ISO (install only).
#   --headless    No graphical window; VM console on this terminal (serial).
#   --uefi        Boot with UEFI firmware (OVMF) instead of SeaBIOS.
#   --dry-run     Print the QEMU command instead of running it (install, boot).
#
# Environment (defaults):
#   MONARCHY_VM_DIR        vm/images next to this script
#   MONARCHY_VM_DISK       $MONARCHY_VM_DIR/monarchy.qcow2
#   MONARCHY_VM_SSH_PORT   2222   (forwarded to guest port 22 on 127.0.0.1)
#   MONARCHY_VM_SSH_USER   root
#   MONARCHY_VM_SSH_KEY    unset (use ssh defaults / agent)
#   MONARCHY_VM_MEM        2048  (MiB)
#   MONARCHY_VM_CPUS       2
#   MONARCHY_VM_OVMF_CODE  unset (auto-detect OVMF code firmware)
#   MONARCHY_VM_ACCEL      auto  (kvm if /dev/kvm is usable, otherwise tcg)
#   MONARCHY_VM_REMOTE_DIR /root/Monarchy (destination of sync-repo in the VM)

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

VM_DIR="${MONARCHY_VM_DIR:-$SCRIPT_DIR/images}"
DISK="${MONARCHY_VM_DISK:-$VM_DIR/monarchy.qcow2}"
SSH_PORT="${MONARCHY_VM_SSH_PORT:-2222}"
SSH_USER="${MONARCHY_VM_SSH_USER:-root}"
SSH_KEY="${MONARCHY_VM_SSH_KEY:-}"
MEM="${MONARCHY_VM_MEM:-2048}"
CPUS="${MONARCHY_VM_CPUS:-2}"
ACCEL="${MONARCHY_VM_ACCEL:-auto}"
REMOTE_DIR="${MONARCHY_VM_REMOTE_DIR:-/root/Monarchy}"

die() {
    echo "monarchy-vm: $*" >&2
    exit 1
}

usage() {
    sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

need() {
    command -v "$1" >/dev/null 2>&1 || die "required program not found: $1"
}

is_uint() {
    [[ "$1" =~ ^[0-9]+$ ]]
}

validate_settings() {
    if ! is_uint "$SSH_PORT" || [ "$SSH_PORT" -lt 1 ] || [ "$SSH_PORT" -gt 65535 ]; then
        die "MONARCHY_VM_SSH_PORT must be 1..65535: $SSH_PORT"
    fi
    if ! is_uint "$MEM" || [ "$MEM" -lt 128 ]; then
        die "MONARCHY_VM_MEM must be an integer >= 128: $MEM"
    fi
    if ! is_uint "$CPUS" || [ "$CPUS" -lt 1 ]; then
        die "MONARCHY_VM_CPUS must be an integer >= 1: $CPUS"
    fi
    case "$ACCEL" in
        auto|kvm|tcg) ;;
        *) die "MONARCHY_VM_ACCEL must be auto, kvm or tcg: $ACCEL" ;;
    esac
}

pick_accel() {
    case "$ACCEL" in
        kvm)
            if [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then
                die "MONARCHY_VM_ACCEL=kvm but /dev/kvm is not usable"
            fi
            echo kvm
            ;;
        tcg) echo tcg ;;
        auto)
            if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then echo kvm; else echo tcg; fi
            ;;
    esac
}

# Print the path of an OVMF code firmware image.
find_ovmf_code() {
    local c
    if [ -n "${MONARCHY_VM_OVMF_CODE:-}" ]; then
        [ -r "$MONARCHY_VM_OVMF_CODE" ] || die "cannot read MONARCHY_VM_OVMF_CODE: $MONARCHY_VM_OVMF_CODE"
        echo "$MONARCHY_VM_OVMF_CODE"
        return
    fi
    for c in \
        /usr/share/OVMF/OVMF_CODE_4M.fd \
        /usr/share/OVMF/OVMF_CODE.fd \
        /usr/share/edk2/x64/OVMF_CODE.4m.fd \
        /usr/share/edk2/ovmf/OVMF_CODE.fd \
        /usr/share/qemu/OVMF_CODE.fd \
        /usr/share/edk2-ovmf/x64/OVMF_CODE.fd
    do
        if [ -r "$c" ]; then
            echo "$c"
            return
        fi
    done
    die "OVMF firmware not found; install OVMF or set MONARCHY_VM_OVMF_CODE"
}

# UEFI needs writable variable storage. Keep a per-VM copy next to the disk.
prepare_ovmf_vars() {
    local code="$1" vars="$VM_DIR/OVMF_VARS.fd" candidate
    if [ ! -f "$vars" ]; then
        for candidate in \
            "${code/OVMF_CODE/OVMF_VARS}" \
            "${code/CODE/VARS}"
        do
            if [ "$candidate" != "$code" ] && [ -r "$candidate" ]; then
                cp "$candidate" "$vars"
                chmod u+w "$vars"
                break
            fi
        done
        [ -f "$vars" ] || die "OVMF_VARS template not found next to $code"
    fi
    echo "$vars"
}

SSH_OPTS=()
build_ssh_opts() {
    SSH_OPTS=(
        -o UserKnownHostsFile="$VM_DIR/known_hosts"
        -o StrictHostKeyChecking=accept-new
        -o ConnectTimeout=10
    )
    if [ -n "$SSH_KEY" ]; then
        SSH_OPTS+=(-i "$SSH_KEY")
    fi
}

vm_ssh() {
    ssh -p "$SSH_PORT" "${SSH_OPTS[@]}" "$SSH_USER@127.0.0.1" "$@"
}

# ---------------------------------------------------------------- commands

cmd_create_disk() {
    local size=20G force=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --size) [ $# -ge 2 ] || die "--size needs a value"; size="$2"; shift ;;
            --size=*) size="${1#--size=}" ;;
            --force) force=1 ;;
            *) die "create-disk: unknown option: $1" ;;
        esac
        shift
    done
    [[ "$size" =~ ^[0-9]+[KMGT]?$ ]] || die "invalid disk size: $size (examples: 20G, 512M)"
    need qemu-img
    mkdir -p "$VM_DIR"
    if [ -e "$DISK" ] && [ "$force" -ne 1 ]; then
        die "disk already exists: $DISK (use --force to replace it)"
    fi
    qemu-img create -f qcow2 "$DISK" "$size"
}

# Fill QEMU_ARGS for install or boot.
QEMU_ARGS=()
build_qemu_args() {
    local mode="$1" iso="$2" headless="$3" uefi="$4"
    local accel cpu
    accel=$(pick_accel)
    if [ "$accel" = kvm ]; then cpu=host; else cpu=max; fi

    QEMU_ARGS=(
        -name monarchy
        "-machine" "q35,accel=$accel"
        -cpu "$cpu"
        -m "$MEM"
        -smp "$CPUS"
        -drive "file=$DISK,if=virtio,format=qcow2"
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:$SSH_PORT-:22"
        -device "virtio-net-pci,netdev=net0"
        -device virtio-rng-pci
    )

    if [ "$mode" = install ]; then
        QEMU_ARGS+=(-drive "file=$iso,media=cdrom,readonly=on" -boot order=d)
    else
        QEMU_ARGS+=(-boot order=c)
    fi

    if [ "$uefi" -eq 1 ]; then
        local code vars
        code=$(find_ovmf_code)
        vars=$(prepare_ovmf_vars "$code")
        QEMU_ARGS+=(
            -drive "if=pflash,format=raw,readonly=on,file=$code"
            -drive "if=pflash,format=raw,file=$vars"
        )
    fi

    if [ "$headless" -eq 1 ]; then
        # Console on this terminal through the serial port. Ctrl-A X quits QEMU.
        QEMU_ARGS+=(-nographic)
    else
        QEMU_ARGS+=(-serial mon:stdio)
    fi
}

cmd_run() {
    local mode="$1"; shift
    local iso="" headless=0 uefi=0 dry=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --iso)
                [ "$mode" = install ] || die "--iso is only valid for install"
                [ $# -ge 2 ] || die "--iso needs a file"
                iso="$2"; shift
                ;;
            --iso=*)
                [ "$mode" = install ] || die "--iso is only valid for install"
                iso="${1#--iso=}"
                ;;
            --headless) headless=1 ;;
            --uefi) uefi=1 ;;
            --dry-run) dry=1 ;;
            *) die "$mode: unknown option: $1" ;;
        esac
        shift
    done

    if [ "$mode" = install ]; then
        [ -n "$iso" ] || die "install requires --iso FILE"
        [ -r "$iso" ] || die "cannot read ISO: $iso"
    fi
    [ -f "$DISK" ] || die "disk not found: $DISK (run: $0 create-disk)"
    need qemu-system-x86_64
    mkdir -p "$VM_DIR"

    build_qemu_args "$mode" "$iso" "$headless" "$uefi"

    echo "monarchy-vm: $mode, disk $DISK, SSH 127.0.0.1:$SSH_PORT -> guest 22" >&2
    if [ "$dry" -eq 1 ]; then
        printf 'qemu-system-x86_64'
        printf ' %q' "${QEMU_ARGS[@]}"
        printf '\n'
        return 0
    fi
    exec qemu-system-x86_64 "${QEMU_ARGS[@]}"
}

cmd_sync_repo() {
    [ $# -eq 0 ] || die "sync-repo takes no options"
    need ssh
    mkdir -p "$VM_DIR"
    build_ssh_opts

    # Build artifacts and VM images stay on the host.
    local rsync_excludes=(
        --exclude=/.git
        --exclude=/vm/images
        --exclude=/screensavers/build
        --exclude=/screensavers/previews
    )
    # GNU tar patterns are not anchored with a leading slash.
    local tar_excludes=(
        --exclude=.git
        --exclude=./vm/images
        --exclude=./screensavers/build
        --exclude=./screensavers/previews
    )

    vm_ssh "mkdir -p '$REMOTE_DIR'"
    if command -v rsync >/dev/null 2>&1 && vm_ssh "command -v rsync >/dev/null 2>&1"; then
        local ssh_cmd="ssh -p $SSH_PORT"
        local o
        for o in "${SSH_OPTS[@]}"; do
            ssh_cmd+=" $(printf '%q' "$o")"
        done
        rsync -a --delete --delete-excluded "${rsync_excludes[@]}" -e "$ssh_cmd" \
            "$REPO_ROOT/" "$SSH_USER@127.0.0.1:$REMOTE_DIR/"
        echo "monarchy-vm: synced with rsync to $SSH_USER@127.0.0.1:$REMOTE_DIR"
    else
        need tar
        vm_ssh "command -v tar >/dev/null 2>&1" || die "tar not found in the VM"
        tar -C "$REPO_ROOT" "${tar_excludes[@]}" -cf - . \
            | vm_ssh "tar -C '$REMOTE_DIR' -xf -"
        echo "monarchy-vm: synced with tar over ssh to $SSH_USER@127.0.0.1:$REMOTE_DIR"
    fi
}

cmd_smoke_test() {
    [ $# -eq 0 ] || die "smoke-test takes no options"
    need ssh
    build_ssh_opts

    # Runs as one remote bash script. Each step prints PASS/FAIL/SKIP and the
    # suite exits non-zero if any step failed.
    # shellcheck disable=SC2087
    vm_ssh "bash -s -- '$REMOTE_DIR'" <<'REMOTE'
set -u
# sshd, nft and sysctl live in sbin directories that may be missing from PATH.
PATH="/usr/local/sbin:/usr/sbin:/sbin:$PATH"
export PATH
REPO="$1"
STAGE=/tmp/monarchy-verify
fails=0

step() {
    label="$1"; shift
    printf '\n===== %s\n' "$label"
    if "$@"; then
        printf -- '----- PASS: %s\n' "$label"
    else
        rc=$?
        printf -- '----- FAIL: %s (exit %s)\n' "$label" "$rc"
        fails=$((fails + 1))
    fi
}

skip() {
    printf '\n===== %s\n----- SKIP: %s\n' "$1" "$2"
}

echo "Monarchy VM smoke test on $(uname -srm)"
if [ -r /etc/slackware-version ]; then
    cat /etc/slackware-version
else
    echo "note: /etc/slackware-version not found (not Slackware?)"
fi

[ -d "$REPO" ] || { echo "repository not found at $REPO (run sync-repo first)" >&2; exit 1; }
cd "$REPO" || exit 1

step "harden dry-run (live root, read-only)" scripts/monarchy-harden.sh --dry-run
rm -rf "$STAGE"
step "harden apply (staging root $STAGE)" scripts/monarchy-harden.sh --apply --root "$STAGE"
step "harden check (staging root $STAGE)" scripts/monarchy-harden.sh --check --root "$STAGE"
step "harden check (live root, read-only)" sh -c 'scripts/monarchy-harden.sh --check; rc=$?; [ "$rc" -le 1 ]' 

if [ -x /etc/rc.d/rc.sysctl-monarchy ]; then
    step "rc.sysctl-monarchy status" /etc/rc.d/rc.sysctl-monarchy status
else
    skip "rc.sysctl-monarchy status" "not installed on live root"
fi

if [ -x /etc/rc.d/rc.firewall ]; then
    step "rc.firewall status" /etc/rc.d/rc.firewall status
else
    skip "rc.firewall status" "not installed on live root"
fi

if command -v sshd >/dev/null 2>&1; then
    step "sshd -t" sshd -t
else
    skip "sshd -t" "sshd not installed"
fi

step "package list audit" scripts/monarchy-pkg-audit.sh

printf '\nSmoke test: %s failed step(s)\n' "$fails"
[ "$fails" -eq 0 ]
REMOTE
}

have() {
    if command -v "$1" >/dev/null 2>&1; then echo "found ($(command -v "$1"))"; else echo "MISSING"; fi
}

cmd_status() {
    [ $# -eq 0 ] || die "status takes no options"
    echo "Monarchy VM harness"
    echo "  repository:   $REPO_ROOT"
    echo "  vm dir:       $VM_DIR"
    if [ -f "$DISK" ]; then
        echo "  disk:         $DISK"
        if command -v qemu-img >/dev/null 2>&1; then
            # --force-share: the image is write-locked while the VM runs.
            qemu-img info --force-share "$DISK" 2>/dev/null | sed -n 's/^\(virtual size\|disk size\):/    \1:/p'
        fi
    else
        echo "  disk:         $DISK (not created)"
    fi
    echo "  ssh forward:  127.0.0.1:$SSH_PORT -> guest 22 (user $SSH_USER)"
    if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
        echo "  kvm:          usable"
    else
        echo "  kvm:          not usable (TCG emulation)"
    fi
    if code=$(find_ovmf_code 2>/dev/null); then
        echo "  uefi (OVMF):  $code"
    else
        echo "  uefi (OVMF):  not found (BIOS boot still works)"
    fi
    echo "  qemu-system-x86_64: $(have qemu-system-x86_64)"
    echo "  qemu-img:           $(have qemu-img)"
    echo "  ssh:                $(have ssh)"
    echo "  rsync:              $(have rsync)"
    if (exec 3<>"/dev/tcp/127.0.0.1/$SSH_PORT") 2>/dev/null; then
        echo "  port $SSH_PORT:      open (VM running or port in use)"
    else
        echo "  port $SSH_PORT:      closed (VM not running)"
    fi
}

# ---------------------------------------------------------------- main

[ $# -ge 1 ] || { usage >&2; exit 2; }
COMMAND="$1"
shift

case "$COMMAND" in
    -h|--help|help) usage; exit 0 ;;
esac

validate_settings

case "$COMMAND" in
    create-disk) cmd_create_disk "$@" ;;
    install)     cmd_run install "$@" ;;
    boot)        cmd_run boot "$@" ;;
    sync-repo)   cmd_sync_repo "$@" ;;
    smoke-test)  cmd_smoke_test "$@" ;;
    status)      cmd_status "$@" ;;
    *) die "unknown command: $COMMAND (see: $0 help)" ;;
esac
