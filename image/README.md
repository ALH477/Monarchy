# MonarchyOS SD-Card Image Builder (`image/`)

`image/monarchy-sd-image.sh` builds a lean, bootable-layout GPT SD-card image for the **Framework Laptop 13 RISC-V** (DeepComputing FML13V01 / StarFive JH7110) with **no root privileges** and **no loop devices**.

## Host requirements

- `sfdisk` (`util-linux`)
- `mkfs.vfat` (`dosfstools`) and `mmd` / `mcopy` (`mtools`)
- `mkfs.ext4` (`e2fsprogs` >= 1.43, for rootless `-d <dir>`)

## Quick example

```sh
image/monarchy-sd-image.sh \
  --minimal-rootfs \
  --dtb /path/to/jh7110-deepcomputing-fml13v01.dtb \
  --stage-bin /path/to/riscv64/monarchy-handbook \
  --stage-bin /path/to/riscv64/dsp-ctl \
  --output /tmp/monarchy-fml13v01.img
```

## Typical size & build time

With defaults (`--boot-mb 32 --root-mb 64`), the resulting raw image is **100 MiB** and builds in **~1 second** on an x86-64 host. Compress with `xz -T0` or `zstd` for archival (~5–15 MiB depending on staged binaries and kernel).

See `boards/framework13-riscv/README.md` for SPI flash vs. SD-card U-Boot boot switches and flashing instructions.
