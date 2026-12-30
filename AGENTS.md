# AGENTS.md — MonarchyOS agent operating standard

KISS, POSIX/Bash ShellCheck-clean, Slackware-native. Never claim success without
verified output. No systemd, no hidden daemons, no declarative bloat.

## Golden path (full detail: docs/agents/bringup-runbook.md)

1. Verify release bits: GPG fingerprint `FC504EA7C7CF756BD2D1AE21BC879AD56DCCD5D0`,
   `sha256sum -c SHA256SUMS`, `xz -t` archives — before any flash.
2. Build images: `image/monarchy-sd-image.sh --rootfs <staging> --packages <dir>
   --layout ubuntu [--kiosk] --ssh-password monarchy --boot-mb 96 --root-mb 640
   --output out.img` with `MONARCHY_CMDLINE_JUDGE=` pointed at
   `tools/monarchy-judges/build/monarchy-cmdlinecheck`. Assert monarch hash `$6$`,
   `lastchange=0`.
3. Flash: confirm `/dev/sda` = serial `816820130806` (or re-verify), unmount
   `sda4`, `dd ... conv=fsync`, read-back-compare boot+SPL partitions, `e2fsck -fn`
   on an extracted root copy, then `udisksctl unmount`.
4. Boot gates, in order: SSH up <=90 s -> `uname -v` shows PREEMPT_RT -> dmesg has
   no `dc8200|hpd|fbdev|FOP_UNSIGNED` failures -> `/sys/class/drm/card0-HDMI-A-1`
   = connected -> audio auto-started (`/run/monarchy-audio.status` says `64x2`).
5. Test matrix: `tests/rc6p1-vm-test.sh` (auth), `tests/boot/riscv64-claim.sh`,
   `tests/boot/riscv64-audio.sh`, `tests/boot/riscv64-demod-stack.sh`
   (14/14, 8/8, 11/11) — run against the exact shipping image via
   `MONARCHY_TEST_IMAGE=`.

## Hard rules (learned the hard way)

- DO NOT trust `/dev/sda` size/mount alone — re-read `ID_SERIAL_SHORT` each flash.
- DO NOT ship test passwords: release images must have `monarch:$6$...lastchange=0`
  (default `monarchy`). `--ssh-password` works in both rootfs modes; verify
  offline via debugfs before flash.
- DO NOT let Nix GC eat toolchains: GC roots live in
  `~/.local/share/monarchy-gcroots/` (riscv64-cc, bison/flex/bc, openssl.dev,
  patchelf, file, shellcheck, qemu, gnupg). Recreate them if a build suddenly
  fails with "not found".
- DO NOT let QEMU test scripts hardcode `root=/dev/vda2` — images are
  4-partition; resolve root by GPT name (`sfdisk -d ... name="root"`) ->
  `root=PARTUUID=<uuid>`.
- DO NOT cross-build `-static` riscv64 userland (no static libc in Nix cross
  store): compile dynamic and patchelf interpreter to
  `/opt/monarchy/openssh/lib/ld-linux-riscv64-lp64d.so.1`.
- DO NOT use `pkill -f` with literal match strings — it self-matches the calling
  shell and kills your own session. Match `/proc/*/comm` instead.
- DO NOT trust the board's HDMI silence: capture card (`/dev/video0`, OBS must
  be closed) + `ssh-keyscan`/LAN scan are the eyes; the white LED proves nothing.
- Board quirks: ASM107x hub may miss USB devices at boot -> hub rebind
  (`echo 1-1:1.0 > .../hub/unbind`, then `bind`) then `rc.audio start`. mdev `-s`
  resets `/dev/null` to 0660 -> rule `null 0:0 0666` must stay in `etc/mdev.conf`.
- DO NOT trust a display fix that only proves fb0: the DRM fops must carry
  `FOP_UNSIGNED_OFFSET` (patch 0004) or `/dev/dri/card0` opens with `-EINVAL`.
- DO NOT let a package fill the rootfs: 512 MiB was too small once kiosk-gfx
  joined; use `--root-mb 640` and keep kiosk-gfx out of the standard image.

## Kernel-change loop (6.18.71 PREEMPT_RT, riscv64)

Source: `/tmp/monarchy-kernel-build/linux-6.18.71`; build dir
`/tmp/kbuild-6.18-rt-display`; patches in `kernel/riscv64/patches/display/series`
(0001 DC8200 fwd-port, 0002 DTS, 0003 pinctrl strict, 0004 FOP_UNSIGNED_OFFSET).
Rebuild: `make ARCH=riscv CROSS_COMPILE=... O=... Image` with HOSTCFLAGS/LDFLAGS
pointing at openssl dev/lib. Verify `strings Image` for each fix. Live-swap over
SSH: mount `mmcblk1p3`, stream Image, sha-verify, `mv Image.new Image`, reboot,
capture (`hardware-test-rcX/capture/iterN/`), commit the patch + series.

## Release gate (vX.Y.Z)

1. Rerun the full test matrix on the final images (not intermediates).
2. Recompress `xz -9 -T16`; verify `xz -dc | sha256sum` matches raw.
3. Assets: both img.xz, judges tarball, kernel-patches-configs, kernel tarball,
   src-userspace-gpl (+SOURCES.md rows for every new component), GPG-KEY,
   3 QEMU logs + riscv64-hardware-validation.log, SHA256SUMS.
4. `gh release create vX --prerelease --notes-file ...` then download-back
   `sha256sum -c`. Unsigned release notes say `.asc` ETA explicitly.
5. Persist artifacts to `~/Documents/Monarchy/build-artifacts-rc7/` (never /tmp).

## Verification templates

- Image read-back: boot+SPL partition sha256 equality + `e2fsck -fn` clean +
  free-blocks report + debugfs spot-checks (shadow/inittab/kiosk files).
- Release: `sha256sum -c SHA256SUMS` from a fresh `gh release download`.
- Hardware: every claim saved to `hardware-test-rcX/iterN/*.txt` — no prose
  summaries without the raw files behind them.

## Supporting files

- `docs/agents/bringup-runbook.md` — the full golden path with exact commands.
- `docs/agents/flash-and-verify.sh` — idempotent flash + verification helper.
- `docs/agents/gc-roots.sh` — recreate/verify the permanent Nix GC roots.
- `docs/agents/release-notes-template.md` — release note skeleton.
