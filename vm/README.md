# Monarchy VM test harness

`vm/monarchy-vm.sh` boots a Slackware guest with plain `qemu-system-x86_64`
and `qemu-img`, copies this repository into it over SSH, and runs the
Monarchy verification suite there. No libvirt, no Vagrant, no images you
cannot inspect: one qcow2 disk under `vm/images/` (git-ignored).

This guide is written for an agent on a **NixOS** host with QEMU/KVM.

## 1. Host prerequisites (NixOS)

```sh
nix-shell -p qemu rsync openssh
# UEFI boot also needs OVMF firmware:
nix-shell -p qemu rsync openssh OVMF
```

Check KVM access (hardware acceleration):

```sh
ls -l /dev/kvm
```

If `/dev/kvm` is missing or not writable, QEMU falls back to TCG software
emulation, which works but is much slower. On NixOS, KVM access usually
means being in the `kvm` group.

Check what the harness sees:

```sh
vm/monarchy-vm.sh status
```

## 2. Get a Slackware ISO

Download a Slackware 15.0 (or -current) install DVD ISO and its checksum
from a Slackware mirror, then verify it:

```sh
sha256sum slackware64-15.0-install-dvd.iso
```

Compare against the mirror's published `CHECKSUMS.md5` / `CHECKSUMS.sha256`
and, when available, the signed checksum file.

## 3. Create the disk and install Slackware

```sh
vm/monarchy-vm.sh create-disk --size 20G
vm/monarchy-vm.sh install --iso /path/to/slackware64-15.0-install-dvd.iso
```

Add `--headless` to use the serial console in this terminal (Ctrl-A X quits
QEMU), and `--uefi` to boot with UEFI instead of the default SeaBIOS.
Use `--dry-run` to print the QEMU command without starting it.

Networking: QEMU user-mode networking forwards `127.0.0.1:2222` on the host
to port 22 in the guest. Change the host port with
`MONARCHY_VM_SSH_PORT=2200`.

### Slackware install checklist

1. Log in as `root` at the installer prompt. For `--headless`, boot the
   kernel with a serial console, e.g. at the `boot:` prompt:
   `huge.s console=ttyS0` (check the ISO's boot menu for exact labels).
2. Partition with `cfdisk`/`cgdisk`. BIOS: MBR or GPT is fine with LILO.
   UEFI: GPT with an EFI System Partition (about 100-512 MiB, FAT32).
3. Optional but recommended: LUKS2 on the root partition (see
   [docs/SECURITY.md](../docs/SECURITY.md)).
4. `setup`: choose the target, install from the ISO.
5. Package series: at minimum **A**, **AP**, **N** (nftables, OpenSSH) and
   **D** if you will build software. See [packages/](../packages/README.md).
6. Bootloader: LILO for BIOS. For UEFI, install ELILO or GRUB to the EFI
   System Partition.
7. Set a root password and create a normal user in `wheel`.
8. Reboot into the installed system:
   `vm/monarchy-vm.sh boot`

## 4. Enable SSH in the guest

The harness talks to the guest over SSH as `root` (override with
`MONARCHY_VM_SSH_USER`). Inside the guest:

```sh
chmod 755 /etc/rc.d/rc.sshd
/etc/rc.d/rc.sshd start
```

For key login from the host, copy your public key:

```sh
ssh-copy-id -p 2222 -o StrictHostKeyChecking=accept-new root@127.0.0.1
# or set MONARCHY_VM_SSH_KEY=/path/to/private_key
```

Password login works too, but the Monarchy SSH drop-in disables password
authentication, so install a key **before** applying the baseline to the
live guest root.

Note: Slackware's `dhcpcd` normally configures the virtio NIC through
`/etc/rc.d/rc.inet1`; QEMU user networking hands out 10.0.2.15.

## 5. Sync the repository and run the suite

On the host:

```sh
vm/monarchy-vm.sh sync-repo     # -> /root/Monarchy in the guest
vm/monarchy-vm.sh smoke-test
```

`sync-repo` uses `rsync` when both sides have it, otherwise `tar` over
SSH. It skips `.git`, `vm/images/` and screensaver build output, and the
rsync path mirrors deletions (`--delete`).

`smoke-test` runs, inside the guest:

| Step | What it does |
|---|---|
| `monarchy-harden.sh --dry-run` | Shows what the baseline would change on the live root. |
| `monarchy-harden.sh --apply --root /tmp/monarchy-verify` | Installs the baseline into a staging directory. |
| `monarchy-harden.sh --check --root /tmp/monarchy-verify` | Confirms the staged files and modes. |
| `monarchy-harden.sh --check` | Reports baseline state on the live root (exit 1 = not applied yet, not a failure). |
| `rc.sysctl-monarchy status` | Live kernel hardening state (skipped if not installed). |
| `rc.firewall status` | Live firewall state (skipped if not installed). |
| `sshd -t` | Validates the SSH server configuration. |
| `monarchy-pkg-audit.sh` | Validates package lists and compares with `/var/log/packages`. |

It exits non-zero if any step fails. To test the baseline on the live guest
root, do it deliberately inside the guest:
`/root/Monarchy/scripts/monarchy-harden.sh --apply`.

## 6. BIOS vs UEFI

- **BIOS (default):** SeaBIOS. Slackware installs LILO.
- **UEFI (`--uefi`):** OVMF. The harness looks for OVMF code firmware in
  common locations (`/usr/share/OVMF/OVMF_CODE_4M.fd`,
  `/usr/share/OVMF/OVMF_CODE.fd`, ...) or uses `MONARCHY_VM_OVMF_CODE`.
  On NixOS, point it at the `OVMF` package output if auto-detection fails.
  A writable copy of the UEFI variables is kept at `vm/images/OVMF_VARS.fd`.
  Boot the same firmware mode you installed with.

## Commands and settings

```
vm/monarchy-vm.sh help
```

| Variable | Default | Meaning |
|---|---|---|
| `MONARCHY_VM_DIR` | `vm/images` | Where the disk, UEFI vars and known_hosts live |
| `MONARCHY_VM_DISK` | `$MONARCHY_VM_DIR/monarchy.qcow2` | Disk image |
| `MONARCHY_VM_SSH_PORT` | `2222` | Host port forwarded to guest port 22 |
| `MONARCHY_VM_SSH_USER` | `root` | SSH user in the guest |
| `MONARCHY_VM_SSH_KEY` | unset | Private key for SSH |
| `MONARCHY_VM_MEM` | `2048` | RAM in MiB |
| `MONARCHY_VM_CPUS` | `2` | vCPUs |
| `MONARCHY_VM_OVMF_CODE` | auto | OVMF code firmware path |
| `MONARCHY_VM_ACCEL` | `auto` | `kvm`, `tcg`, or `auto` |
| `MONARCHY_VM_REMOTE_DIR` | `/root/Monarchy` | Destination of `sync-repo` |

## Status

The harness has been checked locally on a Debian host: syntax and
ShellCheck, argument validation, `create-disk`, and `--dry-run` output for
BIOS and UEFI. QEMU accepted the generated BIOS and UEFI arguments and
opened the `127.0.0.1:2222` forward (paused empty disk, no guest OS).
`sync-repo` (rsync and tar paths) and `smoke-test` were exercised over SSH
against a local non-Slackware sshd. **Booting and installing Slackware in
the VM has not been done yet**; that is the next step on the NixOS laptop.
