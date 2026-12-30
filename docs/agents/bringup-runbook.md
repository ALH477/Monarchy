# MonarchyOS FML13V01 bring-up runbook

Exact commands behind `AGENTS.md`. Board: Framework Laptop 13 DC-ROMA RISC-V
Mainboard (FML13V01, StarFive JH7110, 8 GB), microSD boot. Host: NixOS laptop,
card reader `/dev/sda` (serial `816820130806`), HDMI capture `/dev/video0`.

## 0. Environment

```sh
ROOTS="$HOME/.local/share/monarchy-gcroots"      # see gc-roots.sh
CC=/nix/store/*riscv64-unknown-linux-gnu-gcc-wrapper-16.2.0/bin/riscv64-unknown-linux-gnu-gcc
FW=~/Documents/Monarchy/hardware-test-rc7/firmware   # u-boot-spl.bin.normal.out + visionfive2_fw_payload.img
```

## 1. Kernel build (6.18.71 PREEMPT_RT + display patches)

```sh
kernel/riscv64/merge-jh7110-rt.sh \
  --kernel-src /tmp/monarchy-kernel-build/linux-6.18.71 \
  --out /tmp/kbuild-6.18-rt-display \
  --cross "$(dirname "$CC")/riscv64-unknown-linux-gnu-" \
  --with-peripherals --with-display        # audits: 132 RT + 43 periph + 10 display, 0 fail

export PATH="<flex>/bin:<bison>/bin:<bc>/bin:$PATH"
make -C /tmp/monarchy-kernel-build/linux-6.18.71 ARCH=riscv CROSS_COMPILE="$CROSS" \
  O=/tmp/kbuild-6.18-rt-display -j"$(nproc)" \
  HOSTCFLAGS="-I<openssl-dev>/include" \
  HOSTLDFLAGS="-L<openssl>/lib -Wl,-rpath,<openssl>/lib" \
  Image starfive/jh7110-deepcomputing-fml13v01.dtb modules
```

Display fixes carried in `kernel/riscv64/fml13v01-display-6.18.config` and
`patches/display/`:

| Fix | Symptom without it |
|---|---|
| `CONFIG_CLK_STARFIVE_JH7110_VOUT=y` + `JH71XX_PMU=y` | `dc8200_clk_pix0 get error`, DC8200 init fails |
| patch 0003 (drop `.strict` on JH7110 pinctrl) | `cannot get hpd gpio property`, `failed to bind hdmi: -22` |
| `CONFIG_CMA_SIZE_MBYTES=64` | `fbdev: Failed to setup emulation (ret=-12)` |
| patch 0004 (`FOP_UNSIGNED_OFFSET` on vs_drv fops) | `/dev/dri/card0` opens `-EINVAL`; SDL2 KMSDRM "not available" |

## 2. Image build

```sh
# standard: kiosk-gfx NOT in package dir; kiosk: with kiosk-gfx
MONARCHY_CMDLINE_JUDGE=$PWD/tools/monarchy-judges/build/monarchy-cmdlinecheck \
image/monarchy-sd-image.sh \
  --rootfs /tmp/rc7-rootfs --packages /tmp/monarchy-rc6-fixed-pkgs \
  --extlinux boards/framework13-riscv/extlinux.conf \
  --kernel /tmp/kbuild-6.18-rt-display/arch/riscv/boot/Image \
  --dtb    /tmp/kbuild-6.18-rt-display/arch/riscv/boot/dts/starfive/jh7110-deepcomputing-fml13v01.dtb \
  --display-kernel /tmp/monarchy-openbox-Image-display \
  --display-dtb    /tmp/monarchy-boot-assets/jh7110-deepcomputing-fml13v01-display.dtb \
  --spl "$FW/u-boot-spl.bin.normal.out" --uboot-itb "$FW/visionfive2_fw_payload.img" \
  --layout ubuntu [--kiosk] --ssh-password monarchy \
  --boot-mb 96 --root-mb 640 --output /tmp/rc7-kiosk.img
```

`--ssh-password monarchy` stamps `monarch:$6$...:0:0:...` (expired at first
login). Builder refuses non-SHA-512 hashes.

## 3. Flash + read-back (docs/agents/flash-and-verify.sh)

1. `lsblk -o NAME,SIZE,MODEL,SERIAL /dev/sda` + `udevadm info` -> serial
   `816820130806`; `udisksctl unmount -b /dev/sda4`.
2. `dd if=img of=/dev/sda bs=4M conv=fsync` (the desktop may auto-mount `sda4`
   afterwards — unmount again before read-back; block-level compare will differ
   on ext4 metadata, compare boot+SPL instead).
3. Verify: boot partition byte-identical, SPL partition byte-identical,
   `e2fsck -fn` on extracted root copy clean, `debugfs cat /etc/shadow` shows
   `$6$...` + `lastchange=0`, inittab has getty (or kiosk-start), free blocks OK.

## 4. Hardware boot gates

- Capture: `ffmpeg -f v4l2 -input_format yuyv422 -video_size 1280x720 -i /dev/video0 -frames:v 1 out.png`
  (close OBS; check pixel `unique` count > 1).
- SSH: `sshpass -p monarchy1 ssh monarch@192.168.0.109` (or `monarchy` first
  boot -> forced change; use a PTY, not sshpass, for the change).
- `uname -v` -> PREEMPT_RT; `dmesg` -> no display errors; `/sys/class/drm/card0-HDMI-A-1/status`
  = connected; `/proc/fb` = `0 starfivedrmfb`.
- Audio: `/run/monarchy-audio.status` -> `48000 Hz / 64x2 = 2.67 ms`, demod-rt
  wired 2 in / 2 out; `cat /proc/asound/cards`.
- DoAS root checks via a PTY helper (doas asks for the password).

## 5. QEMU proofs (exact shipping image)

```sh
export PATH="/tmp/riscv-bin:$PATH"     # riscv64-linux-gnu-gcc wrapper (see gc-roots.sh)
MONARCHY_TEST_IMAGE=/tmp/rc7-standard.img \
MONARCHY_RISCV_KERNEL=/tmp/kbuild-6.18-rt-display/arch/riscv/boot/Image \
  bash tests/boot/riscv64-claim.sh        # 14/14
  bash tests/boot/riscv64-audio.sh        # 8/8
  bash tests/boot/riscv64-demod-stack.sh  # 11/11
```

## 6. Release

1. `xz -9 -T16` both images; `xz -dc | sha256sum` must equal raw `.img`.
2. Assemble `dist/v0.1.0-rcX/`: images, judges tarball (freestanding refs from
   `make ref` with exsecutor v0.4.0 + fasmg), kernel-patches-configs, kernel
   tarball, src-userspace-gpl, SOURCES.md, GPG-KEY, logs, SHA256SUMS.
3. `git tag -a vX -m ...`, push main+tag, `gh release create vX --prerelease
   --notes-file dist/notes.md`.
4. Download-back `sha256sum -c`.

## Known quirks

- ASM107x hub misses USB at boot -> `echo 1-1:1.0 > /sys/bus/usb/drivers/hub/unbind; sleep 1; echo 1-1:1.0 > .../bind`; then `rc.audio start`.
- `mdev -s` resets `/dev/null` to 0660 -> keep `null 0:0 0666` in `etc/mdev.conf`.
- `mdev` hotplug needs `mdev -d` (6.18 has no `CONFIG_UEVENT_HELPER`).
- Boot ALSA race: rc.audio retries jackd once when the log shows
  `Process error` / `Driver is not running`.
- `pkill -f <literal>` kills the calling shell; match `/proc/*/comm`.

## Live kernel swap (no full reflash)

```sh
# on board (doas):
mkdir -p /mnt/bt && mount -t vfat -o umask=0000 /dev/mmcblk1p3 /mnt/bt
# from laptop:
cat Image | ssh ... 'cat > /mnt/bt/Image.new'
# on board:
cd /mnt/bt && sha256sum Image.new && mv -f Image.new Image && sync && umount /mnt/bt && reboot
```
