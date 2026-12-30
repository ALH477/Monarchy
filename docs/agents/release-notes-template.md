# MonarchyOS vX.Y.Z-rcN — FML13V01 <validated|hardware-validated>

First line: one sentence on what is new (hardware-validated / new feature /
fix), plus the board (Framework Laptop 13 DC-ROMA RISC-V Mainboard, FML13V01).

## Hardware validation highlights
- Display, USB-Ethernet, audio (48 kHz/64x2 = 2.67 ms, 0 xruns), loopback
  latency (ms), hotplug re-route, cyclictest idle + loaded min/avg/max,
  security (judges, LKG, firewall, auth).

## QEMU proofs against the exact published images
- claim 14/14, USB audio 8/8, full DeMoD stack 11/11 (logs attached).

## New in rcN
- Kernel: (list config / patch changes).
- Image: (list builder / rc script changes).
- Packages: (list new txz packages).

## First boot
- User `monarch`, password `monarchy` (expired; forced change at first SSH
  login). Root SSH disabled.
- `extlinux.conf` default: `<kernel>`.

## Known issues
- (real observations only, e.g. ASM107x hub rebind, serial-only U-Boot menu.)

## Signing
`SHA256SUMS` status: signed / unsigned (if unsigned, state the `.asc` ETA).

## Assets
- (one bullet per asset with a one-line description)
