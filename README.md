# Monarchy Linux

Monarchy is a Slackware-based Linux distribution built around absolute
single-user sovereignty, simplicity, and direct imperative control. It is the
deliberate antithesis of declarative, immutable systems: one crown, one
machine, and an administrator who can read every moving part.

## Philosophy

- **Slackware-based, KISS-first, UNIX-traditional.** Plain-text configs in
  `/etc`, POSIX/Bash scripts, transparent plumbing, zero magic.
- **No systemd.** Classic BSD-style rc scripts in `/etc/rc.d`.
- **No automatic dependency resolution.** Explicit, hand-vetted SlackBuilds,
  tarballs and Slackware packages; the administrator owns every dependency
  and build flag.
- **Mutable, inspectable, sovereign.** No immutable store, no generations,
  no declarative DSL.
- **Minimalism.** Lean C/shell tooling, traditional X11 and lightweight
  window managers.
- **Security without compromises** on ease of use *or* security: secure by
  default, transparent to inspect, effortless to apply, audit, or revert.

## Repository layout

```
docs/SECURITY.md                         Security architecture and guidance
etc/monarchy/firewall.conf               Plain-text firewall configuration
etc/rc.d/rc.firewall                     nftables stateful firewall (start|stop|restart|status)
etc/rc.d/rc.sysctl-monarchy              Applies the kernel hardening sysctls
etc/sysctl.d/99-monarchy-security.conf   Kernel and network hardening settings
etc/ssh/sshd_config.d/99-monarchy.conf   Hardened OpenSSH server drop-in
etc/doas.conf.example                    Minimal OpenDoas configuration
scripts/monarchy-harden.sh               Audit / dry-run / apply the baseline with backups
scripts/monarchy-sb-verify.sh            SlackBuild checksum, signature and script audit
.github/workflows/ci.yml                 ShellCheck, bash -n, and harden smoke test
```

## Quickstart

Audit what is installed (read-only, exit 0 only when fully compliant):

```sh
scripts/monarchy-harden.sh --check
```

Preview changes without writing anything:

```sh
scripts/monarchy-harden.sh --dry-run
```

Install the baseline (requires root on a real system). Existing files that
differ are backed up first to `/var/backups/monarchy/<timestamp>/`:

```sh
doas scripts/monarchy-harden.sh --apply     # or: su -c 'scripts/monarchy-harden.sh --apply'
```

Try it safely against a staging directory:

```sh
scripts/monarchy-harden.sh --apply --root /tmp/monarchy-test-root
scripts/monarchy-harden.sh --check --root /tmp/monarchy-test-root
```

Revert a file from a backup:

```sh
ls /var/backups/monarchy/
cp -p /var/backups/monarchy/<timestamp>/etc/monarchy/firewall.conf /etc/monarchy/firewall.conf
```

Activate after applying (see [docs/SECURITY.md](docs/SECURITY.md) for the
SSH key checklist before disabling password logins):

```sh
/etc/rc.d/rc.sysctl-monarchy start
/etc/rc.d/rc.firewall start
```

Audit a SlackBuild directory before building it:

```sh
scripts/monarchy-sb-verify.sh /usr/sbo/repo/system/foo
```

## Status

Early baseline. This repository currently holds the security baseline and
its tooling. A full installable ISO and installer are not part of it yet.
