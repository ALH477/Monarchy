# Monarchy security architecture

Security without compromises on ease of use **or** security. Every control
here is a plain-text file or a short shell script that a single
administrator can read, test, and undo in minutes.

## Threat model

> For the formal config-judge claim, trust boundaries, last-known-good (LKG)
> semantics, and complete 11-judge inventory, see
> [`docs/THREAT-MODEL.md`](THREAT-MODEL.md) and the generated rejection catalog
> in [`docs/JUDGES.md`](JUDGES.md).

Monarchy targets a single-user (or single-administrator) workstation or
small server built on Slackware.

In scope:

- Network attackers scanning or probing exposed services.
- Opportunistic local attacks: symlink/hardlink races in `/tmp`, snooping on
  other processes, reading kernel pointers or logs to aid exploitation.
- Credential theft through SSH password brute force or root logins.
- Tampered or corrupted third-party sources when building SlackBuilds.
- Theft of a powered-off laptop (disk encryption).
- Tampering with the boot chain (verified boot guidance).

Out of scope:

- Attackers who already have root, physical access to an unlocked machine,
  or compromised firmware/hardware implants.
- Hostile multi-tenant isolation; Monarchy assumes the person at the
  keyboard is the owner.

## Design: no compromise between ease of use and security

1. **Secure defaults, no surprises.** Defaults deny unsolicited inbound
   traffic, disable SSH passwords and root SSH login, and restrict kernel
   information leaks, without breaking X11, audio, browsers, gdb on your own
   programs, or package updates.
2. **Plain text, one place per concern.** Firewall rules come from
   `/etc/monarchy/firewall.conf`; kernel settings from one sysctl file; SSH
   from one drop-in.
3. **Audit before apply.** `scripts/monarchy-harden.sh --check` and
   `--dry-run` never write anything. `--apply` is idempotent.
4. **Always reversible.** `--apply` copies any file it would overwrite to
   `/var/backups/monarchy/<timestamp>/` (directory mode 0700) first.
   Restoring is a `cp -p`.
5. **Fail closed to last-known-good.** Every security-relevant config is
   checked by a pure-Exsecutor judge before apply; rejected configs are never
   applied, and the last valid config (or built-in default-deny / refusal)
   stays in force.
6. **Nothing hidden.** The harden script does not edit `sshd_config`,
   `rc.local`, or start daemons. It prints the follow-up steps and leaves
   the decision to you.

## Privilege model: doas + wheel

Monarchy prefers [OpenDoas](https://github.com/Duncaen/OpenDoas) over sudo:
a small codebase, a tiny readable config, and the same everyday workflow.

```sh
groupadd -f wheel
usermod -aG wheel <your-user>          # log out and back in
install -o root -g root -m 0600 /etc/doas.conf.example /etc/doas.conf
doas -C /etc/doas.conf && doas whoami
```

`etc/doas.conf.example`:

```
permit persist :wheel
```

`persist` caches authentication briefly per terminal, so repeated `doas`
calls do not re-prompt. Users authenticate with their own password; the
root password is not shared. Keep `/etc/doas.conf` root-owned and mode
0600 (OpenDoas refuses to run otherwise).

## Firewall: nftables via rc.firewall

`/etc/rc.d/rc.firewall {start|stop|restart|status}` manages a single table,
`inet monarchy`, and never touches other nftables tables.

Inbound policy (default):

- Loopback accepted.
- Established/related connections accepted; invalid conntrack states dropped.
- Essential ICMPv6 (errors, neighbor discovery, router advertisements)
  always accepted so IPv6 keeps working.
- ICMP echo requests accepted but rate-limited (10/s, burst 20) when
  `ALLOW_ICMP="yes"`.
- New connections to `ALLOW_TCP_PORTS` / `ALLOW_UDP_PORTS` accepted.
- Everything else dropped, and logged at a limited rate when
  `LOG_DROPPED="yes"` (prefix `monarchy-fw drop`).

Forwarding is default-deny with established/related allowed.

Outbound is unrestricted by default (`STRICT_OUTBOUND="no"`). With
`STRICT_OUTBOUND="yes"`, only loopback, established/related, DNS, DHCP,
NTP, SSH, HTTP(S), git, mail submission/IMAPS and ICMP are allowed out,
plus `ALLOW_OUT_TCP_PORTS` / `ALLOW_OUT_UDP_PORTS`.

The config is parsed, not sourced, and port lists are validated, so a typo
or injected text cannot become nftables syntax. The generated ruleset is
checked with `nft -c` before it replaces the active one. If `nft` is not
installed, the script exits with a clear error.

```sh
vi /etc/monarchy/firewall.conf        # e.g. ALLOW_TCP_PORTS="22"
/etc/rc.d/rc.firewall restart
/etc/rc.d/rc.firewall status
dmesg | grep 'monarchy-fw'
```

Start at boot by adding to `/etc/rc.d/rc.local`:

```sh
[ -x /etc/rc.d/rc.firewall ] && /etc/rc.d/rc.firewall start
```

## Kernel and network hardening: sysctls

`/etc/sysctl.d/99-monarchy-security.conf`, applied by
`/etc/rc.d/rc.sysctl-monarchy start` (uses `sysctl -e`, so knobs missing
from a given kernel do not stop boot). Check the running state with
`/etc/rc.d/rc.sysctl-monarchy status`.

| Area | Settings |
| --- | --- |
| Information leaks | `kernel.kptr_restrict=2`, `kernel.dmesg_restrict=1`, `fs.suid_dumpable=0` |
| Process isolation | `kernel.yama.ptrace_scope=1`, `kernel.randomize_va_space=2` |
| BPF | `net.core.bpf_jit_harden=2`, `kernel.unprivileged_bpf_disabled=1` |
| /tmp race protection | `fs.protected_hardlinks/symlinks=1`, `fs.protected_fifos/regular=2` |
| Spoofing / DoS | `rp_filter=1`, `tcp_syncookies=1`, martian logging |
| Routing abuse | ICMP redirects and source routing disabled (IPv4 and IPv6) |

Deliberately **not** set, to preserve desktop and developer ergonomics:
disabling unprivileged user namespaces (breaks browser sandboxes and
rootless containers). `ptrace_scope` stays at 1 so gdb and strace still work
on processes you launch yourself.

Boot hook in `/etc/rc.d/rc.local`:

```sh
[ -x /etc/rc.d/rc.sysctl-monarchy ] && /etc/rc.d/rc.sysctl-monarchy start
```

## SSH

`/etc/ssh/sshd_config.d/99-monarchy.conf` enforces:

- `PubkeyAuthentication yes`, `PasswordAuthentication no`,
  `KbdInteractiveAuthentication no`
- `PermitRootLogin no`, `AllowGroups wheel sshusers`
- `X11Forwarding no`, `AllowAgentForwarding no`, `AllowTcpForwarding no`
- `MaxAuthTries 3`, `LoginGraceTime 30`, `ClientAliveInterval 300`,
  `ClientAliveCountMax 2`
- Modern KEX (including sntrup761x25519), ChaCha20/AES-GCM ciphers,
  encrypt-then-MAC MACs, and Ed25519/RSA-SHA2 host keys.

OpenSSH uses the **first** value obtained for each keyword, so
`/etc/ssh/sshd_config` must contain this line before any of the keywords
above (top of file is safest):

```
Include /etc/ssh/sshd_config.d/*.conf
```

Avoid lock-out, in order:

1. Create your key and install it: `ssh-keygen -t ed25519` on the client,
   then copy the public key into `~/.ssh/authorized_keys` on Monarchy.
2. Make sure your user is in `wheel` or `sshusers`
   (`groupadd sshusers && usermod -aG sshusers <user>`).
3. If you need SSH at all, open the port: `ALLOW_TCP_PORTS="22"`, then
   `/etc/rc.d/rc.firewall restart`. By default the firewall accepts no
   inbound ports.
4. Validate and reload: `sshd -t && /etc/rc.d/rc.sshd restart`.
5. Keep the current session open and confirm a **new** key login works
   before disconnecting.

If you do not run an SSH server, the drop-in is inert.

## Disk encryption: LUKS2

Full-disk encryption protects data at rest on lost or stolen machines.

Outline for a Slackware-style install (adjust device names):

```sh
cryptsetup luksFormat --type luks2 --pbkdf argon2id /dev/sdX2
cryptsetup open /dev/sdX2 monarchy-crypt
mkfs.ext4 /dev/mapper/monarchy-crypt      # or your chosen filesystem
```

- Use LUKS2 with Argon2id (memory-hard) and a long passphrase.
- Slackware's installer does not encrypt automatically; set up LUKS from
  the installer shell before creating filesystems, then install normally
  onto `/dev/mapper/...`.
- The initrd must unlock the root volume. Slackware ships
  `/usr/share/mkinitrd/mkinitrd_command_generator.sh`; use the cryptsetup
  options it suggests (for example
  `mkinitrd -c -k <kernel> -f ext4 -r /dev/mapper/monarchy-crypt -C /dev/sdX2 -L`)
  and point the bootloader at the initrd.
- Keep a backup of the LUKS header in a safe place:
  `cryptsetup luksHeaderBackup /dev/sdX2 --header-backup-file luks-header.img`.
- `/boot` can stay unencrypted on a separate partition; pair it with
  verified boot below so a tampered kernel or initrd is detected.

## Verified boot guidance

Goal: detect modification of the bootloader, kernel, or initrd.

- **UEFI Secure Boot with your own keys.** Generate your own PK/KEK/db,
  sign the bootloader (and kernel/initrd if using a unified image), and
  enroll your keys instead of relying solely on third-party keys. Tools
  include `sbctl`, `sbsigntools` and `efitools`.
- **Unified kernel images** bundle kernel, initrd and command line into one
  signed EFI binary, removing unsigned intermediate files.
- **Measured boot (TPM 2.0)** records boot components into PCRs, which is
  useful for detecting changes and can optionally seal the LUKS key to a
  known-good boot state. Sealing trades recovery convenience for
  protection; keep a passphrase fallback.
- Protect firmware setup with a firmware password.

Verified boot support is guidance at this stage; Monarchy does not yet ship
signing automation.

## SlackBuild verification

Slackware packages are built from SlackBuilds and upstream tarballs, so
source integrity matters.

`scripts/monarchy-sb-verify.sh <dir> [...]`:

- Parses the `.info` file (never executes it) and checks `MD5SUM` /
  `MD5SUM_x86_64`, and `SHA256SUM` / `SHA256SUM_x86_64` when present,
  against the downloaded archives.
- Verifies detached GPG signatures (`<archive>.asc` / `<archive>.sig`) if
  present. A bad signature is a failure; a missing public key is a warning.
- When `exsecutor-arca` is installed (or `--require-arca` is passed),
  inspects downloaded `.tar*`/`.tgz`/`.txz` archives with `exsecutor-arca`
  before extraction to catch symlinks, hardlinks, device nodes, FIFOs,
  path traversal, and non-zero trailing bytes. Use
  `scripts/monarchy-safe-extract.sh` to gate standalone tarball extraction.
- When `monarchy-fwcheck` is installed, `/etc/rc.d/rc.firewall` runs it as
  a pre-flight semantic judge on `/etc/monarchy/firewall.conf` before
  loading nftables rules.
- Flags risky SlackBuild patterns: missing `set -e`, unquoted
  `$TMP`/`$PKG` expansions, `rm -rf` on `/` or with unquoted variables, and
  `curl`/`wget` fetching during the build.

Exit status is 1 if any check fails; warnings alone keep exit status 0.

Recommendations:

- Prefer SHA256 over MD5 where upstream publishes it, and verify upstream
  signatures against keys obtained from a trusted source.
- Build as an unprivileged user into a staging `DESTDIR`/`$PKG`, and install
  the resulting package with `installpkg` as root.

## Audit, apply, revert

```sh
scripts/monarchy-harden.sh --check              # report compliance
scripts/monarchy-harden.sh --dry-run            # preview changes
doas scripts/monarchy-harden.sh --apply         # install, with backups
ls /var/backups/monarchy/                       # timestamped backups
```

Installed files and modes:

| File | Mode |
| --- | --- |
| `/etc/monarchy/firewall.conf` | 0644 |
| `/etc/rc.d/rc.firewall` | 0755 |
| `/etc/sysctl.d/99-monarchy-security.conf` | 0644 |
| `/etc/rc.d/rc.sysctl-monarchy` | 0755 |
| `/etc/ssh/sshd_config.d/99-monarchy.conf` | 0644 |
| `/etc/doas.conf.example` | 0600 |

## First-boot SSH profile (SD images)

For headless and RISC-V SD-card bring-up (`image/monarchy-sd-image.sh`), Monarchy
provides an optional first-boot SSH profile:

- **Non-root user only:** `--ssh-user` defaults to `monarch` (groups `wheel`,
  `audio`) and rejects `root`. Root password is locked (`!`) and
  `PermitRootLogin no` stays enforced.
- **Hash-only storage & forced rotation:** `--ssh-password` (default public
  value `monarchy`; override at build time!) is hashed with SHA-512 crypt
  (`$6$...`) and written to `/etc/shadow` with `lastchange=0`, forcing an
  immediate password change via PAM on first login. Plaintext never enters the
  image.
- **Firewall & drop-in:** `/etc/monarchy/firewall.conf` sets
  `ALLOW_TCP_PORTS="22"` and `/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf`
  temporarily overrides `99-monarchy.conf` to permit password and
  keyboard-interactive authentication.
- **Host key verification:** `/etc/rc.d/rc.banner` prints the ED25519 and RSA
  host key fingerprints on `tty0` and `ttyS0` so you can verify them before
  typing a password.

Lock the machine back down to key-only SSH immediately after first login:

```sh
# From your workstation:
ssh-copy-id monarch@<ip>

# On the Monarchy board (as root / via doas):
rm -f /etc/ssh/sshd_config.d/50-monarchy-firstboot.conf
/etc/rc.d/rc.sshd restart
```

## Release signing key

MonarchyOS releases and Slackware packages are signed with one OpenPGP key:

| | |
| --- | --- |
| UID | `MonarchyOS Release Signing Key (ALH477/Monarchy)` |
| Algorithm | Ed25519 (sign and certify) |
| Fingerprint | `FC50 4EA7 C7CF 756B D2D1  AE21 BC87 9AD5 6DCC D5D0` |
| Created | 2026-12-25 (UTC) |
| Expires | 2029-12-24 |
| Public key | [`GPG-KEY`](../GPG-KEY) (repository root, Slackware convention) |
| Pinned fingerprint | [`etc/monarchy/release-key.fpr`](../etc/monarchy/release-key.fpr) |

### Policy

- **Algorithm:** Ed25519 only.
- **Lifetime:** three years. Before expiry the owner extends the expiry date
  or rotates to a new key (below), and publishes the updated `GPG-KEY`.
- **Secret key:** kept only in the owner's signing key home. An encrypted
  backup of the secret key is kept offline by the owner.
- **Revocation certificate:** generated with the key and kept offline by the
  owner, never in the repository or on a release.
- **Passphrase:** kept in the owner's vault. Signing tools read it only from
  the environment variable `MONARCHY_GPG_PASSPHRASE` and pass it to `gpg`
  through `--passphrase-fd`; it is never put on a command line or logged.
- **Pinning:** `scripts/monarchy-sign.sh` signs only with a key whose
  fingerprint equals the pinned fingerprint, and `verify` accepts only a
  signature made by that key. CI checks that the committed `GPG-KEY` matches
  the pin.
- **What is signed:** `SHA256SUMS` of each release (detached `SHA256SUMS.asc`)
  and individual Slackware packages (detached `<package>.txz.asc`, the
  Slackware convention).
- **On installed systems:** the public key is installed at
  `/usr/share/monarchy/GPG-KEY`.

### Rotation

1. Generate a new Ed25519 key with a three-year expiry, plus its revocation
   certificate, and store the backup and revocation certificate offline.
2. If the old key is still trusted, sign the new public key with it so users
   can follow the transition.
3. Replace `GPG-KEY` and the fingerprint in `etc/monarchy/release-key.fpr`,
   this file and the README, in one commit.
4. Announce the new fingerprint through the repository and release notes.
5. Sign new releases with the new key. Older releases stay verifiable with
   the old public key.

### Revocation

If the secret key is lost or compromised, the owner imports the offline
revocation certificate, publishes the revoked public key as `GPG-KEY` and on
the releases page, and announces that signatures made after the compromise
must not be trusted. A new key is then created and published as in Rotation.
Releases published before the compromise can be re-signed with the new key.
