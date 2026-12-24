# Monarchy roadmap

Honest status. "Locally verified" means tested on the development box
(Debian, not Slackware). Nothing below has been booted on Slackware yet.

## Built and locally verified

- **Security baseline** (`etc/`, `scripts/monarchy-harden.sh`,
  `scripts/monarchy-sb-verify.sh`): shell syntax, ShellCheck, staged-root
  apply/check, `sshd -t`/`-T` with OpenSSH 10.0, and `nft` tests in an
  isolated network namespace.
- **Exsecutor screensavers** (`screensavers/`): `corona` and `imperium`
  build with `make` on the C11 backend; `make ref` builds the freestanding
  fasmg backend; `make check` confirms 60 frames x 48,000 bytes,
  determinism for a fixed seed, and byte-identical C/reference output.
- **Package lists** (`packages/`): names checked against the Slackware 15.0
  and SlackBuilds.org 15.0 indexes. `monarchy-pkg-audit.sh` tested against a
  mock package directory.
- **VM harness** (`vm/`): syntax, ShellCheck, argument validation,
  `create-disk`, `--dry-run` for BIOS/UEFI; QEMU accepted the generated
  arguments and opened the SSH forward. `sync-repo` and `smoke-test` ran
  over SSH against a local non-Slackware sshd.
- **Boot templates**: `etc/monarchy/monarchy.conf`,
  `etc/rc.d/rc.local.monarchy.example`.

## Ready for live Slackware VM testing (NixOS laptop)

Follow [vm/README.md](../vm/README.md):

1. Install Slackware in QEMU/KVM and enable SSH.
2. `vm/monarchy-vm.sh sync-repo && vm/monarchy-vm.sh smoke-test`.
3. Apply the baseline on the live guest root and confirm `rc.firewall` and
   `rc.sysctl-monarchy` start from `rc.local` after reboot.
4. Confirm key-only SSH still works after the SSH drop-in is active.
5. Build `monarchy-screensavers` with its SlackBuild and play it under X11.
6. Boot both BIOS and UEFI installs.

## Next

- Slackware ISO / installer automation (repeatable install, still plain
  scripts).
- Custom kernel configuration trimmed for a single-user machine.
- Exsecutor system utilities.
- A Monarchy SlackBuild repository with checksums and signatures.
- Package-list driven install helper, if it stays explicit and inspectable.
