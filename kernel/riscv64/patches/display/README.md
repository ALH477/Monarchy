# FML13V01 Display Patch Series for Linux 6.18.71 LTS PREEMPT_RT

These patches bring DeepComputing's VeriSilicon DC8200 display controller and
StarFive Innosilicon HDMI TX driver onto MonarchyOS's tuned Linux 6.18.71 LTS
`PREEMPT_RT` kernel, so a single kernel provides both hard real-time DSP
preemption and the FML13V01 display pipeline (internal panel + HDMI).

## Why a forward-port instead of the upstream LKML v8 series

We first tested the upstream LKML v8 StarFive JH7110 display subsystem series
(posted 2026-11-24 on `linux-riscv` / `dri-devel`, depending on the v8 PHY
series `<20261124-jh7110-inno-hdmi-phy-v8-0-5e3008122cba@samsung.com>` and
v7.4-rc1 clk commit `af384d6e0573`). Dry-running all 18 patches against
Linux 6.18.71 failed on 11/18 patches (`01`, `02`, `07`–`15`) because v8 is
rebased onto `drm-misc-next` (Linux 7.4-rc1+), which already carries the
upstream `drivers/gpu/drm/verisilicon/` dc8200 driver and the split
`drivers/gpu/drm/bridge/inno-hdmi.c` bridge that do not exist in 6.18.71.

DeepComputing's vendor `drivers/gpu/drm/verisilicon/` tree is self-contained
and forward-ports cleanly to 6.18.71 with minimal DRM/platform API updates.

## Provenance

- **Source tree:** `DC-DeepComputing/fml13v01-linux`
- **Branch:** `fm7110-6.6` (Linux 6.6.20)
- **Commit:** `97c64fe28` (`riscv: configs: fml13v01_defconfig: undefined CONFIG_LOCALVERSION_AUTO`)
- **Upstream reference:** `<20261124-jh7110-inno-hdmi-phy-v8-0-5e3008122cba@samsung.com>` (PHY v8) and `<20251108-jh7110-clean-send-v1-0-06bf43bb76b1@samsung.com>` (display v1..v8)

## Series

1. `0001-drm-verisilicon-forward-port-FML13V01-DC8200-and-Inn.patch` —
   VeriSilicon DC8200 KMS/DRM driver, StarFive Innosilicon HDMI TX, and HDMI
   audio forward-ported to Linux 6.18 DRM APIs (`DRM_FBDEV_DMA_DRIVER_OPS`,
   `drm_client_setup_with_color_mode`, `linux/aperture.h`, updated
   `fb_create`/`get_format_info`, standard `dma_sync_single_for_device`
   replacing out-of-tree `sifive_ccache_flush_*`, void `platform_driver.remove`).
2. `0002-riscv-dts-starfive-enable-DC8200-and-Innosilicon-HDM.patch` —
   Adds `display-subsystem`, `dc8200@29400000`, `hdmi@29590000`, and
   `dssctrl@295b0000` (with `PD_VOUT`) to `jh7110.dtsi`, and enables the
   FML13V01 display pipeline, `hdmi_pins`, and AXP15060 `hdmi_0p9`/`hdmi_1p8`
   regulators in `jh7110-deepcomputing-fml13v01.dts`.

## Verification status

- **Verified:** Applies cleanly to Linux 6.18.71; builds full riscv64 `Image`
  (29 MiB), `jh7110-deepcomputing-fml13v01.dtb` (35 KiB), and modules; passes
  `rt-audit.sh` 127/127 (`CONFIG_PREEMPT_RT=y`) and peripherals audit 43/43.
- **Verified on physical FML13V01 (v0.1.0-rc7):** DC8200 + Innosilicon HDMI TX
  modeset and fb0 (`card0-HDMI-A-1 connected`, `starfivedrmfb`) work over the
  USB-C expansion card given patches 0001-0004 (VOUT clock, DTS, non-strict
  HPD pinctrl, `FOP_UNSIGNED_OFFSET` on the DRM fops) and 64 MB CMA. Internal
  panel/backlight and the 6.6.20 fallback entry still need a serial console.
